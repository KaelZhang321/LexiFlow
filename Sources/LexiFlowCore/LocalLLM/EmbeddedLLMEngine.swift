import Foundation
import LlamaSwift

/// 纯函数 Qwen3 ChatML Prompt 组装器（默认 `/no_think` + 预填充空 `<think>` 块，
/// 让 0.6B 小模型跳过冗长思考链，首字毫秒级直出中文 Markdown）。
public enum LocalLLMPromptFormatter {
    public static func formatQwen3Chat(system: String, user: String, disableThinking: Bool = true) -> String {
        let userContent = disableThinking ? "\(user)\n/no_think" : user
        let assistantPrefix = disableThinking ? "<think>\n\n</think>\n" : ""
        return """
        <|im_start|>system
        \(system)<|im_end|>
        <|im_start|>user
        \(userContent)<|im_end|>
        <|im_start|>assistant
        \(assistantPrefix)
        """
    }
}

/// 流式输出过滤器：跨分片安全剥离 `<think>...</think>` 与残留 ChatML 控制标记。
public struct LocalLLMOutputFilter: Sendable {
    private var insideThink = false
    private var pending = ""
    private var emittedAny = false

    private static let openTag = "<think>"
    private static let closeTag = "</think>"
    private static let stopMarkers = ["<|im_end|>", "<|endoftext|>", "<|im_start|>"]

    public init() {}

    public mutating func push(_ chunk: String) -> String {
        guard !chunk.isEmpty else { return "" }
        pending += chunk
        var out = ""

        while !pending.isEmpty {
            if insideThink {
                if let range = pending.range(of: Self.closeTag) {
                    pending.removeSubrange(pending.startIndex..<range.upperBound)
                    insideThink = false
                    continue
                }
                // 保留可能是 `</think>` 前缀的尾部，其余思考内容直接丢弃
                let keep = min(pending.count, Self.closeTag.count - 1)
                if pending.count > keep {
                    pending.removeFirst(pending.count - keep)
                }
                break
            } else {
                // 检查是否命中停止标记
                if let stopRange = earliestStopMarker(in: pending) {
                    out += pending[pending.startIndex..<stopRange.lowerBound]
                    pending.removeAll()
                    break
                }
                if let openRange = pending.range(of: Self.openTag) {
                    out += pending[pending.startIndex..<openRange.lowerBound]
                    pending.removeSubrange(pending.startIndex..<openRange.upperBound)
                    insideThink = true
                    continue
                }
                // 检查尾部是否可能是 `<think>` 或 `<|im_end|>` 的不完整前缀
                let hold = trailingTagPrefixLength(in: pending)
                if hold > 0 {
                    let cut = pending.index(pending.endIndex, offsetBy: -hold)
                    out += pending[pending.startIndex..<cut]
                    pending = String(pending[cut...])
                    break
                }
                out += pending
                pending.removeAll()
            }
        }

        if !emittedAny {
            let trimmedLead = out.drop { $0 == "\n" || $0 == "\r" || $0 == " " }
            if !trimmedLead.isEmpty {
                emittedAny = true
                return String(trimmedLead)
            }
            return ""
        }
        return out
    }

    public mutating func finish() -> String {
        defer { pending.removeAll(); insideThink = false }
        guard !insideThink, !pending.isEmpty else { return "" }
        var tail = pending
        for marker in Self.stopMarkers {
            if let r = tail.range(of: marker) {
                tail = String(tail[..<r.lowerBound])
            }
        }
        if !emittedAny {
            return String(tail.drop { $0 == "\n" || $0 == "\r" || $0 == " " })
        }
        return tail
    }

    private func earliestStopMarker(in text: String) -> Range<String.Index>? {
        var best: Range<String.Index>?
        for marker in Self.stopMarkers {
            if let r = text.range(of: marker) {
                if best == nil || r.lowerBound < best!.lowerBound {
                    best = r
                }
            }
        }
        return best
    }

