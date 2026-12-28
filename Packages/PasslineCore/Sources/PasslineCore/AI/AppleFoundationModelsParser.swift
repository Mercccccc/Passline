import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Categorized availability state for Apple's on-device FoundationModels engine.
public enum OnDeviceAIStateKind: String, Sendable, Equatable {
    case availableMultimodal
    case availableTextOnly
    case simulatorUnsupported
    case modelDownloading
    case notEnabled
    case deviceUnsupported
}

public struct OnDeviceAIStatus: Sendable, Equatable {
    public let stateKind: OnDeviceAIStateKind
    public let isAvailable: Bool
    public let supportsMultimodalImages: Bool
    public let summary: String
    public let detailGuidance: String
    public let technicalReason: String

    public init(
        stateKind: OnDeviceAIStateKind,
        isAvailable: Bool,
        supportsMultimodalImages: Bool,
        summary: String,
        detailGuidance: String,
        technicalReason: String
    ) {
        self.stateKind = stateKind
        self.isAvailable = isAvailable
        self.supportsMultimodalImages = supportsMultimodalImages
        self.summary = summary
        self.detailGuidance = detailGuidance
        self.technicalReason = technicalReason
    }
}

/// On-device zero-cost AI parser powered by Apple's FoundationModels framework.
/// - iOS 27+: Uses native multimodal `Attachment(cgImage)` + `@Generable` structured output when `.vision` capability is supported.
/// - iOS 26: Uses Vision OCR / PDFKit text + `@Generable` structured output.
public enum AppleFoundationModelsParser {
    /// Evaluates the current availability of `SystemLanguageModel.default`.
    /// Because `SystemLanguageModel` conforms to `Observation.Observable`, calling this method
    /// inside a SwiftUI `View.body` automatically subscribes the view to live availability changes.
    public static func availabilityStatus(
        allowCloudAI: Bool = StorefrontCompliance.isCloudBYOKAllowed
    ) -> OnDeviceAIStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            switch model.availability {
            case .available:
                if #available(iOS 27.0, macOS 27.0, *), model.capabilities.contains(.vision) {
                    return OnDeviceAIStatus(
                        stateKind: .availableMultimodal,
                        isAvailable: true,
                        supportsMultimodalImages: true,
                        summary: String(localized: "Ready · On-Device Multimodal (Free & Offline)", bundle: .module),
                        detailGuidance: String(localized: "Apple's on-device multimodal model is ready. It can extract travel vouchers directly from images, screenshots, and PDFs offline with no cloud API key required.", bundle: .module),
                        technicalReason: "available_vision"
                    )
                } else {
                    return OnDeviceAIStatus(
                        stateKind: .availableTextOnly,
                        isAvailable: true,
                        supportsMultimodalImages: false,
                        summary: String(localized: "Ready · Apple On-Device Text Model (Free & Offline)", bundle: .module),
                        detailGuidance: String(localized: "Apple's on-device text model is ready. Combined with local Vision OCR and PDFKit text, it extracts voucher details offline for free.", bundle: .module),
                        technicalReason: "available_text"
                    )
                }
            case .unavailable(let reason):
                #if targetEnvironment(simulator)
                return OnDeviceAIStatus(
                    stateKind: .simulatorUnsupported,
                    isAvailable: false,
                    supportsMultimodalImages: false,
                    summary: String(localized: "Unavailable in Current Environment", bundle: .module),
                    detailGuidance: String(localized: "The on-device model runs on Apple Intelligence-compatible iPhone hardware. Offline local parsing is active automatically—barcodes, .pkpass, and OCR continue working normally.", bundle: .module),
                    technicalReason: "simulator_unavailable"
                )
                #else
                switch reason {
                case .modelNotReady:
                    return OnDeviceAIStatus(
                        stateKind: .modelDownloading,
                        isAvailable: false,
                        supportsMultimodalImages: false,
                        summary: String(localized: "Waiting for On-Device Model", bundle: .module),
                        detailGuidance: String(localized: "Apple Intelligence prepares its on-device model in the background while connected to Wi-Fi and charging. Check Settings → Apple Intelligence & Siri for progress.", bundle: .module),
                        technicalReason: "model_not_ready"
                    )
                case .appleIntelligenceNotEnabled:
                    return OnDeviceAIStatus(
                        stateKind: .notEnabled,
                        isAvailable: false,
                        supportsMultimodalImages: false,
                        summary: String(localized: "Apple Intelligence Is Off", bundle: .module),
                        detailGuidance: String(localized: "Enable Apple Intelligence in Settings → Apple Intelligence & Siri to unlock free on-device voucher parsing once the model finishes preparing.", bundle: .module),
                        technicalReason: "not_enabled"
                    )
                case .deviceNotEligible:
                    let guidance = allowCloudAI
                        ? String(localized: "Apple Intelligence is not available on this device or in this region. Passline still extracts barcodes and OCR text 100% offline, and you can optionally configure Cloud AI below.", bundle: .module)
                        : String(localized: "Apple Intelligence is not available on this device or in this region. Passline still extracts barcodes, .pkpass passes, and OCR text 100% offline.", bundle: .module)
                    return OnDeviceAIStatus(
                        stateKind: .deviceUnsupported,
                        isAvailable: false,
                        supportsMultimodalImages: false,
                        summary: String(localized: "Not Supported on This Device or Region", bundle: .module),
                        detailGuidance: guidance,
                        technicalReason: "device_not_eligible"
                    )
                @unknown default:
                    let guidance = allowCloudAI
                        ? String(localized: "The system on-device model is currently unavailable. Passline has automatically fallen back to local offline parsing, and you can optionally configure Cloud AI.", bundle: .module)
                        : String(localized: "The system on-device model is currently unavailable. Passline has automatically fallen back to local offline parsing.", bundle: .module)
                    return OnDeviceAIStatus(
                        stateKind: .deviceUnsupported,
                        isAvailable: false,
                        supportsMultimodalImages: false,
                        summary: String(localized: "On-Device Model Temporarily Unavailable", bundle: .module),
                        detailGuidance: guidance,
                        technicalReason: "unavailable"
                    )
                }
                #endif
            }
        }
        #endif
        return OnDeviceAIStatus(
            stateKind: .deviceUnsupported,
            isAvailable: false,
            supportsMultimodalImages: false,
            summary: String(localized: "Requires iOS 26 or Later", bundle: .module),
            detailGuidance: String(localized: "Apple FoundationModels requires iOS 26 or later. You can still extract barcodes, .pkpass passes, and OCR text 100% offline.", bundle: .module),
            technicalReason: "OS < 26.0"
        )
    }

    /// Re-checks availability and prewarms the on-device language model session if ready.
    @discardableResult
    public static func prewarmIfAvailable(
        allowCloudAI: Bool = StorefrontCompliance.isCloudBYOKAllowed
    ) -> OnDeviceAIStatus {
        let status = availabilityStatus(allowCloudAI: allowCloudAI)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *), status.isAvailable {
            let session = LanguageModelSession(model: .default)
            session.prewarm()
        }
        #endif
        return status
    }

    public static func parse(bundle: ExtractedInputBundle) async throws -> ParsedVoucherDraft? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, macOS 26.0, *) else { return nil }
        guard case .available = SystemLanguageModel.default.availability else { return nil }

        let instructions = """
        You are Passline, a travel voucher and ticket extraction engine.
        Extract structured fields from the user's travel ticket, onsen reservation, train/bus/flight ticket, museum pass, or hotel confirmation.
        Rules:
        - Keep all dates/times strictly in the printed local wall-clock time on the ticket. Never convert timezones.
        - Output date as YYYY-MM-DD and time as HH:mm (24-hour). Leave nil if not present.
        - Choose category strictly from: ticket, onsen, transport, hotel, dining, other.
        - Choose timeMode strictly from: exact, singleDay, multiDaySpan, flexiblePass.
          * Use multiDaySpan for hotels (check-in date to check-out date) or multi-day consecutive stays.
          * Use exact when a concrete admission/departure time exists.
          * Use singleDay when valid on a specific date without a fixed entry slot.
          * Use flexiblePass when valid anytime or within a broad validity window.
        - Prefer concise Chinese or original proper-noun title (e.g., "岚山温泉 露天风吕" or "Shinkansen Nozomi 24").
        """

        let session = LanguageModelSession(instructions: instructions)
        let clippedText = String(bundle.extractedText.prefix(2600))

        // iOS 27+: Native multimodal image understanding via Attachment(cgImage)
        if #available(iOS 27.0, macOS 27.0, *),
           SystemLanguageModel.default.capabilities.contains(.vision),
           !bundle.aiPreviewJPEGs.isEmpty {
            let cgImages = bundle.aiPreviewJPEGs.prefix(2).compactMap { DocumentExtractor.decodeCGImage(from: $0) }
            if let firstImage = cgImages.first {
                let secondImage = cgImages.count > 1 ? cgImages[1] : nil
                let response = try await session.respond(generating: FMVoucherExtraction.self) {
                    "Extract structured travel voucher details from this document image and optional OCR text."
                    if !clippedText.isEmpty {
                        "OCR / PDF Text:\n\(clippedText)"
                    }
                    Attachment(firstImage).label("voucher-page-1")
                    if let secondImage {
                        Attachment(secondImage).label("voucher-page-2")
                    }
                }
                return response.content.toDraft(bundle: bundle, source: .appleOnDeviceMultimodal)
            }
        }

        // iOS 26 or text-only input: Structured text extraction
        guard !clippedText.isEmpty else { return nil }
        let response = try await session.respond(generating: FMVoucherExtraction.self) {
            "Extract structured travel voucher details from the following ticket/confirmation text:\n\n\(clippedText)"
        }
        return response.content.toDraft(bundle: bundle, source: .appleOnDeviceText)
        #else
        return nil
        #endif
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Structured travel voucher extracted from a ticket, email, PDF, or screenshot.")
struct FMVoucherExtraction {
    @Guide(description: "Concise title of the attraction, onsen, hotel, train route, or restaurant.")
    var title: String

