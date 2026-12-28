import Foundation
import Security

public enum KeychainStore {
    private static let service = "cn.mercwhl.Passline.secrets"

    public static func save(_ value: String, account: String) {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            delete(account: account)
            return
        }
        guard let data = trimmed.data(using: .utf8) else { return }

        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        SecItemDelete(baseQuery as CFDictionary)

        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    public static func load(account: String) -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let string = String(data: data, encoding: .utf8) else {
            return ""
        }
        return string
    }

    public static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

public enum AIParsingStrategy: String, CaseIterable, Codable, Sendable, Identifiable {
    case onDeviceFirst
    case cloudFirst
    case offlineOnly

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .onDeviceFirst: String(localized: "Apple On-Device First (Free & Offline)", bundle: .module)
        case .cloudFirst: String(localized: "Cloud AI First (BYOK)", bundle: .module)
        case .offlineOnly: String(localized: "Offline Only (Local Barcodes & Rules)", bundle: .module)
        }
    }

    public static func availableStrategies(
        allowCloudAI: Bool = StorefrontCompliance.isCloudBYOKAllowed
    ) -> [AIParsingStrategy] {
        allowCloudAI ? allCases : [.onDeviceFirst, .offlineOnly]
    }

    public var subtitle: String {
        subtitle(allowCloudAI: StorefrontCompliance.isCloudBYOKAllowed)
    }

    public func subtitle(allowCloudAI: Bool) -> String {
        switch self {
        case .onDeviceFirst:
            if allowCloudAI {
                return String(localized: "Uses Apple's free on-device model first, falling back to optional Cloud AI or local extraction.", bundle: .module)
            }
            return String(localized: "Uses Apple's free on-device model first, falling back to local offline extraction.", bundle: .module)
        case .cloudFirst:
            return String(localized: "Uses your configured OpenAI / Gemini API first, falling back to on-device or local extraction when offline.", bundle: .module)
        case .offlineOnly:
            return String(localized: "Never sends network requests—extracts barcodes via local Vision and lets you fill details manually.", bundle: .module)
        }
    }
}

public enum CloudAIProviderKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case openAICompatible
    case geminiNative

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openAICompatible: String(localized: "OpenAI Compatible", bundle: .module)
        case .geminiNative: String(localized: "Google Gemini Native", bundle: .module)
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .openAICompatible: "https://api.openai.com/v1"
        case .geminiNative: "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openAICompatible: "gpt-4.1-mini"
        case .geminiNative: "gemini-2.5-flash"
        }
    }
}

public struct AIConfiguration: Codable, Sendable, Equatable {
    public var strategy: AIParsingStrategy
    public var cloudProvider: CloudAIProviderKind
    public var openAIBaseURL: String
    public var openAIModel: String
    public var geminiBaseURL: String
    public var geminiModel: String
    /// When enabled, cloud AI only receives locally OCR-extracted text and never raw images/PDF pages.
    public var sendOCRTextOnlyToCloud: Bool
    /// Explicit user opt-in consent before sending voucher text or images to a third-party cloud AI provider (Guideline 5.1.2(i)).
    public var hasConsentedToCloudAIDataSharing: Bool

    public init(
        strategy: AIParsingStrategy = .onDeviceFirst,
        cloudProvider: CloudAIProviderKind = .geminiNative,
        openAIBaseURL: String = CloudAIProviderKind.openAICompatible.defaultBaseURL,
        openAIModel: String = CloudAIProviderKind.openAICompatible.defaultModel,
        geminiBaseURL: String = CloudAIProviderKind.geminiNative.defaultBaseURL,
        geminiModel: String = CloudAIProviderKind.geminiNative.defaultModel,
        sendOCRTextOnlyToCloud: Bool = false,
        hasConsentedToCloudAIDataSharing: Bool = false
    ) {
        self.strategy = strategy
        self.cloudProvider = cloudProvider
        self.openAIBaseURL = openAIBaseURL
        self.openAIModel = openAIModel
        self.geminiBaseURL = geminiBaseURL
        self.geminiModel = geminiModel
        self.sendOCRTextOnlyToCloud = sendOCRTextOnlyToCloud
        self.hasConsentedToCloudAIDataSharing = hasConsentedToCloudAIDataSharing
    }

    private enum CodingKeys: String, CodingKey {
        case strategy
        case cloudProvider
        case openAIBaseURL
        case openAIModel
        case geminiBaseURL
        case geminiModel
        case sendOCRTextOnlyToCloud
        case hasConsentedToCloudAIDataSharing
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.strategy = try container.decodeIfPresent(AIParsingStrategy.self, forKey: .strategy) ?? .onDeviceFirst
        self.cloudProvider = try container.decodeIfPresent(CloudAIProviderKind.self, forKey: .cloudProvider) ?? .geminiNative
        self.openAIBaseURL = try container.decodeIfPresent(String.self, forKey: .openAIBaseURL) ?? CloudAIProviderKind.openAICompatible.defaultBaseURL
        self.openAIModel = try container.decodeIfPresent(String.self, forKey: .openAIModel) ?? CloudAIProviderKind.openAICompatible.defaultModel
        self.geminiBaseURL = try container.decodeIfPresent(String.self, forKey: .geminiBaseURL) ?? CloudAIProviderKind.geminiNative.defaultBaseURL
        self.geminiModel = try container.decodeIfPresent(String.self, forKey: .geminiModel) ?? CloudAIProviderKind.geminiNative.defaultModel
        self.sendOCRTextOnlyToCloud = try container.decodeIfPresent(Bool.self, forKey: .sendOCRTextOnlyToCloud) ?? false
        self.hasConsentedToCloudAIDataSharing = try container.decodeIfPresent(Bool.self, forKey: .hasConsentedToCloudAIDataSharing) ?? false
    }

    public static let openAIKeyAccount = "byok.openai.apikey"
    public static let geminiKeyAccount = "byok.gemini.apikey"
    private static let defaultsKey = "passline.ai.configuration.v1"

    public var activeAPIKey: String {
        switch cloudProvider {
        case .openAICompatible: KeychainStore.load(account: Self.openAIKeyAccount)
        case .geminiNative: KeychainStore.load(account: Self.geminiKeyAccount)
        }
    }

    public var hasConfiguredCloudKey: Bool {
        !activeAPIKey.isEmpty
    }

    public var canUseCloudAI: Bool {
        canUseCloudAI(isChinaMainland: StorefrontCompliance.isChinaMainland)
    }

    public func canUseCloudAI(
        isChinaMainland: Bool,
        apiKeyOverride: String? = nil
    ) -> Bool {
        let effectiveKey = (apiKeyOverride ?? activeAPIKey).trimmingCharacters(in: .whitespacesAndNewlines)
        return !isChinaMainland && !effectiveKey.isEmpty && hasConsentedToCloudAIDataSharing
    }

    public static func load() -> AIConfiguration {
        let defaults = UserDefaults(suiteName: PasslineConstants.appGroupID) ?? .standard
        guard let data = defaults.data(forKey: defaultsKey),
              let config = try? JSONDecoder().decode(AIConfiguration.self, from: data) else {
            return AIConfiguration()
        }
        return config
    }

    public func save() {
        let defaults = UserDefaults(suiteName: PasslineConstants.appGroupID) ?? .standard
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.defaultsKey)
        }
    }
}
