import Foundation
import FluidAudio

/// In-process Kokoro inference using native Swift and CoreML. No Python executable, subprocess,
/// embedded model, network inference, or per-frame CPU vertex work is involved.
public actor NativeKokoroEngine {
    private let manager: KokoroAneManager

    public init(directory: URL? = nil) {
        manager = KokoroAneManager(directory: directory)
    }

    public func prepare(preloadVoices: Set<String> = []) async throws {
        try await manager.initialize(preloadVoices: preloadVoices)
    }

    public func synthesize(text: String, voice: NeuralSpeechVoice, speed: Double) async throws -> Data {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw NeuralSpeechSynthesisError.emptyText }
        guard !SpeechLanguageRouter.requiresSystemVoice(for: cleaned) else {
            throw NeuralSpeechSynthesisError.unsupportedLanguage
        }
        try await prepare(preloadVoices: [voice.rawValue])
        return try await manager.synthesize(text: cleaned, voice: voice.rawValue, speed: Float(min(1.35, max(0.55, speed))))
    }

    public func unload() async {
        await manager.cleanup()
    }
}