    private func trailingTagPrefixLength(in text: String) -> Int {
        let tags = [Self.openTag] + Self.stopMarkers
        var maxHold = 0
        for tag in tags {
            let limit = min(text.count, tag.count - 1)
            guard limit > 0 else { continue }
            for len in stride(from: limit, through: 1, by: -1) {
                if text.hasSuffix(tag.prefix(len)) {
                    maxHold = max(maxHold, len)
                    break
                }
            }
        }
        return maxHold
    }
}

public enum LocalLLMError: LocalizedError, Equatable {
    case modelNotInstalled
    case loadFailed(String)
    case contextInitFailed
    case tokenizationFailed
    case decodeFailed(Int32)

    public var errorDescription: String? {
        switch self {
        case .modelNotInstalled:
            return "内置 0.6B 小模型尚未下载，请先在设置 → AI 助手中一键下载（约 397 MB）。"
        case .loadFailed(let detail):
            return "加载本地 GGUF 模型失败：\(detail)"
        case .contextInitFailed:
            return "初始化本地推理上下文失败（可能内存不足）。"
        case .tokenizationFailed:
            return "本地模型分词失败。"
        case .decodeFailed(let code):
            return "本地推理计算中断（错误码 \(code)）。"
        }
    }
}

/// 基于官方 `llama.cpp` XCFramework（Metal 加速）的嵌入式端侧小模型推理引擎。
/// 特性：首次请求时 `mmap` 按需加载；闲置 3 分钟后自动释放全部模型与 KV Cache 内存。
public actor EmbeddedLLMEngine {
    private static let backendInitOnce: Void = {
        llama_log_set({ _, _, _ in }, nil)
        llama_backend_init()
    }()

    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var loadedModelPath: String?
    private var idleUnloadTask: Task<Void, Never>?
    private let idleTimeoutSeconds: UInt64

    public init(idleTimeoutSeconds: UInt64 = 180) {
        self.idleTimeoutSeconds = idleTimeoutSeconds
    }

    deinit {
        if let ctx = context { llama_free(ctx) }
        if let mdl = model { llama_model_free(mdl) }
    }

    public var isLoaded: Bool {
        model != nil && context != nil
    }

    /// 主动释放模型与 KV Cache，待机内存归零。
    public func unload() {
        idleUnloadTask?.cancel()
        idleUnloadTask = nil
        if let ctx = context {
            llama_free(ctx)
            context = nil
        }
        if let mdl = model {
            llama_model_free(mdl)
            model = nil
        }
        loadedModelPath = nil
    }

    private func scheduleIdleUnload() {
        idleUnloadTask?.cancel()
        let timeout = idleTimeoutSeconds
        guard timeout > 0 else { return }
        idleUnloadTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: timeout * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }

    private func ensureLoaded(modelURL: URL) throws -> (OpaquePointer, OpaquePointer) {
        _ = Self.backendInitOnce
        idleUnloadTask?.cancel()

        let path = modelURL.path
        if loadedModelPath == path, let mdl = model, let ctx = context {
            return (mdl, ctx)
        }
        unload()

        guard FileManager.default.fileExists(atPath: path) else {
            throw LocalLLMError.modelNotInstalled
        }

        var mParams = llama_model_default_params()
        mParams.n_gpu_layers = 99 // Apple Silicon Metal 全层卸载

        guard let mdl = path.withCString({ llama_model_load_from_file($0, mParams) }) else {
            throw LocalLLMError.loadFailed(modelURL.lastPathComponent)
        }

        var cParams = llama_context_default_params()
        cParams.n_ctx = 2048
        cParams.n_batch = 512
        let cores = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount - 2))
        cParams.n_threads = Int32(cores)
        cParams.n_threads_batch = Int32(max(cores, min(8, ProcessInfo.processInfo.activeProcessorCount)))

        guard let ctx = llama_init_from_model(mdl, cParams) else {
            llama_model_free(mdl)
            throw LocalLLMError.contextInitFailed
        }

        self.model = mdl
        self.context = ctx
        self.loadedModelPath = path
        return (mdl, ctx)
    }

    /// 极速推理连通测试（greedy，最多 12 token），返回回复与耗时。
    public func ping(modelURL: URL) async throws -> AIPingResult {
        let started = Date()
        var reply = ""
        for try await chunk in stream(modelURL: modelURL,
                                      system: "Reply with OK only.",
                                      user: "ping",
                                      maxTokens: 12,
                                      greedy: true) {
            reply += chunk
        }
        let elapsed = max(1, Int(Date().timeIntervalSince(started) * 1000))
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return AIPingResult(reply: trimmed.isEmpty ? "OK" : trimmed, latencyMs: elapsed)
    }

    /// 流式生成接口（实时响应 `Task.isCancelled`，支持多字节 UTF-8 安全拼接）。
    public func stream(modelURL: URL,
                       system: String,
                       user: String,
                       maxTokens: Int = 512,
                       greedy: Bool = false) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let worker = Task {
                do {
                    try await self.runGeneration(
                        modelURL: modelURL,
                        system: system,
                        user: user,
                        maxTokens: maxTokens,
                        greedy: greedy,
                        onChunk: { text in
                            continuation.yield(text)
                        }
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                worker.cancel()
            }
        }
    }

    private func runGeneration(modelURL: URL,
                               system: String,
                               user: String,
                               maxTokens: Int,
                               greedy: Bool,
                               onChunk: @Sendable (String) -> Void) async throws {
        let (mdl, ctx) = try ensureLoaded(modelURL: modelURL)
        defer { scheduleIdleUnload() }

        guard let vocab = llama_model_get_vocab(mdl) else {
            throw LocalLLMError.tokenizationFailed
        }

        // 清空上一轮 KV Cache，避免上下文污染与显存膨胀
        if let mem = llama_get_memory(ctx) {
            llama_memory_clear(mem, true)
        }

        let prompt = LocalLLMPromptFormatter.formatQwen3Chat(system: system, user: user, disableThinking: true)
        var tokens = try tokenize(prompt, vocab: vocab, addSpecial: true, parseSpecial: true)

        // 控制输入长度，始终给输出留足空间
        let ctxLimit = 2048
        let maxPromptTokens = max(256, ctxLimit - min(maxTokens, 768) - 16)
        if tokens.count > maxPromptTokens {
            tokens = Array(tokens.prefix(maxPromptTokens))
        }
        guard !tokens.isEmpty else {
            throw LocalLLMError.tokenizationFailed
        }

        guard let batch = llama_batch_ext_init(ctx) else {
            throw LocalLLMError.contextInitFailed
        }
        defer { llama_batch_ext_free(batch) }

        // 1. Prompt Prefill（按 n_batch 分片）
        let batchChunkSize = 512
        var curPos: llama_pos = 0
        var offset = 0
        while offset < tokens.count {
            try Task.checkCancellation()
            let end = min(offset + batchChunkSize, tokens.count)
            llama_batch_ext_clear(batch)
            for i in offset..<end {
                let idx = llama_batch_ext_add_token(batch, 0, tokens[i])
                var pos = curPos
                _ = llama_batch_ext_set_pos(batch, idx, &pos)
                _ = llama_batch_ext_set_output_logits(batch, idx, i == tokens.count - 1)
                curPos += 1
            }
            let status = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
            if status != 0 {
                throw LocalLLMError.decodeFailed(status)
            }
            offset = end
        }

        // 2. 初始化采样链（top_k → top_p → min_p → repeat_penalty → temp → dist / greedy）
        let sParams = llama_sampler_chain_default_params()
        guard let sampler = llama_sampler_chain_init(sParams) else {
            throw LocalLLMError.contextInitFailed
        }
        defer { llama_sampler_free(sampler) }

        if greedy {
            llama_sampler_chain_add(sampler, llama_sampler_init_greedy())
        } else {
            let nVocab = llama_vocab_n_tokens(vocab)
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.9, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_min_p(0.05, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_penalties(nVocab, 64, 1.12, 0.0, 0.0))
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.6))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(UInt32.random(in: 0..<UInt32.max)))
        }

        // 3. 逐 token 解码与流式 UTF-8 输出
        var utf8Buffer = Data()
        var filter = LocalLLMOutputFilter()
        let generationBudget = min(maxTokens, max(32, ctxLimit - Int(curPos) - 4))

        for step in 0..<generationBudget {
            if Task.isCancelled { break }
            let token = llama_sampler_sample(sampler, ctx, -1)
            if llama_vocab_is_eog(vocab, token) {
                break
            }

            let pieceBytes = tokenToBytes(token, vocab: vocab)
            if !pieceBytes.isEmpty {
                utf8Buffer.append(pieceBytes)
                if let decoded = drainValidUTF8(from: &utf8Buffer), !decoded.isEmpty {
                    let filtered = filter.push(decoded)
                    if !filtered.isEmpty {
                        onChunk(filtered)
                    }
                }
            }

            // 每 8 个 token 让出一次调度，确保主线程取消信号可及时送达
            if step % 8 == 7 {
                await Task.yield()
            }

            llama_batch_ext_clear(batch)
            let idx = llama_batch_ext_add_token(batch, 0, token)
            var pos = curPos
            _ = llama_batch_ext_set_pos(batch, idx, &pos)
            _ = llama_batch_ext_set_output_logits(batch, idx, true)
            curPos += 1

            let status = llama_process(ctx, LLAMA_PROCESS_TYPE_DECODE, batch)
            if status != 0 {
                throw LocalLLMError.decodeFailed(status)
            }
        }

        if !utf8Buffer.isEmpty, let rest = String(data: utf8Buffer, encoding: .utf8) {
            let filtered = filter.push(rest)
            if !filtered.isEmpty { onChunk(filtered) }
        }
        let tail = filter.finish()
        if !tail.isEmpty {
            onChunk(tail)
        }
    }

    // MARK: - Tokenization Helpers

    private func tokenize(_ text: String, vocab: OpaquePointer, addSpecial: Bool, parseSpecial: Bool) throws -> [llama_token] {
        let utf8 = Array(text.utf8)
        let textLen = Int32(utf8.count)
        let required = utf8.withUnsafeBufferPointer { buf -> Int32 in
            let ptr = buf.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) }
            return -llama_tokenize(vocab, ptr, textLen, nil, 0, addSpecial, parseSpecial)
        }
        guard required > 0 else { throw LocalLLMError.tokenizationFailed }
        var tokens = [llama_token](repeating: 0, count: Int(required))
        let actual = utf8.withUnsafeBufferPointer { buf -> Int32 in
            let ptr = buf.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: CChar.self) }
            return tokens.withUnsafeMutableBufferPointer { out in
                llama_tokenize(vocab, ptr, textLen, out.baseAddress, required, addSpecial, parseSpecial)
            }
        }
        guard actual >= 0 else { throw LocalLLMError.tokenizationFailed }
        return Array(tokens.prefix(Int(actual)))
    }

    private func tokenToBytes(_ token: llama_token, vocab: OpaquePointer) -> Data {
        var buf = [CChar](repeating: 0, count: 64)
        var n = llama_token_to_piece(vocab, token, &buf, Int32(buf.count), 0, false)
        if n < 0 {
            buf = [CChar](repeating: 0, count: Int(-n) + 1)
            n = llama_token_to_piece(vocab, token, &buf, Int32(buf.count), 0, false)
        }
        guard n > 0 else { return Data() }
        return buf.withUnsafeBytes { raw in
            Data(raw.prefix(Int(n)))
        }
    }

    /// 从流式字节缓冲中提取完整的 UTF-8 前缀，保留末尾可能跨 token 的不完整多字节序列。
    private func drainValidUTF8(from buffer: inout Data) -> String? {
        if let full = String(data: buffer, encoding: .utf8) {
            buffer.removeAll(keepingCapacity: true)
            return full
        }
        // 最多回退 3 字节寻找合法 UTF-8 截断点
        let maxBacktrack = min(3, buffer.count)
        for dropCount in 1...maxBacktrack {
            let cut = buffer.count - dropCount
            guard cut > 0 else { break }
            let prefix = buffer.prefix(cut)
            if let valid = String(data: prefix, encoding: .utf8) {
                buffer = Data(buffer.suffix(dropCount))
                return valid
            }
        }
        // 若超过 6 字节仍无法解码，做宽容解码避免死锁
        if buffer.count > 6 {
            let fallback = String(decoding: buffer, as: UTF8.self)
            buffer.removeAll(keepingCapacity: true)
            return fallback
        }
        return nil
    }
}
