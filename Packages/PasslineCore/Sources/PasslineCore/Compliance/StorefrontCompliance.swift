import Foundation
import Observation
import Synchronization
#if canImport(StoreKit)
import StoreKit
#endif

/// Regional compliance helper determining whether China Mainland (`CHN`) rules apply.
///
/// Resolution priority:
/// 1. App Store storefront country code (`Storefront.current?.countryCode`, ISO 3166-1 alpha-3, e.g. `"CHN"`),
///    cached in App Group `UserDefaults` so non-UI extraction/parsing code can check synchronously.
/// 2. Fallback to `Locale.current.region?.identifier == "CN"` when the storefront has not resolved yet
///    (e.g., first launch before StoreKit responds, signed-out App Store, or iOS Simulator).
public enum StorefrontCompliance {
    public static let chinaMainlandStorefrontCode = "CHN"
    public static let chinaMainlandRegionCode = "CN"

    private static let cachedStorefrontDefaultsKey = "passline.compliance.storefrontCountryCode.v1"

    private struct RuntimeState: Sendable {
        var resolvedStorefrontCode: String?
        var hasOverrideStorefront = false
        var overrideStorefrontCode: String?
        var hasOverrideLocaleRegion = false
        var overrideLocaleRegionCode: String?
    }

    private static let state = Mutex(RuntimeState())

    /// Pure deterministic policy evaluation for China Mainland (`CHN`) compliance.
    public static func evaluateIsChinaMainland(
        storefrontCountryCode: String?,
        localeRegionCode: String?
    ) -> Bool {
        if let normalizedStorefront = normalizeCode(storefrontCountryCode) {
            return normalizedStorefront == chinaMainlandStorefrontCode
        }
        return normalizeCode(localeRegionCode) == chinaMainlandRegionCode
    }

    /// Best currently known App Store storefront country code (alpha-3), if resolved or cached.
    public static var currentStorefrontCountryCode: String? {
        let snapshot = state.withLock { $0 }
        if snapshot.hasOverrideStorefront {
            return normalizeCode(snapshot.overrideStorefrontCode)
        }
        if let resolved = normalizeCode(snapshot.resolvedStorefrontCode) {
            return resolved
        }
        let defaults = UserDefaults(suiteName: PasslineConstants.appGroupID) ?? .standard
        return normalizeCode(defaults.string(forKey: cachedStorefrontDefaultsKey))
    }

    /// Current locale region identifier (alpha-2, e.g. `"CN"`, `"US"`), respecting test overrides.
    public static var currentLocaleRegionCode: String? {
        let snapshot = state.withLock { $0 }
        if snapshot.hasOverrideLocaleRegion {
            return normalizeCode(snapshot.overrideLocaleRegionCode)
        }
        return normalizeCode(Locale.current.region?.identifier)
    }

    /// Synchronous, thread-safe check for whether China Mainland compliance mode is active.
    public static var isChinaMainland: Bool {
        evaluateIsChinaMainland(
            storefrontCountryCode: currentStorefrontCountryCode,
            localeRegionCode: currentLocaleRegionCode
        )
    }

    /// Whether optional third-party BYOK Cloud AI features and outbound requests are permitted.
    public static var isCloudBYOKAllowed: Bool {
        !isChinaMainland
    }

    /// Whether Google Maps navigation handoff should be shown.
    public static var shouldShowGoogleMaps: Bool {
        !isChinaMainland
    }

    /// Whether Amap (高德地图) navigation handoff should be shown.
    public static var shouldShowAmap: Bool {
        isChinaMainland
    }

    /// Updates the resolved App Store storefront country code and optionally caches it in App Group `UserDefaults`.
    public static func updateResolvedStorefrontCode(_ countryCode: String?, persistToDefaults: Bool = true) {
        let normalized = normalizeCode(countryCode)
        state.withLock { state in
            state.resolvedStorefrontCode = normalized
        }
        if persistToDefaults {
            let defaults = UserDefaults(suiteName: PasslineConstants.appGroupID) ?? .standard
            if let normalized {
                defaults.set(normalized, forKey: cachedStorefrontDefaultsKey)
            } else {
                defaults.removeObject(forKey: cachedStorefrontDefaultsKey)
            }
        }
    }

    /// Test seam to deterministically override storefront and/or locale region evaluation.
    /// Pass `.some("CHN")` / `.some("USA")` to force a storefront, `.some(nil)` to force unresolved storefront,
    /// or `nil` to leave that dimension un-overridden.
    public static func setTestingOverride(
        storefrontCountryCode: String?? = nil,
        localeRegionCode: String?? = nil
    ) {
        state.withLock { state in
            if let storefrontCountryCode {
                state.hasOverrideStorefront = true
                state.overrideStorefrontCode = normalizeCode(storefrontCountryCode)
            }
            if let localeRegionCode {
                state.hasOverrideLocaleRegion = true
                state.overrideLocaleRegionCode = normalizeCode(localeRegionCode)
            }
        }
    }

    /// Clears all test overrides.
    public static func resetTestingOverrides() {
        state.withLock { state in
            state.hasOverrideStorefront = false
            state.overrideStorefrontCode = nil
            state.hasOverrideLocaleRegion = false
            state.overrideLocaleRegionCode = nil
        }
    }

    private static func normalizeCode(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed.uppercased()
    }
}

/// Observable `@MainActor` StoreKit storefront monitor for reactive SwiftUI views.
@MainActor
@Observable
public final class StorefrontComplianceMonitor {
    public static let shared = StorefrontComplianceMonitor()

    public private(set) var storefrontCountryCode: String?
    public private(set) var isChinaMainland: Bool

    public var isCloudBYOKAllowed: Bool { !isChinaMainland }
    public var shouldShowGoogleMaps: Bool { !isChinaMainland }
    public var shouldShowAmap: Bool { isChinaMainland }

    @ObservationIgnored
    private var observeTask: Task<Void, Never>?

    public init() {
        self.storefrontCountryCode = StorefrontCompliance.currentStorefrontCountryCode
        self.isChinaMainland = StorefrontCompliance.isChinaMainland
    }

    /// Begins observing `Storefront.current` and `Storefront.updates`. Safe to call multiple times.
    public func startObserving() {
        guard observeTask == nil else { return }
        observeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.refreshNow()
            #if canImport(StoreKit)
            for await storefront in Storefront.updates {
                guard !Task.isCancelled else { break }
                self.applyStorefrontCode(storefront.countryCode)
            }
            #endif
        }
    }

    /// Re-queries `Storefront.current` and updates compliance state.
    public func refreshNow() async {
        #if canImport(StoreKit)
        let current = await Storefront.current
        if let code = current?.countryCode {
            applyStorefrontCode(code)
        } else {
            syncFromComplianceState()
        }
        #else
        syncFromComplianceState()
        #endif
    }

    /// Applies a resolved storefront country code and updates cached + observable state.
    public func applyStorefrontCode(_ code: String?, persistToDefaults: Bool = true) {
        StorefrontCompliance.updateResolvedStorefrontCode(code, persistToDefaults: persistToDefaults)
        syncFromComplianceState()
    }

    /// Refreshes observable properties from `StorefrontCompliance` (including any test overrides).
    public func syncFromComplianceState() {
        storefrontCountryCode = StorefrontCompliance.currentStorefrontCountryCode
        isChinaMainland = StorefrontCompliance.isChinaMainland
    }
}
