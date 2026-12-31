import Foundation
import CryptoKit
#if os(macOS)
import IOKit
#endif

/// 自定义全局快捷键配置（Carbon keyCode + modifiers）。
public struct CustomHotKey: Codable, Sendable, Equatable {
    public var keyCode: UInt32
    public var modifiers: UInt32

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }
}

/// 仅用于读取旧版本已移除字段的迁移键。
private enum LegacyAICodingKeys: String, CodingKey {
    case aiEnabled
}

/// 应用偏好（UserDefaults 中以 JSON Data 存储）。新增字段必须 decodeIfPresent 提供默认值。
public struct AppPreferences: Codable, Sendable, Equatable {
    public var clipboardFallbackEnabled: Bool = true
    public var desiredRetention: Double = 0.90
    public var dailyNewLimit: Int = 10
    public var dailyReviewLimit: Int = 30
    public var defaultReviewMode: String = ReviewMode.flashcard.rawValue
    public var onboardingCompleted: Bool = false
    public var dailyReminderEnabled: Bool = false
    public var trialStartedAt: Date?
    public var hasCompletedFirstBackup: Bool = false
    public var appearance: String = "system"
    public var accentStyle: String = "indigo"          // "indigo" | "system"
    public var fontScale: String = "standard"          // "small" | "standard" | "large"
    public var defaultHomeSection: String = "translate" // "translate" | "today" | "auto"
    public var customHotKeys: [String: CustomHotKey] = [:]
    public var translateSourceRatio: Double = 0.26
    public var panelPosition: String = "mouse"
    public var neuralVoice: String = "heart"
    public var autoTranslateDirection: Bool = true
    public var autoCollectAfterLookup: Bool = false
    public var doubleClickLookupEnabled: Bool = false
    public var doubleClickExcludedBundleIDs: [String] = []
    /// 隐私底线：默认关闭，仅用户开启或手动点击“加载实拍图”时才请求 Wikimedia Commons。
    public var allowOnlineWordPhotos: Bool = false
    /// 默认翻译结果来源：google / baidu / local
    public var translationEngine: String = TranslationEngineMode.google.rawValue
    /// 百度翻译开放平台 APP ID（密钥保存在本机 Keychain/UserDefaults，不进入代码库）
    public var baiduAppID: String = ""
    /// LanguageTool 修订服务地址（默认官方公开接口，可填自建 Docker 地址）
    public var languageToolEndpoint: String = LanguageToolClient.defaultEndpoint
    public var languageToolEnabled: Bool = true
    // AI 设置（默认零配置内置 0.6B 离线模型；密钥不在此处保存，仅保存非敏感配置）。
    public var aiProvider: String = AIProviderKind.embedded.rawValue
    public var aiBaseURL: String = AIProviderKind.embedded.defaultBaseURL
    public var aiModel: String = LocalLLMModelSpec.qwen3_0_6B.displayName
    public var aiAnthropicVersion: String = "2023-06-01"

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clipboardFallbackEnabled = try c.decodeIfPresent(Bool.self, forKey: .clipboardFallbackEnabled) ?? true
        desiredRetention = try c.decodeIfPresent(Double.self, forKey: .desiredRetention) ?? 0.90
        dailyNewLimit = try c.decodeIfPresent(Int.self, forKey: .dailyNewLimit) ?? 10
        dailyReviewLimit = try c.decodeIfPresent(Int.self, forKey: .dailyReviewLimit) ?? 30
        defaultReviewMode = try c.decodeIfPresent(String.self, forKey: .defaultReviewMode) ?? ReviewMode.flashcard.rawValue
        onboardingCompleted = try c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
        dailyReminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .dailyReminderEnabled) ?? false
        trialStartedAt = try c.decodeIfPresent(Date.self, forKey: .trialStartedAt)
        hasCompletedFirstBackup = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedFirstBackup) ?? false
        appearance = try c.decodeIfPresent(String.self, forKey: .appearance) ?? "system"
        accentStyle = try c.decodeIfPresent(String.self, forKey: .accentStyle) ?? "indigo"
        fontScale = try c.decodeIfPresent(String.self, forKey: .fontScale) ?? "standard"
        defaultHomeSection = try c.decodeIfPresent(String.self, forKey: .defaultHomeSection) ?? "translate"
        customHotKeys = try c.decodeIfPresent([String: CustomHotKey].self, forKey: .customHotKeys) ?? [:]
        translateSourceRatio = try c.decodeIfPresent(Double.self, forKey: .translateSourceRatio) ?? 0.26
        panelPosition = try c.decodeIfPresent(String.self, forKey: .panelPosition) ?? "mouse"
        neuralVoice = try c.decodeIfPresent(String.self, forKey: .neuralVoice) ?? "heart"
        autoTranslateDirection = try c.decodeIfPresent(Bool.self, forKey: .autoTranslateDirection) ?? true
        autoCollectAfterLookup = try c.decodeIfPresent(Bool.self, forKey: .autoCollectAfterLookup) ?? false
        doubleClickLookupEnabled = try c.decodeIfPresent(Bool.self, forKey: .doubleClickLookupEnabled) ?? false
        doubleClickExcludedBundleIDs = try c.decodeIfPresent([String].self, forKey: .doubleClickExcludedBundleIDs) ?? []
        allowOnlineWordPhotos = try c.decodeIfPresent(Bool.self, forKey: .allowOnlineWordPhotos) ?? false
        translationEngine = try c.decodeIfPresent(String.self, forKey: .translationEngine) ?? TranslationEngineMode.google.rawValue
        baiduAppID = try c.decodeIfPresent(String.self, forKey: .baiduAppID) ?? ""
        languageToolEndpoint = try c.decodeIfPresent(String.self, forKey: .languageToolEndpoint) ?? LanguageToolClient.defaultEndpoint
        languageToolEnabled = try c.decodeIfPresent(Bool.self, forKey: .languageToolEnabled) ?? true
        // 旧版本 AI 默认关闭且默认指向 OpenAI；未主动启用过的旧配置自动升级为内置 0.6B 零配置引擎。
        let legacyContainer = try? decoder.container(keyedBy: LegacyAICodingKeys.self)
        let legacyAIEnabled = (try? legacyContainer?.decodeIfPresent(Bool.self, forKey: .aiEnabled)) ?? false
        var decodedProvider = try c.decodeIfPresent(String.self, forKey: .aiProvider) ?? AIProviderKind.embedded.rawValue
        var decodedBaseURL = try c.decodeIfPresent(String.self, forKey: .aiBaseURL) ?? AIProviderKind.embedded.defaultBaseURL
        var decodedModel = try c.decodeIfPresent(String.self, forKey: .aiModel) ?? LocalLLMModelSpec.qwen3_0_6B.displayName
        if !legacyAIEnabled,
           decodedProvider == AIProviderKind.openAICompatible.rawValue,
           decodedBaseURL == AIProviderKind.openAICompatible.defaultBaseURL,
           decodedModel == AIProviderKind.openAICompatible.defaultModel {
            decodedProvider = AIProviderKind.embedded.rawValue
            decodedBaseURL = AIProviderKind.embedded.defaultBaseURL
            decodedModel = LocalLLMModelSpec.qwen3_0_6B.displayName
        }
        aiProvider = decodedProvider
        aiBaseURL = decodedBaseURL
        aiModel = decodedModel
        aiAnthropicVersion = try c.decodeIfPresent(String.self, forKey: .aiAnthropicVersion) ?? "2023-06-01"
    }

    public var fontScaleMultiplier: Double {
        switch fontScale {
        case "small": return 0.92
        case "large": return 1.15
        default: return 1.0
        }
    }

    public var schedulerConfig: SchedulerConfig {
        var c = SchedulerConfig()
        c.desiredRetention = min(max(desiredRetention, 0.75), 0.97)
        c.dailyNewLimit = max(0, min(dailyNewLimit, 100))
        c.dailyReviewLimit = max(0, min(dailyReviewLimit, 500))
        return c
    }

    public var reviewMode: ReviewMode {
        ReviewMode(rawValue: defaultReviewMode) ?? .flashcard
    }
}

