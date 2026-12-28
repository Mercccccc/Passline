import Foundation

public enum ParseEngineSource: String, Codable, Sendable {
    case pkpassNative = "pkpassNative"
    case appleOnDeviceMultimodal = "appleOnDeviceMultimodal"
    case appleOnDeviceText = "appleOnDeviceText"
    case cloudOpenAI = "cloudOpenAI"
    case cloudGemini = "cloudGemini"
    case localHeuristic = "localHeuristic"
    case manual = "manual"

    public var displayName: String {
        switch self {
        case .pkpassNative: String(localized: "Apple Wallet Native", bundle: .module)
        case .appleOnDeviceMultimodal: String(localized: "Apple On-Device Multimodal", bundle: .module)
        case .appleOnDeviceText: String(localized: "Apple On-Device Model", bundle: .module)
        case .cloudOpenAI: String(localized: "Cloud AI (OpenAI Compatible)", bundle: .module)
        case .cloudGemini: String(localized: "Cloud AI (Gemini)", bundle: .module)
        case .localHeuristic: String(localized: "Offline Local Extraction", bundle: .module)
        case .manual: String(localized: "Manual Entry", bundle: .module)
        }
    }
}

public struct DraftBarcode: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var label: String
    public var payload: String
    public var symbology: BarcodeSymbology
    public var croppedImageData: Data?

    public init(
        id: UUID = UUID(),
        label: String? = nil,
        payload: String,
        symbology: BarcodeSymbology = .qr,
        croppedImageData: Data? = nil
    ) {
        self.id = id
        self.label = label ?? String(localized: "Primary QR Code", bundle: .module)
        self.payload = payload
        self.symbology = symbology
        self.croppedImageData = croppedImageData
    }
}

public struct DraftAttachment: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var kind: AttachmentKind
    public var originalFilename: String
    public var fileData: Data?
    public var rawText: String

    public init(
        id: UUID = UUID(),
        kind: AttachmentKind,
        originalFilename: String = "",
        fileData: Data? = nil,
        rawText: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.originalFilename = originalFilename
        self.fileData = fileData
        self.rawText = rawText
    }
}

/// Editable draft produced by the 3-tier parsing pipeline before user confirms and saves.
public struct ParsedVoucherDraft: Sendable, Equatable {
    public var category: VoucherCategory
    public var title: String
    public var subtitle: String
    public var providerName: String
    public var timeMode: VoucherTimeMode
    public var startDateString: String?
    public var startTimeString: String?
    public var endDateString: String?
    public var endTimeString: String?
    public var confirmationCode: String
    public var accessPin: String
    public var seatOrRoomInfo: String
    public var locationName: String
    public var address: String
    public var latitude: Double?
    public var longitude: Double?
    public var sourceURL: String
    public var notes: String
    public var barcodes: [DraftBarcode]
    public var attachments: [DraftAttachment]
    public var parseSource: ParseEngineSource
    public var parseWarning: String?

    public init(
        category: VoucherCategory = .ticket,
        title: String = "",
        subtitle: String = "",
        providerName: String = "",
        timeMode: VoucherTimeMode = .exact,
        startDateString: String? = nil,
        startTimeString: String? = nil,
        endDateString: String? = nil,
        endTimeString: String? = nil,
        confirmationCode: String = "",
        accessPin: String = "",
        seatOrRoomInfo: String = "",
        locationName: String = "",
        address: String = "",
        latitude: Double? = nil,
        longitude: Double? = nil,
        sourceURL: String = "",
        notes: String = "",
        barcodes: [DraftBarcode] = [],
        attachments: [DraftAttachment] = [],
        parseSource: ParseEngineSource = .manual,
        parseWarning: String? = nil
    ) {
        self.category = category
        self.title = title
        self.subtitle = subtitle
        self.providerName = providerName
        self.timeMode = timeMode
        self.startDateString = startDateString
        self.startTimeString = startTimeString
        self.endDateString = endDateString
        self.endTimeString = endTimeString
        self.confirmationCode = confirmationCode
        self.accessPin = accessPin
        self.seatOrRoomInfo = seatOrRoomInfo
        self.locationName = locationName
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.sourceURL = sourceURL
        self.notes = notes
        self.barcodes = barcodes
        self.attachments = attachments
        self.parseSource = parseSource
        self.parseWarning = parseWarning
    }
}

