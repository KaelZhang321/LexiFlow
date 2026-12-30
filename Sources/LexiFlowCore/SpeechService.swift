import Foundation
import AVFoundation

/// 语音播报统一入口：英语默认使用本地 Kokoro CoreML 神经语音（真人模拟自然声音），
/// 中文/日韩文本或模型不可用时回退到 macOS 系统语音（优先高质量系统 voice）。
@MainActor
public final class SpeechService {
    private let synthesizer = AVSpeechSynthesizer()
    private let neuralService = NeuralSpeechSynthesisService()
    private var audioPlayer: AVAudioPlayer?
    private var neuralTask: Task<Void, Never>?
    private var generation = 0
    public var preferredVoice: NeuralSpeechVoice = .heart

    public init() {}

    public var isSpeaking: Bool {
        synthesizer.isSpeaking || (audioPlayer?.isPlaying ?? false)
    }

    public var isNeuralAvailable: Bool {
        neuralService.availability.isAvailable
    }

    public var neuralAvailabilityText: String {
        neuralService.availability.displayName
    }

    public func speak(text: String, language: String = "en", accent: String = "us") {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stop()
        generation += 1
        let token = generation

        let preferredEnglishAccent = accent == "uk" ? "en-GB" : "en-US"
        let systemLanguage = SpeechLanguageRouter.systemLanguageCode(
            for: trimmed,
            preferredEnglishAccent: preferredEnglishAccent,
            nativeLanguageCode: "zh-Hans"
        )

        let canUseNeural = language.lowercased().hasPrefix("en")
            && !SpeechLanguageRouter.requiresSystemVoice(for: trimmed)
            && neuralService.availability.isAvailable

        guard canUseNeural else {
            speakSystem(trimmed, language: systemLanguage)
            return
        }

        let voice = preferredVoice
        neuralTask = Task { [weak self] in
            guard let self else { return }
            do {
                let audio = try await self.neuralService.synthesize(text: trimmed, voice: voice, speed: 1.0)
                try Task.checkCancellation()
                guard token == self.generation else { return }
                let player = try AVAudioPlayer(contentsOf: audio.fileURL)
                player.prepareToPlay()
                self.audioPlayer = player
                player.play()
            } catch {
                guard !Task.isCancelled, token == self.generation else { return }
                self.speakSystem(trimmed, language: systemLanguage)
            }
        }
    }

    public func stop() {
        generation += 1
        neuralTask?.cancel()
        neuralTask = nil
        audioPlayer?.stop()
        audioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func speakSystem(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestSystemVoice(for: language)
        utterance.rate = 0.47
        synthesizer.speak(utterance)
    }

    private func bestSystemVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let target = language.lowercased()
        let prefix = String(target.prefix(2))
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.lowercased().hasPrefix(prefix)
        }
        let sorted = voices.sorted { $0.quality.rawValue > $1.quality.rawValue }
        return sorted.first ?? AVSpeechSynthesisVoice(language: language)
    }
}
