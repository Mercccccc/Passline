import Foundation
import SwiftData

@Model
public final class Trip {
    public var id: UUID = UUID()
    public var name: String = ""
    public var destinationName: String = ""
    public var timeZoneIdentifier: String = "Asia/Tokyo"
    public var startDateString: String?
    public var endDateString: String?
    public var accentHex: String = TripAccent.ocean.rawValue
    public var isArchived: Bool = false
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    @Relationship(deleteRule: .nullify, inverse: \Voucher.trip)
    public var vouchers: [Voucher]? = []

    public init(
        id: UUID = UUID(),
        name: String,
        destinationName: String = "",
        timeZoneIdentifier: String = "Asia/Tokyo",
        startDateString: String? = nil,
        endDateString: String? = nil,
        accentHex: String = TripAccent.ocean.rawValue,
        isArchived: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.destinationName = destinationName
        self.timeZoneIdentifier = timeZoneIdentifier
        self.startDateString = startDateString
        self.endDateString = endDateString
        self.accentHex = accentHex
        self.isArchived = isArchived
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var safeVouchers: [Voucher] {
        vouchers ?? []
    }

    public var effectiveTimeZone: TimeZone {
        TimeZone(identifier: timeZoneIdentifier) ?? .current
    }

    /// Computes date span from explicit bounds or contained vouchers.
    public var inferredDateBounds: (start: String?, end: String?) {
        let dates = safeVouchers.flatMap { v in
            [v.startDateString, v.endDateString].compactMap { $0 }.filter { WallClockDate.parse($0) != nil }
        }.sorted()
        let start = startDateString ?? dates.first
        let end = endDateString ?? dates.last
        return (start, end)
    }
}

@Model
public final class Voucher {
    public var id: UUID = UUID()
    public var trip: Trip?
    public var categoryRaw: String = VoucherCategory.ticket.rawValue
    public var title: String = ""
    public var subtitle: String = ""
    public var providerName: String = ""

    public var timeModeRaw: String = VoucherTimeMode.exact.rawValue
    public var startDateString: String?
    public var startTimeString: String?
    public var endDateString: String?
    public var endTimeString: String?
    public var timeZoneOverrideIdentifier: String?

    public var confirmationCode: String = ""
    public var accessPin: String = ""
    public var seatOrRoomInfo: String = ""
    public var locationName: String = ""
    public var address: String = ""
    public var latitude: Double?
    public var longitude: Double?
    public var sourceURL: String = ""
    public var notes: String = ""

    public var isUsed: Bool = false
    public var usedAt: Date?
    public var createdAt: Date = Date()
    public var updatedAt: Date = Date()

    @Relationship(deleteRule: .cascade, inverse: \VoucherBarcode.voucher)
    public var barcodes: [VoucherBarcode]? = []

    @Relationship(deleteRule: .cascade, inverse: \VoucherAttachment.voucher)
    public var attachments: [VoucherAttachment]? = []

