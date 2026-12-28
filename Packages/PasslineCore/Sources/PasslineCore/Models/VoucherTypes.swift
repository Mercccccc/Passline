import Foundation

public enum PasslineConstants {
    public static let appGroupID = "group.cn.mercwhl.Passline"
    public static let iCloudContainerID = "iCloud.cn.mercwhl.Passline"
    public static let urlScheme = "passline"
    public static let travelPackExtension = "travelpack"
    public static let travelPackUTType = "cn.mercwhl.passline.travelpack"
    public static let widgetSnapshotFileName = "widget_snapshot.json"
    public static let pendingShareQueueDirName = "PendingShares"
    public static let privacyPolicyURL = URL(string: "https://mercccccc.github.io/Passline/privacy.html")!
    public static let supportURL = URL(string: "https://mercccccc.github.io/Passline/support.html")!
    public static var resourceBundle: Bundle { .module }
}

public enum VoucherCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case ticket
    case onsen
    case transport
    case hotel
    case dining
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ticket: String(localized: "Attraction Ticket", bundle: .module)
        case .onsen: String(localized: "Onsen & Experience", bundle: .module)
        case .transport: String(localized: "Transit & Rail", bundle: .module)
        case .hotel: String(localized: "Hotel Stay", bundle: .module)
        case .dining: String(localized: "Dining Reservation", bundle: .module)
        case .other: String(localized: "Other Voucher", bundle: .module)
        }
    }

    public var shortName: String {
        switch self {
        case .ticket: String(localized: "Ticket", bundle: .module)
        case .onsen: String(localized: "Onsen", bundle: .module)
        case .transport: String(localized: "Transit", bundle: .module)
        case .hotel: String(localized: "Hotel", bundle: .module)
        case .dining: String(localized: "Dining", bundle: .module)
        case .other: String(localized: "Other", bundle: .module)
        }
    }

    public var symbolName: String {
        switch self {
        case .ticket: "ticket.fill"
        case .onsen: "sparkles"
        case .transport: "tram.fill"
        case .hotel: "bed.double.fill"
        case .dining: "fork.knife"
        case .other: "doc.text.fill"
        }
    }

    /// Semantic hex color aligned with Flighty / Apple Wallet muted palette
    public var accentHex: String {
        switch self {
        case .ticket: "#10B981"    // Emerald green
        case .onsen: "#F59E0B"     // Warm amber
        case .transport: "#0EA5E9" // Sky blue
        case .hotel: "#6366F1"     // Indigo
        case .dining: "#F43F5E"    // Coral rose
        case .other: "#64748B"     // Slate
        }
    }
}

public enum VoucherTimeMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case exact
    case singleDay
    case multiDaySpan
    case flexiblePass

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .exact: String(localized: "Exact Time", bundle: .module)
        case .singleDay: String(localized: "Single Day", bundle: .module)
        case .multiDaySpan: String(localized: "Multi-Day Stay (e.g. Hotel)", bundle: .module)
        case .flexiblePass: String(localized: "Flexible / Pass", bundle: .module)
        }
    }

    public var shortLabel: String {
        switch self {
        case .exact: String(localized: "Timed", bundle: .module)
        case .singleDay: String(localized: "All Day", bundle: .module)
        case .multiDaySpan: String(localized: "Multi-Day", bundle: .module)
        case .flexiblePass: String(localized: "Pass", bundle: .module)
        }
    }
}

public enum BarcodeSymbology: String, CaseIterable, Codable, Sendable, Identifiable {
    case qr
    case aztec
    case pdf417
    case code128
    case ean13
    case dataMatrix
    case imageCrop

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .qr: String(localized: "QR Code", bundle: .module)
        case .aztec: String(localized: "Aztec Code", bundle: .module)
        case .pdf417: String(localized: "PDF417 Barcode", bundle: .module)
        case .code128: String(localized: "Code 128 Barcode", bundle: .module)
        case .ean13: String(localized: "EAN-13 Barcode", bundle: .module)
        case .dataMatrix: String(localized: "DataMatrix Code", bundle: .module)
        case .imageCrop: String(localized: "Cropped Image Code", bundle: .module)
        }
    }

    public var isRectangular: Bool {
        switch self {
        case .pdf417, .code128, .ean13: true
        case .qr, .aztec, .dataMatrix, .imageCrop: false
        }
    }
}

