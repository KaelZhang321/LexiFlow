import Foundation
import AVFoundation

public enum LocalSpeechEngineKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case neural = "neural"
    case system = "system"
    public var id: String { rawValue }
    public var displayName: String { self == .neural ? "Kokoro 本地神经声音（CoreML）" : "macOS 系统声音" }
}

public enum NeuralSpeechVoice: String, Codable, CaseIterable, Identifiable, Sendable {
    case heart = "af_heart"
    case michael = "am_michael"
    public var id: String { rawValue }
    public var displayName: String { self == .heart ? "Heart · 自然女声" : "Michael · 自然男声" }
    public var shortName: String { self == .heart ? "Heart" : "Michael" }
}

public enum NeuralSpeechAvailability: Equatable, Sendable {
    case available
    case unavailable(String)
    public var isAvailable: Bool { self == .available }
    public var displayName: String {
        switch self {
        case .available: return "CoreML 模型已就绪 · 全程本地离线"
        case .unavailable(let reason): return reason
        }
    }
}

public struct NeuralSpeechAudio: Sendable {
    public let fileURL: URL
    public let durationSeconds: TimeInterval
    public init(fileURL: URL, durationSeconds: TimeInterval) {
        self.fileURL = fileURL; self.durationSeconds = durationSeconds
    }
}

public enum NeuralSpeechSynthesisError: LocalizedError {
    case unavailable(String), emptyText, unsupportedLanguage, synthesisFailed(String)
    public var errorDescription: String? {
        switch self {
        case .unavailable(let reason): return reason
        case .emptyText: return "没有可生成的英文文本"
        case .unsupportedLanguage: return "Kokoro 当前仅支持英文，中文及其他 CJK 文本应使用系统声音"
        case .synthesisFailed(let message): return "本地神经语音生成失败：\(message)"
        }
    }
}

/// Persistent native synthesizer. The actor owns one CoreML pipeline across sentences and
/// performs no Python or external-process discovery, including in debug builds.
public final class NeuralSpeechSynthesisService: @unchecked Sendable {
    private let engine: NativeKokoroEngine
    private let assetDirectory: URL
    private let outputDirectory: URL
    private let idleLock = NSLock()
    private var idleUnloadTask: Task<Void, Never>?

    public nonisolated var availability: NeuralSpeechAvailability {
        let manifestURL = assetDirectory.appendingPathComponent("nexus-installation.json")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: manifestURL),
              (try? decoder.decode(ModelInstallationManifest.self, from: data)) != nil else {
            return .unavailable("尚未安装 CoreML 神经语音包，将使用系统声音")
        }
        return .available
    }

    public init(assetDirectory: URL? = nil) {
        let directory = assetDirectory ?? ModelAssetManager.defaultDirectory()
        self.assetDirectory = directory
        self.engine = NativeKokoroEngine(directory: directory)
        self.outputDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("LexiFlowNeuralSpeech", isDirectory: true)
    }

    public func unload() async {
        idleLock.withLock {
            idleUnloadTask?.cancel()
            idleUnloadTask = nil
        }
        await engine.unload()
    }

    private func scheduleIdleUnload() {
        idleLock.withLock {
            idleUnloadTask?.cancel()
            idleUnloadTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 300_000_000_000) // 5 分钟空闲自动卸载 CoreML 语音模型
                guard !Task.isCancelled, let self else { return }
                await self.engine.unload()
            }
        }
    }

    public func synthesize(text: String, voice: NeuralSpeechVoice, speed: Double) async throws -> NeuralSpeechAudio {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw NeuralSpeechSynthesisError.emptyText }
        guard !SpeechLanguageRouter.requiresSystemVoice(for: cleaned) else {
            throw NeuralSpeechSynthesisError.unsupportedLanguage
        }
        guard availability.isAvailable else {
            throw NeuralSpeechSynthesisError.unavailable("请先在设置 → 语音与音频中下载本地神经语音包")
        }
        let outputURL = outputDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        scheduleIdleUnload()
        do {
            let wav = try await engine.synthesize(text: cleaned, voice: voice, speed: speed)
            try Task.checkCancellation()
            try wav.write(to: outputURL, options: .atomic)
            let file = try AVAudioFile(forReading: outputURL)
            let duration = Double(file.length) / file.processingFormat.sampleRate
            return NeuralSpeechAudio(fileURL: outputURL, durationSeconds: max(0, duration))
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: outputURL)
            throw CancellationError()
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            throw NeuralSpeechSynthesisError.synthesisFailed(error.localizedDescription)
        }
    }
}
