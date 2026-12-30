import Foundation

/// Deterministic, offline script routing for local speech. Kokoro's installed voices are English-only;
/// CJK text must use an appropriate AVSpeechSynthesisVoice instead of being transliterated into noise.
public enum SpeechLanguageRouter {
    public static func requiresSystemVoice(for text: String) -> Bool {
        systemLanguageOverride(for: text, nativeLanguageCode: "zh-Hans") != nil
    }

    public static func systemLanguageCode(
        for text: String,
        preferredEnglishAccent: String,
        nativeLanguageCode: String = "zh-Hans"
    ) -> String {
        systemLanguageOverride(for: text, nativeLanguageCode: nativeLanguageCode) ?? preferredEnglishAccent
    }

    public static func containsHanScript(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x3400...0x4DBF).contains(value) ||
                (0x4E00...0x9FFF).contains(value) ||
                (0xF900...0xFAFF).contains(value) ||
                (0x20000...0x2FA1F).contains(value)
        }
    }

    private static func systemLanguageOverride(for text: String, nativeLanguageCode: String) -> String? {
        if containsJapaneseKana(text) { return "ja-JP" }
        if containsHangul(text) { return "ko-KR" }
        if containsHanScript(text) {
            let native = nativeLanguageCode.lowercased()
            if native.hasPrefix("ja") { return "ja-JP" }
            if native.hasPrefix("ko") { return "ko-KR" }
            return "zh-CN"
        }
        return nil
    }

    private static func containsJapaneseKana(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3040...0x30FF).contains($0.value) || (0x31F0...0x31FF).contains($0.value) }
    }

    private static func containsHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let value = scalar.value
            return (0x1100...0x11FF).contains(value) ||
                (0x3130...0x318F).contains(value) ||
                (0xAC00...0xD7AF).contains(value)
        }
    }
}