public enum PreferencesCodec {
    public static func decode(_ data: Data?) -> AppPreferences {
        guard let data, !data.isEmpty else { return AppPreferences() }
        do {
            return try JSONDecoder().decode(AppPreferences.self, from: data)
        } catch {
            // 偏好文件损坏：不覆盖原数据由调用方处理；这里返回默认，调用方应另行备份原始 Data。
            return AppPreferences()
        }
    }

    public static func encode(_ preferences: AppPreferences) -> Data {
        (try? JSONEncoder().encode(preferences)) ?? Data()
    }
}

// MARK: - Trial / License math

public struct LicensePayload: Codable, Sendable, Equatable {
    public var product: String
    public var email: String?
    public var variant: String
    public var issuedAt: Int
    public var expiresAt: Int?
    public var machineHash: String?
    public var licenseID: String

    public init(product: String = "mac",
                email: String? = nil,
                variant: String = "standard",
                issuedAt: Int = Int(Date().timeIntervalSince1970),
                expiresAt: Int? = nil,
                machineHash: String? = nil,
                licenseID: String = UUID().uuidString) {
        self.product = product
        self.email = email
        self.variant = variant
        self.issuedAt = issuedAt
        self.expiresAt = expiresAt
        self.machineHash = machineHash
        self.licenseID = licenseID
    }
}

public enum LicenseVerifier {
    public static let keyPrefix = "LEX1-"
    /// XOR 混淆后的 Ed25519 发布公钥（防止二进制中明文搜字符串替换公钥）。
    /// 私钥仅保存在本机 `~/.lexiflow-keys/ed25519-private.key`，绝不进入 App 或 Git 仓库。
    private static let xorMask: UInt8 = 0x5A
    private static let obfuscatedPublicKeyBytes: [UInt8] = [
        0xF1, 0x1A, 0xE6, 0xD4, 0xEF, 0xF9, 0x30, 0x30,
        0x0E, 0xF7, 0xA2, 0x50, 0x8F, 0xD5, 0x8D, 0xC2,
        0xFD, 0xA6, 0x42, 0xD0, 0xA9, 0x13, 0x7A, 0x4A,
        0xDF, 0x90, 0x05, 0x97, 0xEE, 0x0F, 0xD3, 0xAD
    ]