    public init(
        id: UUID = UUID(),
        trip: Trip? = nil,
        category: VoucherCategory = .ticket,
        title: String,
        subtitle: String = "",
        providerName: String = "",
        timeMode: VoucherTimeMode = .exact,
        startDateString: String? = nil,
        startTimeString: String? = nil,
        endDateString: String? = nil,
        endTimeString: String? = nil,
        timeZoneOverrideIdentifier: String? = nil,
        confirmationCode: String = "",
        accessPin: String = "",
        seatOrRoomInfo: String = "",
        locationName: String = "",
        address: String = "",
        latitude: Double? = nil,
        longitude: Double? = nil,
        sourceURL: String = "",
        notes: String = "",
        isUsed: Bool = false,
        usedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.trip = trip
        self.categoryRaw = category.rawValue
        self.title = title
        self.subtitle = subtitle
        self.providerName = providerName
        self.timeModeRaw = timeMode.rawValue
        self.startDateString = startDateString
        self.startTimeString = startTimeString
        self.endDateString = endDateString
        self.endTimeString = endTimeString
        self.timeZoneOverrideIdentifier = timeZoneOverrideIdentifier
        self.confirmationCode = confirmationCode
        self.accessPin = accessPin
        self.seatOrRoomInfo = seatOrRoomInfo
        self.locationName = locationName
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.sourceURL = sourceURL
        self.notes = notes
        self.isUsed = isUsed
        self.usedAt = usedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public var category: VoucherCategory {
        get { VoucherCategory(rawValue: categoryRaw) ?? .other }
        set { categoryRaw = newValue.rawValue }
    }

    public var timeMode: VoucherTimeMode {
        get { VoucherTimeMode(rawValue: timeModeRaw) ?? .exact }
        set { timeModeRaw = newValue.rawValue }
    }

    public var sortedBarcodes: [VoucherBarcode] {
        (barcodes ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    public var sortedAttachments: [VoucherAttachment] {
        (attachments ?? []).sorted { $0.sortOrder < $1.sortOrder }
    }

    public var effectiveTimeZoneIdentifier: String {
        timeZoneOverrideIdentifier ?? trip?.timeZoneIdentifier ?? TimeZone.current.identifier
    }

    public var effectiveTimeZone: TimeZone {
        TimeZone(identifier: effectiveTimeZoneIdentifier) ?? .current
    }

    public var pkpassAttachment: VoucherAttachment? {
        sortedAttachments.first { $0.kind == .pkpass && $0.fileData != nil }
    }

    public var primaryDisplayCodeText: String? {
        if !confirmationCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return confirmationCode.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if !accessPin.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return accessPin.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return nil
    }

    public var deepLinkURL: URL {
        URL(string: "\(PasslineConstants.urlScheme)://voucher/\(id.uuidString)?present=code")!
    }
}

@Model
public final class VoucherBarcode {
    public var id: UUID = UUID()
    public var voucher: Voucher?
    public var sortOrder: Int = 0
    public var label: String = ""
    public var payload: String = ""
    public var symbologyRaw: String = BarcodeSymbology.qr.rawValue
    @Attribute(.externalStorage)
    public var croppedImageData: Data?
    public var isUsed: Bool = false

    public init(
        id: UUID = UUID(),
        voucher: Voucher? = nil,
        sortOrder: Int = 0,
        label: String = "",
        payload: String,
        symbology: BarcodeSymbology = .qr,
        croppedImageData: Data? = nil,
        isUsed: Bool = false
    ) {
        self.id = id
        self.voucher = voucher
        self.sortOrder = sortOrder
        self.label = label
        self.payload = payload
        self.symbologyRaw = symbology.rawValue
        self.croppedImageData = croppedImageData
        self.isUsed = isUsed
    }

    public var symbology: BarcodeSymbology {
        get { BarcodeSymbology(rawValue: symbologyRaw) ?? .qr }
        set { symbologyRaw = newValue.rawValue }
    }
}

@Model
public final class VoucherAttachment {
    public var id: UUID = UUID()
    public var voucher: Voucher?
    public var sortOrder: Int = 0
    public var kindRaw: String = AttachmentKind.image.rawValue
    public var originalFilename: String = ""
    @Attribute(.externalStorage)
    public var fileData: Data?
    public var rawText: String = ""
    public var createdAt: Date = Date()

    public init(
        id: UUID = UUID(),
        voucher: Voucher? = nil,
        sortOrder: Int = 0,
        kind: AttachmentKind,
        originalFilename: String = "",
        fileData: Data? = nil,
        rawText: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.voucher = voucher
        self.sortOrder = sortOrder
        self.kindRaw = kind.rawValue
        self.originalFilename = originalFilename
        self.fileData = fileData
        self.rawText = rawText
        self.createdAt = createdAt
    }

    public var kind: AttachmentKind {
        get { AttachmentKind(rawValue: kindRaw) ?? .image }
        set { kindRaw = newValue.rawValue }
    }
}

// MARK: - Lightweight Sendable Snapshot for Widgets & Live Activities

public struct VoucherSnapshot: Codable, Sendable, Identifiable, Hashable {
    public let id: UUID
    public let tripName: String
    public let title: String
    public let subtitle: String
    public let category: VoucherCategory
    public let timeMode: VoucherTimeMode
    public let startDateString: String?
    public let startTimeString: String?
    public let endDateString: String?
    public let endTimeString: String?
    public let timeZoneIdentifier: String
    public let confirmationCode: String
    public let accessPin: String
    public let seatOrRoomInfo: String
    public let locationName: String
    public let barcodeCount: Int
    public let isUsed: Bool

    public init(voucher: Voucher) {
        self.id = voucher.id
        self.tripName = voucher.trip?.name ?? String(localized: "Unfiled", bundle: .module)
        self.title = voucher.title
        self.subtitle = voucher.subtitle
        self.category = voucher.category
        self.timeMode = voucher.timeMode
        self.startDateString = voucher.startDateString
        self.startTimeString = voucher.startTimeString
        self.endDateString = voucher.endDateString
        self.endTimeString = voucher.endTimeString
        self.timeZoneIdentifier = voucher.effectiveTimeZoneIdentifier
        self.confirmationCode = voucher.confirmationCode
        self.accessPin = voucher.accessPin
        self.seatOrRoomInfo = voucher.seatOrRoomInfo
        self.locationName = voucher.locationName
        self.barcodeCount = voucher.sortedBarcodes.count
        self.isUsed = voucher.isUsed
    }

    public init(
        id: UUID,
        tripName: String,
        title: String,
        subtitle: String,
        category: VoucherCategory,
        timeMode: VoucherTimeMode,
        startDateString: String?,
        startTimeString: String?,
        endDateString: String?,
        endTimeString: String?,
        timeZoneIdentifier: String,
        confirmationCode: String,
        accessPin: String,
        seatOrRoomInfo: String,
        locationName: String,
        barcodeCount: Int,
        isUsed: Bool
    ) {
        self.id = id
        self.tripName = tripName
        self.title = title
        self.subtitle = subtitle
        self.category = category
        self.timeMode = timeMode
        self.startDateString = startDateString
        self.startTimeString = startTimeString
        self.endDateString = endDateString
        self.endTimeString = endTimeString
        self.timeZoneIdentifier = timeZoneIdentifier
        self.confirmationCode = confirmationCode
        self.accessPin = accessPin
        self.seatOrRoomInfo = seatOrRoomInfo
        self.locationName = locationName
        self.barcodeCount = barcodeCount
        self.isUsed = isUsed
    }

    public var deepLinkURL: URL {
        URL(string: "\(PasslineConstants.urlScheme)://voucher/\(id.uuidString)?present=code")!
    }

    public var formattedWallClockBadge: String {
        switch timeMode {
        case .exact:
            if let d = startDateString, let t = startTimeString {
                return "\(WallClockDate.shortMonthDay(d)) \(t)"
            }
            return startTimeString ?? startDateString ?? String(localized: "Timed", bundle: .module)
        case .singleDay:
            if let d = startDateString {
                let shortDate = WallClockDate.shortMonthDay(d)
                return String(localized: "\(shortDate) All Day", bundle: .module)
            }
            return String(localized: "All Day", bundle: .module)
        case .multiDaySpan:
            if let s = startDateString, let e = endDateString {
                return "\(WallClockDate.shortMonthDay(s)) – \(WallClockDate.shortMonthDay(e))"
            }
            return startDateString.map { WallClockDate.shortMonthDay($0) } ?? String(localized: "Multi-Day", bundle: .module)
        case .flexiblePass:
            if let e = endDateString {
                let shortDate = WallClockDate.shortMonthDay(e)
                return String(localized: "Valid until \(shortDate)", bundle: .module)
            }
            return String(localized: "Anytime", bundle: .module)
        }
    }
}

public struct WidgetTimelinePayload: Codable, Sendable {
    public let updatedAt: Date
    public let activeTripName: String?
    public let upcoming: [VoucherSnapshot]

    public init(updatedAt: Date = Date(), activeTripName: String?, upcoming: [VoucherSnapshot]) {
        self.updatedAt = updatedAt
        self.activeTripName = activeTripName
        self.upcoming = upcoming
    }
}

// MARK: - Container Factory

public enum PasslineModelContainerFactory {
    public static let schema = Schema([
        Trip.self,
        Voucher.self,
        VoucherBarcode.self,
        VoucherAttachment.self
    ])

    /// Creates the shared SwiftData container using App Group + optional CloudKit private database.
    /// Automatically falls back to local App Group or default sandbox store if CloudKit is not entitled (e.g. Simulator).
    public static func makeContainer(enableCloudKit: Bool = true, inMemory: Bool = false) throws -> ModelContainer {
        if inMemory {
            let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            return try ModelContainer(for: schema, configurations: [config])
        }

        let storeURL = appGroupStoreURL()

        // Only attach CloudKit when the binary actually carries App Group / iCloud entitlements and iCloud is signed in;
        // otherwise CKContainer throws an uncatchable NSException on unsigned simulator builds.
        let canUseCloudKit = enableCloudKit
            && storeURL != nil
            && FileManager.default.ubiquityIdentityToken != nil

        if canUseCloudKit {
            do {
                let cloudConfig: ModelConfiguration
                if let storeURL {
                    cloudConfig = ModelConfiguration(
                        "PasslineStore",
                        schema: schema,
                        url: storeURL,
                        cloudKitDatabase: .private(PasslineConstants.iCloudContainerID)
                    )
                } else {
                    cloudConfig = ModelConfiguration(
                        "PasslineStore",
                        schema: schema,
                        cloudKitDatabase: .private(PasslineConstants.iCloudContainerID)
                    )
                }
                return try ModelContainer(for: schema, configurations: [cloudConfig])
            } catch {
                // Gracefully degrade to local-only when CloudKit cannot initialize.
            }
        }

        if let storeURL {
            let groupConfig = ModelConfiguration(
                "PasslineStore",
                schema: schema,
                url: storeURL,
                cloudKitDatabase: .none
            )
            return try ModelContainer(for: schema, configurations: [groupConfig])
        }

        let fallbackConfig = ModelConfiguration(
            "PasslineStore",
            schema: schema,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [fallbackConfig])
    }

    public static func appGroupDirectoryURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PasslineConstants.appGroupID)
    }

    public static func appGroupStoreURL() -> URL? {
        guard let dir = appGroupDirectoryURL() else { return nil }
        let dbDir = dir.appendingPathComponent("Database", isDirectory: true)
        try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        return dbDir.appendingPathComponent("Passline.store")
    }

    public static func saveWidgetPayload(_ payload: WidgetTimelinePayload) {
        let baseDir = appGroupDirectoryURL() ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let baseDir else { return }
        let url = baseDir.appendingPathComponent(PasslineConstants.widgetSnapshotFileName)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    public static func loadWidgetPayload() -> WidgetTimelinePayload? {
        let baseDir = appGroupDirectoryURL() ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        guard let baseDir else { return nil }
        let url = baseDir.appendingPathComponent(PasslineConstants.widgetSnapshotFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetTimelinePayload.self, from: data)
    }
}