public enum AttachmentKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case pdf
    case image
    case pkpass
    case rawText

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pdf: String(localized: "Original PDF", bundle: .module)
        case .image: String(localized: "Screenshot / Image", bundle: .module)
        case .pkpass: String(localized: "Apple Wallet (.pkpass)", bundle: .module)
        case .rawText: String(localized: "Plain Text Voucher", bundle: .module)
        }
    }

    public var symbolName: String {
        switch self {
        case .pdf: "doc.richtext.fill"
        case .image: "photo.fill"
        case .pkpass: "wallet.pass.fill"
        case .rawText: "text.alignleft"
        }
    }
}

public enum TripAccent: String, CaseIterable, Codable, Sendable, Identifiable {
    case ocean = "#0EA5E9"
    case emerald = "#10B981"
    case indigo = "#6366F1"
    case amber = "#F59E0B"
    case rose = "#F43F5E"
    case slate = "#475569"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .ocean: String(localized: "Ocean Blue", bundle: .module)
        case .emerald: String(localized: "Forest Green", bundle: .module)
        case .indigo: String(localized: "Night Indigo", bundle: .module)
        case .amber: String(localized: "Onsen Amber", bundle: .module)
        case .rose: String(localized: "Sakura Rose", bundle: .module)
        case .slate: String(localized: "Slate Gray", bundle: .module)
        }
    }
}

public struct PopularTimeZone: Identifiable, Sendable, Hashable {
    public let id: String
    public let label: String
    public let regionHint: String

    public init(id: String, label: String, regionHint: String) {
        self.id = id
        self.label = label
        self.regionHint = regionHint
    }

    public static var presets: [PopularTimeZone] {
        [
            .init(id: "Asia/Tokyo", label: String(localized: "Tokyo / Osaka (UTC+9)", bundle: .module), regionHint: String(localized: "Japan", bundle: .module)),
            .init(id: "Asia/Seoul", label: String(localized: "Seoul (UTC+9)", bundle: .module), regionHint: String(localized: "South Korea", bundle: .module)),
            .init(id: "Asia/Bangkok", label: String(localized: "Bangkok (UTC+7)", bundle: .module), regionHint: String(localized: "Thailand", bundle: .module)),
            .init(id: "Asia/Singapore", label: String(localized: "Singapore / Kuala Lumpur (UTC+8)", bundle: .module), regionHint: String(localized: "SG / MY", bundle: .module)),
            .init(id: "Asia/Shanghai", label: String(localized: "Beijing / Shanghai / Hong Kong (UTC+8)", bundle: .module), regionHint: String(localized: "China", bundle: .module)),
            .init(id: "Europe/Paris", label: String(localized: "Paris / Rome / Berlin / Zurich (CET)", bundle: .module), regionHint: String(localized: "Europe", bundle: .module)),
            .init(id: "Europe/London", label: String(localized: "London (GMT/BST)", bundle: .module), regionHint: String(localized: "UK", bundle: .module)),
            .init(id: "Europe/Istanbul", label: String(localized: "Istanbul (UTC+3)", bundle: .module), regionHint: String(localized: "Türkiye", bundle: .module)),
            .init(id: "Australia/Sydney", label: String(localized: "Sydney / Melbourne (AEST)", bundle: .module), regionHint: String(localized: "Australia", bundle: .module)),
            .init(id: "Pacific/Auckland", label: String(localized: "Auckland (NZST)", bundle: .module), regionHint: String(localized: "New Zealand", bundle: .module)),
            .init(id: "America/Los_Angeles", label: String(localized: "Los Angeles / San Francisco (PT)", bundle: .module), regionHint: String(localized: "US West", bundle: .module)),
            .init(id: "America/New_York", label: String(localized: "New York / Toronto (ET)", bundle: .module), regionHint: String(localized: "US East", bundle: .module)),
            .init(id: "Atlantic/Reykjavik", label: String(localized: "Reykjavik (UTC+0)", bundle: .module), regionHint: String(localized: "Iceland", bundle: .module))
        ]
    }
}
