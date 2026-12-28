import Foundation

/// Coordinates the 3-tier parsing pipeline:
/// Layer 1: Deterministic (.pkpass / Vision barcodes + OCR / local heuristics)
/// Layer 2: Free On-Device Apple FoundationModels (iOS 27 native multimodal / iOS 26 text)
/// Layer 3: Optional BYOK Cloud AI (OpenAI-compatible / Google Gemini)
public enum VoucherParsingOrchestrator {
    public static func parse(
        bundle: ExtractedInputBundle,
        config: AIConfiguration = .load(),
        forceCloud: Bool = false,
        isChinaMainland: Bool = StorefrontCompliance.isChinaMainland,
        apiKeyOverride: String? = nil
    ) async -> ParsedVoucherDraft {
        // 1. `.pkpass` already contains exact structured JSON — zero AI needed unless explicitly overridden
        if bundle.pkpassParsed != nil && (!forceCloud || isChinaMainland) {
            return LocalHeuristicParser.parse(bundle: bundle)
        }

        // 2. Explicit "Re-parse with Cloud AI" action from the Confirm Sheet (hard-blocked in China Mainland)
        if forceCloud {
            guard !isChinaMainland else {
                return LocalHeuristicParser.parse(bundle: bundle)
            }
            do {
                return try await CloudBYOKParser.parse(
                    bundle: bundle,
                    config: config,
                    isChinaMainland: isChinaMainland,
                    apiKeyOverride: apiKeyOverride
                )
            } catch {
                var fallback = LocalHeuristicParser.parse(bundle: bundle)
                fallback.parseWarning = error.localizedDescription
                return fallback
            }
        }

        // 3. Respect configured parsing strategy with seamless fallback (hard-skip Layer 3 in China Mainland)
        let effectiveStrategy: AIParsingStrategy = (isChinaMainland && config.strategy == .cloudFirst)
            ? .onDeviceFirst
            : config.strategy

        switch effectiveStrategy {
        case .offlineOnly:
            return LocalHeuristicParser.parse(bundle: bundle)

        case .onDeviceFirst:
            // Try free Apple FoundationModels first (iOS 27 multimodal / iOS 26 text)
            do {
                if let onDeviceDraft = try await AppleFoundationModelsParser.parse(bundle: bundle) {
                    return onDeviceDraft
                }
            } catch {
                // Fall through to optional cloud or local heuristic
            }

            // If on-device AI is unavailable, try user-consented BYOK cloud (disabled in China Mainland)
            if !isChinaMainland && config.canUseCloudAI(isChinaMainland: isChinaMainland, apiKeyOverride: apiKeyOverride) {
                do {
                    return try await CloudBYOKParser.parse(
                        bundle: bundle,
                        config: config,
                        isChinaMainland: isChinaMainland,
                        apiKeyOverride: apiKeyOverride
                    )
                } catch {
                    var fallback = LocalHeuristicParser.parse(bundle: bundle)
                    let reason = error.localizedDescription
                    fallback.parseWarning = String(localized: "On-device model unavailable; Cloud AI failed: \(reason)", bundle: .module)
                    return fallback
                }
            }

            return LocalHeuristicParser.parse(bundle: bundle)

        case .cloudFirst:
            if !isChinaMainland && config.canUseCloudAI(isChinaMainland: isChinaMainland, apiKeyOverride: apiKeyOverride) {
                do {
                    return try await CloudBYOKParser.parse(
                        bundle: bundle,
                        config: config,
                        isChinaMainland: isChinaMainland,
                        apiKeyOverride: apiKeyOverride
                    )
                } catch {
                    // Offline or cloud error → smoothly degrade to free on-device FoundationModels
                    if let onDevice = try? await AppleFoundationModelsParser.parse(bundle: bundle) {
                        var draft = onDevice
                        draft.parseWarning = String(localized: "Cloud AI unavailable; switched to Apple On-Device Model", bundle: .module)
                        return draft
                    }
                    var fallback = LocalHeuristicParser.parse(bundle: bundle)
                    let reason = error.localizedDescription
                    fallback.parseWarning = String(localized: "Cloud AI failed; used local extraction: \(reason)", bundle: .module)
                    return fallback
                }
            }
            if let onDevice = try? await AppleFoundationModelsParser.parse(bundle: bundle) {
                return onDevice
            }
            return LocalHeuristicParser.parse(bundle: bundle)
        }
    }
}
