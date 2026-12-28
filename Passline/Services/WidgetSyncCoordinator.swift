import ActivityKit
import Foundation
import PasslineCore
import SwiftData
import WidgetKit

@MainActor
enum WidgetSyncCoordinator {
    /// Writes upcoming voucher snapshots to App Group storage and refreshes Home/Lock Screen Widgets.
    static func syncWidgets(trips: [Trip], allVouchers: [Voucher]) {
        let primaryTrip = TimelineEngine.primaryTrip(from: trips)
        let scopeVouchers = primaryTrip?.safeVouchers ?? allVouchers
        let candidates = scopeVouchers
            .filter { !$0.isUsed && !DestinationClock.isExpired($0) }
            .sorted { lhs, rhs in
                let lDate = DestinationClock.startInstant(for: lhs) ?? .distantFuture
                let rDate = DestinationClock.startInstant(for: rhs) ?? .distantFuture
                return lDate < rDate
            }

        let snapshots = candidates.prefix(5).map { VoucherSnapshot(voucher: $0) }
        let payload = WidgetTimelinePayload(
            updatedAt: Date(),
            activeTripName: primaryTrip?.name,
            upcoming: snapshots
        )
        PasslineModelContainerFactory.saveWidgetPayload(payload)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Live Activities (Dynamic Island & Lock Screen)

    enum LiveActivityStartResult: Equatable {
        case started
        case disabledInSettings
        case failed(String)

        var isStarted: Bool {
            if case .started = self { return true }
            return false
        }
    }

    static func isPinnedToLiveActivity(voucherID: UUID) -> Bool {
        Activity<PasslineVoucherActivityAttributes>.activities.contains {
            $0.attributes.voucherID == voucherID.uuidString
        }
    }

    @discardableResult
    static func startLiveActivity(for voucher: Voucher) -> Bool {
        requestLiveActivity(for: voucher).isStarted
    }

    static func requestLiveActivity(for voucher: Voucher) -> LiveActivityStartResult {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            return .disabledInSettings
        }

        // End any previous activity for this same voucher
        let targetID = voucher.id.uuidString
        let existing = Activity<PasslineVoucherActivityAttributes>.activities.filter {
            $0.attributes.voucherID == targetID
        }

        let snapshot = VoucherSnapshot(voucher: voucher)
        let targetDate = DestinationClock.startInstant(for: voucher)
        let statusText = DestinationClock.relativeCountdownText(for: voucher)
        let state = PasslineVoucherActivityAttributes.ContentState(
            statusText: statusText,
            isUsed: voucher.isUsed,
            targetDate: targetDate
        )

        if !existing.isEmpty {
            let stale = targetDate?.addingTimeInterval(3600)
            Task {
                await Self.updateActivityOffMain(voucherID: targetID, state: state, staleDate: stale)
            }
            return .started
        }

        let attributes = PasslineVoucherActivityAttributes(
            voucherID: targetID,
            title: voucher.title,
            categoryRaw: voucher.categoryRaw,
            wallClockTimeText: snapshot.formattedWallClockBadge,
            locationName: voucher.locationName.isEmpty ? voucher.trip?.destinationName ?? "" : voucher.locationName,
            confirmationCode: voucher.confirmationCode,
            seatOrRoomInfo: voucher.seatOrRoomInfo,
            barcodeCount: voucher.sortedBarcodes.count
        )

        do {
            _ = try Activity.request(
                attributes: attributes,
                content: ActivityContent(state: state, staleDate: targetDate?.addingTimeInterval(3 * 3600)),
                pushType: nil
            )
            return .started
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func endLiveActivity(for voucherID: UUID) {
        let targetID = voucherID.uuidString
        Task {
            await Self.endActivitiesOffMain(voucherID: targetID)
        }
    }

    private nonisolated static func updateActivityOffMain(
        voucherID: String,
        state: PasslineVoucherActivityAttributes.ContentState,
        staleDate: Date?
    ) async {
        for activity in Activity<PasslineVoucherActivityAttributes>.activities where activity.attributes.voucherID == voucherID {
            await activity.update(ActivityContent(state: state, staleDate: staleDate))
        }
    }

    private nonisolated static func endActivitiesOffMain(voucherID: String) async {
        let finalState = PasslineVoucherActivityAttributes.ContentState(
            statusText: String(localized: "Ended"),
            isUsed: true,
            targetDate: nil
        )
        for activity in Activity<PasslineVoucherActivityAttributes>.activities where activity.attributes.voucherID == voucherID {
            await activity.end(ActivityContent(state: finalState, staleDate: nil), dismissalPolicy: .immediate)
        }
    }

    /// Auto-refreshes or starts Live Activity if an exact-time voucher is starting within the next 2 hours.
    static func autoPinImminentVoucherIfNeeded(from vouchers: [Voucher]) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let now = Date()
        let twoHoursLater = now.addingTimeInterval(2 * 3600)

        for voucher in vouchers where !voucher.isUsed && voucher.timeMode == .exact {
            guard let start = DestinationClock.startInstant(for: voucher),
                  start >= now.addingTimeInterval(-1800) && start <= twoHoursLater else {
                continue
            }
            if !isPinnedToLiveActivity(voucherID: voucher.id) {
                _ = startLiveActivity(for: voucher)
            }
            break
        }
    }
}
