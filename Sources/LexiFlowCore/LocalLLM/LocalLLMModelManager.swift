import Foundation
import Combine

/// 内置轻量 LLM 模型规格（单文件 GGUF，支持 Metal 4-bit 推理）。
public struct LocalLLMModelSpec: Sendable, Equatable {
    public let id: String
    public let displayName: String
    public let fileName: String
    public let approximateBytes: Int64
    public let downloadURL: URL
    public let licenseSummary: String

    public init(id: String,
                displayName: String,
                fileName: String,
                approximateBytes: Int64,
                downloadURL: URL,
                licenseSummary: String) {
        self.id = id
        self.displayName = displayName
        self.fileName = fileName
        self.approximateBytes = approximateBytes
        self.downloadURL = downloadURL
        self.licenseSummary = licenseSummary
    }

    /// 默认推荐：Qwen3-0.6B Q4_K_M（~397 MB，Apache-2.0，中英双语表现最佳的 500MB 内模型）。
    public static let qwen3_0_6B = LocalLLMModelSpec(
        id: "qwen3-0.6b-q4_k_m",
        displayName: "Qwen3-0.6B (4-bit)",
        fileName: "Qwen3-0.6B-Q4_K_M.gguf",
        approximateBytes: 396_705_472,
        downloadURL: URL(string: "https://huggingface.co/unsloth/Qwen3-0.6B-GGUF/resolve/main/Qwen3-0.6B-Q4_K_M.gguf")!,
        licenseSummary: "Apache-2.0"
    )
}

public struct LocalLLMManifest: Codable, Equatable, Sendable {
    public var formatVersion: Int
    public var modelID: String
    public var displayName: String
    public var fileName: String
    public var byteCount: Int64
    public var source: String
    public var verifiedAt: Date

    public init(formatVersion: Int = 1,
                modelID: String,
                displayName: String,
                fileName: String,
                byteCount: Int64,
                source: String,
                verifiedAt: Date = Date()) {
        self.formatVersion = formatVersion
        self.modelID = modelID
        self.displayName = displayName
        self.fileName = fileName
        self.byteCount = byteCount
        self.source = source
        self.verifiedAt = verifiedAt
    }
}

public enum LocalLLMAssetPhase: Equatable, Sendable {
    case notInstalled
    case downloading(received: Int64, total: Int64)
    case verifying
    case ready(LocalLLMManifest)
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .downloading, .verifying: return true
        default: return false
        }
    }

    public var progressFraction: Double {
        if case .downloading(let received, let total) = self, total > 0 {
            return min(1.0, max(0.0, Double(received) / Double(total)))
        }
        return 0
    }
}

/// 管理本地嵌入式 LLM（Qwen3-0.6B GGUF）的断点续传下载、导入、魔数校验与卸载。
@MainActor
public final class LocalLLMModelManager: ObservableObject {
    @Published public private(set) var phase: LocalLLMAssetPhase = .notInstalled
    @Published public private(set) var statusDetail: String = "尚未下载（约 397 MB，下载后完全离线运行）"

    public let spec: LocalLLMModelSpec
    public let directory: URL
    private let fileManager: FileManager
    private var downloadTask: Task<Void, Never>?

