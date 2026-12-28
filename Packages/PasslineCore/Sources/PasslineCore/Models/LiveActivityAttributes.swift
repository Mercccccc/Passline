#if canImport(ActivityKit) && os(iOS)
import ActivityKit
import Foundation

public struct PasslineVoucherActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var statusText: String
        public var isUsed: Bool
        public var targetDate: Date?

        public init(statusText: String, isUsed: Bool = false, targetDate: Date? = nil) {
            self.statusText = statusText
            self.isUsed = isUsed
            self.targetDate = targetDate
        }
    }

    public var voucherID: String
    public var title: String
    public var categoryRaw: String
    public var wallClockTimeText: String
    public var locationName: String
    public var confirmationCode: String
    public var seatOrRoomInfo: String
    public var barcodeCount: Int

    public init(
        voucherID: String,
        title: String,
        categoryRaw: String,
        wallClockTimeText: String,
        locationName: String,
        confirmationCode: String,
        seatOrRoomInfo: String,
        barcodeCount: Int
    ) {
        self.voucherID = voucherID
        self.title = title
        self.categoryRaw = categoryRaw
        self.wallClockTimeText = wallClockTimeText
        self.locationName = locationName
        self.confirmationCode = confirmationCode
        self.seatOrRoomInfo = seatOrRoomInfo
        self.barcodeCount = barcodeCount
    }

    public var category: VoucherCategory {
        VoucherCategory(rawValue: categoryRaw) ?? .ticket
    }

    public var deepLinkURL: URL {
        URL(string: "\(PasslineConstants.urlScheme)://voucher/\(voucherID)?present=code")!
    }
}
#endif