/// Pure offline deterministic heuristic parser (Layer 1 fallback when AI is unavailable/disabled).
public enum LocalHeuristicParser {
    public static func parse(bundle: ExtractedInputBundle) -> ParsedVoucherDraft {
        if let pk = bundle.pkpassParsed {
            return ParsedVoucherDraft(
                category: pk.category,
                title: pk.title,
                subtitle: pk.subtitle,
                providerName: pk.providerName,
                timeMode: pk.timeMode,
                startDateString: pk.startDateString,
                startTimeString: pk.startTimeString,
                endDateString: pk.endDateString,
                confirmationCode: pk.confirmationCode,
                seatOrRoomInfo: pk.seatOrRoomInfo,
                locationName: pk.locationName,
                address: pk.address,
                latitude: pk.latitude,
                longitude: pk.longitude,
                sourceURL: bundle.sourceURLString,
                notes: pk.notes,
                barcodes: bundle.barcodes,
                attachments: bundle.attachments,
                parseSource: .pkpassNative
            )
        }

        let text = bundle.extractedText
        let lower = text.lowercased()

        // 1. Category guess
        let category: VoucherCategory
        if containsAny(lower, ["hotel", "check-in", "check in", "check-out", "ryokan", "airbnb", "booking.com", "agoda", "酒店", "入住", "退房", "民宿", "旅館"]) {
            category = .hotel
        } else if containsAny(lower, ["onsen", "spa", "bath", "温泉", "溫泉", "風呂", "汤泉", "体验", "按摩"]) {
            category = .onsen
        } else if containsAny(lower, ["shinkansen", "jr ", "train", "rail", "express", "flight", "boarding", "bus", "ferry", "新干线", "新幹線", "车票", "車票", "航班", "登机", "列车"]) {
            category = .transport
        } else if containsAny(lower, ["restaurant", "dining", "table", "omakase", "dinner", "lunch", "餐厅", "餐饮", "预约用餐", "予約席"]) {
            category = .dining
        } else if containsAny(lower, ["ticket", "museum", "park", "tower", "admission", "entry", "pass", "门票", "門票", "入场", "入場", "景点", "展望台"]) {
            category = .ticket
        } else {
            category = .other
        }

        // 2. Dates & times via regex + NSDataDetector
        let extractedDates = extractDates(from: text)
        let extractedTimes = extractTimes(from: text)

        let startDate = extractedDates.first
        let endDate = extractedDates.count >= 2 && extractedDates.last != startDate ? extractedDates.last : nil
        let startTime = extractedTimes.first
        let endTime = extractedTimes.count >= 2 && extractedTimes[1] != startTime ? extractedTimes[1] : nil

        let timeMode: VoucherTimeMode
        if category == .hotel && startDate != nil {
            timeMode = .multiDaySpan
        } else if startDate != nil && startTime != nil {
            timeMode = .exact
        } else if startDate != nil {
            timeMode = .singleDay
        } else {
            timeMode = .flexiblePass
        }

        // 3. Confirmation code & PIN (stay on same line and require at least one digit to avoid matching prose words)
        let confirmation = extractCode(from: text, patterns: [
            #"(?i)(?:confirmation|booking|reservation|order|reference|voucher|pnr|予約番号|確認番号|订单号|确认号|预约号)(?:[ \t]*(?:no\.?|number|code|id|#))?[ \t:#：-]+(?=[A-Z0-9-]*\d)([A-Z0-9-]{4,20})\b"#
        ]) ?? ""

        let pin = extractCode(from: text, patterns: [
            #"(?i)(?:door[ \t]+pin|door[ \t]+code|check-in[ \t]+code|passcode|pin|门禁|密码|暗証番号)[ \t:#：-]+([A-Z0-9#*]{4,12})"#
        ]) ?? ""

        // 4. Title from first meaningful non-empty line or filename
        let lines = text
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 3 && !$0.hasPrefix("--- Page") }

        let filenameBase = (bundle.originalFilename as NSString).deletingPathExtension
        let title = lines.first(where: { $0.count <= 48 }) ?? (filenameBase.isEmpty ? String(localized: "New Travel Voucher", bundle: .module) : filenameBase)

        return ParsedVoucherDraft(
            category: category,
            title: String(title.prefix(60)),
            subtitle: "",
            providerName: "",
            timeMode: timeMode,
            startDateString: startDate,
            startTimeString: startTime,
            endDateString: endDate,
            endTimeString: endTime,
            confirmationCode: confirmation,
            accessPin: pin,
            sourceURL: bundle.sourceURLString,
            notes: lines.dropFirst().prefix(4).joined(separator: "\n"),
            barcodes: bundle.barcodes,
            attachments: bundle.attachments,
            parseSource: .localHeuristic
        )
    }

    private static func containsAny(_ text: String, _ keywords: [String]) -> Bool {
        keywords.contains { text.contains($0) }
    }

    private static func extractDates(from text: String) -> [String] {
        var found: [String] = []
        // Match YYYY-MM-DD, YYYY/MM/DD, YYYY年M月D日
        let patterns = [
            #"(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})"#,
            #"(20\d{2})\s*年\s*(\d{1,2})\s*月\s*(\d{1,2})\s*日?"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                guard match.numberOfRanges >= 4,
                      let y = Int(ns.substring(with: match.range(at: 1))),
                      let m = Int(ns.substring(with: match.range(at: 2))),
                      let d = Int(ns.substring(with: match.range(at: 3))) else { continue }
                let iso = String(format: "%04d-%02d-%02d", y, m, d)
                if WallClockDate.parse(iso) != nil && !found.contains(iso) {
                    found.append(iso)
                }
            }
        }
        return found.sorted()
    }

    private static func extractTimes(from text: String) -> [String] {
        var found: [String] = []
        guard let regex = try? NSRegularExpression(pattern: #"\b([01]?\d|2[0-3]):([0-5]\d)\b"#) else {
            return []
        }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard match.numberOfRanges >= 3,
                  let h = Int(ns.substring(with: match.range(at: 1))),
                  let m = Int(ns.substring(with: match.range(at: 2))) else { continue }
            let formatted = String(format: "%02d:%02d", h, m)
            if !found.contains(formatted) {
                found.append(formatted)
            }
        }
        return found
    }

    private static func extractCode(from text: String, patterns: [String]) -> String? {
        let ns = text as NSString
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            if let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                let candidate = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.count >= 4 {
                    return candidate
                }
            }
        }
        return nil
    }
}