    @Guide(description: "Short secondary info such as party size, ticket tier, room type, or train number.")
    var subtitle: String

    @Guide(description: "Booking platform or issuer such as Klook, JR West, Booking.com, Agoda, or Official.")
    var providerName: String

    @Guide(description: "One of: ticket, onsen, transport, hotel, dining, other.")
    var category: String

    @Guide(description: "One of: exact, singleDay, multiDaySpan, flexiblePass.")
    var timeMode: String

    @Guide(description: "Printed start/check-in local date in YYYY-MM-DD format, or empty string if unknown.")
    var startDate: String

    @Guide(description: "Printed start/check-in local 24h time in HH:mm format, or empty string if unknown.")
    var startTime: String

    @Guide(description: "Printed end/check-out/expiry local date in YYYY-MM-DD format, or empty string if none.")
    var endDate: String

    @Guide(description: "Printed end/arrival/check-out local 24h time in HH:mm format, or empty string if none.")
    var endTime: String

    @Guide(description: "Booking/order/reservation confirmation number, or empty string.")
    var confirmationCode: String

    @Guide(description: "Door PIN, check-in passcode, or redemption code if present, else empty string.")
    var accessPin: String

    @Guide(description: "Seat number, car/coach, gate, or room number if present, else empty string.")
    var seatOrRoomInfo: String