    private static let downloadSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.timeoutIntervalForRequest = 60
        cfg.timeoutIntervalForResource = 3600
        return URLSession(configuration: cfg)
    }()

    public init(spec: LocalLLMModelSpec = .qwen3_0_6B,
                directory: URL? = nil,
                fileManager: FileManager = .default) {
        self.spec = spec
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
        refresh()
    }

    nonisolated public static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let support = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return support.appendingPathComponent("LexiFlow/Models", isDirectory: true)
    }

    public var isInstalled: Bool {
        if case .ready = phase { return true }
        return false
    }

    public var installedModelURL: URL? {
        guard case .ready(let manifest) = phase else { return nil }
        let url = directory.appendingPathComponent(manifest.fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    public var activeDisplayName: String {
        if case .ready(let manifest) = phase {
            return manifest.displayName
        }
        return spec.displayName
    }

    private var manifestURL: URL { directory.appendingPathComponent("local-llm-manifest.json") }
    private var targetModelURL: URL { directory.appendingPathComponent(spec.fileName) }
    private var partialModelURL: URL { directory.appendingPathComponent(spec.fileName + ".partial") }

    /// 校验文件是否具备合法 GGUF 魔数（"GGUF"）与最小合理尺寸。
    nonisolated public static func validateGGUFFile(at url: URL, minBytes: Int64 = 1_000_000) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value,
              size >= minBytes,
              let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 4),
              header.count == 4,
              header == Data([0x47, 0x47, 0x55, 0x46]) else { // "GGUF"
            return nil
        }
        return size
    }

    public func refresh() {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let data = try? Data(contentsOf: manifestURL),
           let manifest = try? decoder.decode(LocalLLMManifest.self, from: data),
           manifest.formatVersion == 1 {
            let fileURL = directory.appendingPathComponent(manifest.fileName)
            if let size = Self.validateGGUFFile(at: fileURL), size == manifest.byteCount {
                phase = .ready(manifest)
                statusDetail = "已就绪 · \(manifest.displayName) · \(Self.formatBytes(manifest.byteCount)) · Metal 离线推理"
                return
            }
        }
        // 自动识别已存在但未写 manifest 的默认模型文件
        if let size = Self.validateGGUFFile(at: targetModelURL) {
            let manifest = LocalLLMManifest(
                modelID: spec.id,
                displayName: spec.displayName,
                fileName: spec.fileName,
                byteCount: size,
                source: "本地已存在"
            )
            saveManifest(manifest)
            phase = .ready(manifest)
            statusDetail = "已就绪 · \(manifest.displayName) · \(Self.formatBytes(size)) · Metal 离线推理"
            return
        }
        phase = .notInstalled
        if let partialSize = fileSize(at: partialModelURL), partialSize > 0 {
            statusDetail = "已下载 \(Self.formatBytes(partialSize)) / \(Self.formatBytes(spec.approximateBytes))，可点击继续断点续传"
        } else {
            statusDetail = "尚未下载（\(spec.displayName)，约 \(Self.formatBytes(spec.approximateBytes))，离线免 Key）"
        }
    }

    public func startDownload() {
        guard downloadTask == nil, !isInstalled else { return }
        let existingBytes = fileSize(at: partialModelURL) ?? 0
        phase = .downloading(received: existingBytes, total: spec.approximateBytes)
        statusDetail = existingBytes > 0 ? "正在断点续传 \(spec.displayName)…" : "正在连接 Hugging Face 下载 \(spec.displayName)…"

        let spec = self.spec
        let dir = self.directory
        let partialURL = self.partialModelURL
        let finalURL = self.targetModelURL

        downloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let size = try await Self.downloadResumable(
                    from: spec.downloadURL,
                    toPartial: partialURL,
                    expectedBytes: spec.approximateBytes
                ) { [weak self] received, total in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.phase = .downloading(received: received, total: total)
                        let pct = total > 0 ? Int((Double(received) / Double(total)) * 100) : 0
                        self.statusDetail = "正在下载 \(spec.displayName)… \(Self.formatBytes(received)) / \(Self.formatBytes(total))（\(pct)%）"
                    }
                }
                try Task.checkCancellation()
                self.phase = .verifying
                self.statusDetail = "正在校验 GGUF 模型完整性…"

                guard let verifiedBytes = Self.validateGGUFFile(at: partialURL, minBytes: 50_000_000),
                      verifiedBytes == size else {
                    try? FileManager.default.removeItem(at: partialURL)
                    throw NSError(domain: "LexiFlow.LocalLLM", code: -1,
                                  userInfo: [NSLocalizedDescriptionKey: "下载的模型文件校验失败（非有效 GGUF 文件），请重试。"])
                }
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try FileManager.default.removeItem(at: finalURL)
                }
                try FileManager.default.moveItem(at: partialURL, to: finalURL)
                let manifest = LocalLLMManifest(
                    modelID: spec.id,
                    displayName: spec.displayName,
                    fileName: spec.fileName,
                    byteCount: verifiedBytes,
                    source: "Hugging Face (\(spec.licenseSummary))"
                )
                self.saveManifest(manifest)
                self.phase = .ready(manifest)
                self.statusDetail = "已就绪 · \(manifest.displayName) · \(Self.formatBytes(verifiedBytes)) · Metal 离线推理"
            } catch is CancellationError {
                let partial = self.fileSize(at: partialURL) ?? 0
                self.phase = .notInstalled
                if partial > 0 {
                    self.statusDetail = "已暂停下载（已保留 \(Self.formatBytes(partial)) 断点，可随时继续）"
                } else {
                    self.statusDetail = "已取消下载"
                }
            } catch {
                self.phase = .failed(error.localizedDescription)
                self.statusDetail = "下载失败（已保留断点）：\(error.localizedDescription)"
            }
            self.downloadTask = nil
        }
    }

    public func cancelDownload() {
        downloadTask?.cancel()
        statusDetail = "正在暂停下载并保留断点…"
    }

    /// 导入本机已有的 `.gguf` 模型文件（无需联网下载）。
    public func importLocalGGUF(from sourceURL: URL) throws {
        downloadTask?.cancel()
        downloadTask = nil
        guard let size = Self.validateGGUFFile(at: sourceURL) else {
            throw NSError(domain: "LexiFlow.LocalLLM", code: -2,
                          userInfo: [NSLocalizedDescriptionKey: "所选文件不是有效的 GGUF 模型（魔数校验失败或文件过小）。"])
        }
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let fileName = sourceURL.lastPathComponent
        let destination = directory.appendingPathComponent(fileName)
        if sourceURL.standardizedFileURL != destination.standardizedFileURL {
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.copyItem(at: sourceURL, to: destination)
        }
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        let manifest = LocalLLMManifest(
            modelID: "custom:\(stem)",
            displayName: stem,
            fileName: fileName,
            byteCount: size,
            source: "本地导入"
        )
        saveManifest(manifest)
        phase = .ready(manifest)
        statusDetail = "已就绪 · \(manifest.displayName) · \(Self.formatBytes(size)) · 本地导入"
    }

    public func uninstall() throws {
        downloadTask?.cancel()
        downloadTask = nil
        if case .ready(let manifest) = phase {
            let fileURL = directory.appendingPathComponent(manifest.fileName)
            try? fileManager.removeItem(at: fileURL)
        }
        try? fileManager.removeItem(at: targetModelURL)
        try? fileManager.removeItem(at: partialModelURL)
        try? fileManager.removeItem(at: manifestURL)
        phase = .notInstalled
        statusDetail = "已卸载内置模型，已释放磁盘空间"
    }

    // MARK: - Private Helpers

    private func saveManifest(_ manifest: LocalLLMManifest) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(manifest) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private func fileSize(at url: URL) -> Int64? {
        guard let attrs = try? fileManager.attributesOfItem(atPath: url.path) else { return nil }
        return (attrs[.size] as? NSNumber)?.int64Value
    }

    nonisolated private static func downloadResumable(
        from url: URL,
        toPartial partialURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> Int64 {
        let fm = FileManager.default
        var resumeOffset: Int64 = 0
        if let attrs = try? fm.attributesOfItem(atPath: partialURL.path),
           let size = (attrs[.size] as? NSNumber)?.int64Value,
           size > 0 {
            resumeOffset = size
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        if resumeOffset > 0 {
            request.setValue("bytes=\(resumeOffset)-", forHTTPHeaderField: "Range")
        }

        let (bytes, response) = try await downloadSession.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw NSError(domain: "LexiFlow.LocalLLM", code: -3,
                          userInfo: [NSLocalizedDescriptionKey: "下载响应异常"])
        }

        let appendMode: Bool
        let totalBytes: Int64
        if http.statusCode == 206 {
            appendMode = true
            let remaining = http.expectedContentLength > 0 ? http.expectedContentLength : max(0, expectedBytes - resumeOffset)
            totalBytes = resumeOffset + remaining
        } else if (200..<300).contains(http.statusCode) {
            appendMode = false
            resumeOffset = 0
            totalBytes = http.expectedContentLength > 0 ? http.expectedContentLength : expectedBytes
        } else if http.statusCode == 416 {
            // Range 超出，说明断点文件可能已完整或损坏，重新校验或从头下载
            return resumeOffset
        } else {
            throw NSError(domain: "LexiFlow.LocalLLM", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: "下载服务器返回 HTTP \(http.statusCode)"])
        }

        if !appendMode || !fm.fileExists(atPath: partialURL.path) {
            fm.createFile(atPath: partialURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: partialURL)
        defer { try? handle.close() }
        if appendMode {
            try handle.seekToEnd()
        } else {
            try handle.truncate(atOffset: 0)
        }

        var received = resumeOffset
        var buffer = Data()
        buffer.reserveCapacity(256 * 1024)
        var lastNotify = Date.distantPast
        onProgress(received, totalBytes)

        for try await byte in bytes {
            try Task.checkCancellation()
            buffer.append(byte)
            if buffer.count >= 256 * 1024 {
                try handle.write(contentsOf: buffer)
                received += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                let now = Date()
                if now.timeIntervalSince(lastNotify) >= 0.15 {
                    onProgress(received, totalBytes)
                    lastNotify = now
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            received += Int64(buffer.count)
        }
        onProgress(received, totalBytes)
        return received
    }

    nonisolated public static func formatBytes(_ count: Int64) -> String {
        if count >= 1_000_000_000 {
            return String(format: "%.2f GB", Double(count) / 1_000_000_000)
        }
        return String(format: "%.1f MB", Double(count) / 1_000_000)
    }
}