    public static var embeddedPublicKeyBase64: String {
        let raw = Data(obfuscatedPublicKeyBytes.map { $0 ^ xorMask })
        return raw.base64EncodedString()
    }

    public enum VerifyError: Error, Equatable {
        case malformed
        case badBase64
        case invalidSignature
        case invalidPayload
        case wrongProduct
        case expired
        case machineMismatch
    }

    /// 获取本机硬件 UUID 的单向哈希前 16 位（仅在许可显式包含 machineHash 时用于本地比对，绝不联网上报）。
    public static func currentMachineHash() -> String? {
        #if os(macOS)
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let uuid = IORegistryEntryCreateCFProperty(service, "IOPlatformUUID" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? String, !uuid.isEmpty else {
            return nil
        }
        let digest = SHA256.hash(data: Data("lexiflow-v1:\(uuid)".utf8))
        return digest.prefix(8).map { String(format: "%02x", $0) }.joined()
        #else
        return nil
        #endif
    }

    public static func verify(key: String,
                              publicKeyBase64: String = embeddedPublicKeyBase64,
                              now: Date = Date(),
                              machineHashProvider: () -> String? = currentMachineHash) throws -> LicensePayload {
        let trimmed = key.trimmed
        guard trimmed.hasPrefix(keyPrefix) else { throw VerifyError.malformed }
        let body = String(trimmed.dropFirst(keyPrefix.count))
        let parts = body.split(separator: ".", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { throw VerifyError.malformed }
        let payloadText = parts[0]
        guard let payloadData = base64URLDecode(payloadText),
              let signature = base64URLDecode(parts[1]),
              let publicKeyData = Data(base64Encoded: publicKeyBase64) else {
            throw VerifyError.badBase64
        }
        let publicKey: Curve25519.Signing.PublicKey
        do {
            publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData)
        } catch {
            throw VerifyError.badBase64
        }
        guard publicKey.isValidSignature(signature, for: Data(payloadText.utf8)) else {
            throw VerifyError.invalidSignature
        }
        guard let payload = try? JSONDecoder().decode(LicensePayload.self, from: payloadData) else {
            throw VerifyError.invalidPayload
        }
        guard payload.product == "mac" else { throw VerifyError.wrongProduct }
        if let exp = payload.expiresAt, Int(now.timeIntervalSince1970) > exp {
            throw VerifyError.expired
        }
        if let boundMachine = payload.machineHash, !boundMachine.isEmpty {
            guard let local = machineHashProvider(), local.lowercased() == boundMachine.lowercased() else {
                throw VerifyError.machineMismatch
            }
        }
        return payload
    }

    public static func sign(payload: LicensePayload, privateKeyRawBase64: String) throws -> String {
        let payloadData = try JSONEncoder().encode(payload)
        let payloadText = base64URLEncode(payloadData)
        let keyData = base64URLDecode(privateKeyRawBase64) ?? Data()
        let privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: keyData)
        let signature = try privateKey.signature(for: Data(payloadText.utf8))
        return keyPrefix + payloadText + "." + base64URLEncode(signature)
    }

    public static func generateTestKeyPair() -> (publicKeyBase64: String, privateKeyRawBase64: String) {
        let privateKey = Curve25519.Signing.PrivateKey()
        return (privateKey.publicKey.rawRepresentation.base64EncodedString(),
                privateKey.rawRepresentation.base64EncodedString())
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var s = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = s.count % 4
        if remainder > 0 { s += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: s)
    }
}

public enum TrialState: Sendable, Equatable {
    case trial(daysLeft: Int)
    case licensed(LicensePayload)
    case expired

    public var isLicensed: Bool {
        if case .licensed = self { return true }
        return false
    }

    public var canAddContent: Bool {
        switch self {
        case .licensed, .trial: return true
        case .expired: return false
        }
    }

    public var badgeText: String {
        switch self {
        case .trial(let days): return "试用剩余 \(max(0, days)) 天"
        case .licensed(let payload): return "已激活 · \(payload.variant)"
        case .expired: return "试用已结束 · 只读模式"
        }
    }
}

public enum LicenseStateMachine {
    public static let trialDays = 14

    public static func evaluate(trialStartedAt: Date?, licenseKey: String?, publicKeyBase64: String = LicenseVerifier.embeddedPublicKeyBase64,
                                now: Date = Date()) -> TrialState {
        if let licenseKey, !licenseKey.trimmed.isEmpty,
           let payload = try? LicenseVerifier.verify(key: licenseKey, publicKeyBase64: publicKeyBase64) {
            return .licensed(payload)
        }
        guard let start = trialStartedAt else {
            return .trial(daysLeft: trialDays)
        }
        let elapsed = now.timeIntervalSince(start)
        let remaining = Double(trialDays) * 86400 - elapsed
        if remaining <= 0 { return .expired }
        let days = Int(ceil(remaining / 86400))
        return .trial(daysLeft: max(1, days))
    }
}