    @Guide(description: "Venue, station, or hotel name.")
    var locationName: String

    @Guide(description: "Full street address suitable for Maps navigation.")
    var address: String

    @Guide(description: "Short practical redemption or check-in note (max 120 chars).")
    var notes: String

    func toDraft(bundle: ExtractedInputBundle, source: ParseEngineSource) -> ParsedVoucherDraft {
        let validStartDate = WallClockDate.parse(startDate)?.isoString
        let validEndDate = WallClockDate.parse(endDate)?.isoString
        let validStartTime = WallClockTime.parse(startTime)?.formatted
        let validEndTime = WallClockTime.parse(endTime)?.formatted

        let parsedCategory = VoucherCategory(rawValue: category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) ?? .other
        var parsedMode = VoucherTimeMode(rawValue: timeMode.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .exact
        if parsedMode == .exact && validStartTime == nil && validStartDate != nil {
            parsedMode = parsedCategory == .hotel ? .multiDaySpan : .singleDay
        }
        if validStartDate == nil && parsedMode != .flexiblePass {
            parsedMode = .flexiblePass
        }

        return ParsedVoucherDraft(
            category: parsedCategory,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? String(localized: "New Travel Voucher", bundle: .module) : title.trimmingCharacters(in: .whitespacesAndNewlines),
            subtitle: subtitle.trimmingCharacters(in: .whitespacesAndNewlines),
            providerName: providerName.trimmingCharacters(in: .whitespacesAndNewlines),
            timeMode: parsedMode,
            startDateString: validStartDate,
            startTimeString: validStartTime,
            endDateString: validEndDate,
            endTimeString: validEndTime,
            confirmationCode: confirmationCode.trimmingCharacters(in: .whitespacesAndNewlines),
            accessPin: accessPin.trimmingCharacters(in: .whitespacesAndNewlines),
            seatOrRoomInfo: seatOrRoomInfo.trimmingCharacters(in: .whitespacesAndNewlines),
            locationName: locationName.trimmingCharacters(in: .whitespacesAndNewlines),
            address: address.trimmingCharacters(in: .whitespacesAndNewlines),
            sourceURL: bundle.sourceURLString,
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines),
            barcodes: bundle.barcodes,
            attachments: bundle.attachments,
            parseSource: source
        )
    }
}
#endif
