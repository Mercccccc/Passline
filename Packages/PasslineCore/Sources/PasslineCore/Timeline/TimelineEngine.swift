import Foundation

public struct TimelineDaySection: Identifiable {
    public let id: String
    public let date: WallClockDate
    public let dayNumber: Int
    public let isToday: Bool
    public let isPast: Bool
    /// Hotels / multi-day stays active on this day (pinned as slim quick-access banner)
    public let pinnedStays: [Voucher]
    /// Vouchers valid all day on this specific date
    public let allDayVouchers: [Voucher]
    /// Exact-time vouchers sorted chronologically by wall-clock start time (plus hotel check-in cards on their check-in day)
    public let timedVouchers: [Voucher]

    public var isEmpty: Bool {
        pinnedStays.isEmpty && allDayVouchers.isEmpty && timedVouchers.isEmpty
    }
}

public struct TripTimelineLayout {
    public let flexiblePasses: [Voucher]
    public let daySections: [TimelineDaySection]
    public let unscheduledVouchers: [Voucher]
    public let usedOrExpiredVouchers: [Voucher]
    public let upNextVoucher: Voucher?
}

public enum TimelineEngine {
    public static func buildLayout(
        vouchers: [Voucher],
        tripTimeZone: TimeZone,
        hideUsedAndExpiredInMainFlow: Bool = true,
        now: Date = Date()
    ) -> TripTimelineLayout {
        let todayInDest = WallClockDate.today(in: tripTimeZone, now: now)

        var flexiblePasses: [Voucher] = []
        var unscheduled: [Voucher] = []
        var usedOrExpired: [Voucher] = []
        var activeVouchers: [Voucher] = []

        for voucher in vouchers {
            let expired = DestinationClock.isExpired(voucher, now: now)
            if voucher.isUsed || expired {
                usedOrExpired.append(voucher)
                if hideUsedAndExpiredInMainFlow {
                    continue
                }
            }
            activeVouchers.append(voucher)
        }

        // Collect all dates to build day buckets
        var dateSet = Set<WallClockDate>()
        var stayRanges: [(voucher: Voucher, start: WallClockDate, end: WallClockDate)] = []

        for voucher in activeVouchers {
            switch voucher.timeMode {
            case .flexiblePass:
                flexiblePasses.append(voucher)
            case .exact, .singleDay:
                if let d = WallClockDate.parse(voucher.startDateString) {
                    dateSet.insert(d)
                } else {
                    unscheduled.append(voucher)
                }
            case .multiDaySpan:
                if let start = WallClockDate.parse(voucher.startDateString) {
                    let end = WallClockDate.parse(voucher.endDateString) ?? start
                    dateSet.insert(start)
                    for d in WallClockDate.dateRange(from: start, to: end, maxDays: 30) {
                        dateSet.insert(d)
                    }
                    stayRanges.append((voucher, start, end))
                } else {
                    unscheduled.append(voucher)
                }
            }
        }

        let sortedDates = dateSet.sorted()
        let firstDate = sortedDates.first

        var sections: [TimelineDaySection] = []
        for date in sortedDates {
            let dayNum = firstDate.map { $0.daysUntil(date) + 1 } ?? 1

            // Multi-day stays covering this date (including check-in day through check-out day)
            let pinnedStays = stayRanges
                .filter { date >= $0.start && date <= $0.end }
                .map(\.voucher)

            let allDay = activeVouchers.filter { v in
                v.timeMode == .singleDay && WallClockDate.parse(v.startDateString) == date
            }.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }

            let timed = activeVouchers.filter { v in
                if v.timeMode == .exact && WallClockDate.parse(v.startDateString) == date {
                    return true
                }
                // Also show full Hotel check-in card on its check-in date
                if v.timeMode == .multiDaySpan && WallClockDate.parse(v.startDateString) == date {
                    return true
                }
                return false
            }.sorted { lhs, rhs in
                let lt = WallClockTime.parse(lhs.startTimeString)?.totalMinutes ?? (lhs.timeMode == .multiDaySpan ? 15 * 60 : 9 * 60)
                let rt = WallClockTime.parse(rhs.startTimeString)?.totalMinutes ?? (rhs.timeMode == .multiDaySpan ? 15 * 60 : 9 * 60)
                if lt != rt { return lt < rt }
                return lhs.title.localizedCompare(rhs.title) == .orderedAscending
            }

            // Skip intermediate empty days that only have a pinned stay and no events if desired?
            // Keeping active stay days only when they are today or have events keeps timeline compact!
            if allDay.isEmpty && timed.isEmpty && date != todayInDest {
                continue
            }

            sections.append(
                TimelineDaySection(
                    id: date.isoString,
                    date: date,
                    dayNumber: dayNum,
                    isToday: date == todayInDest,
                    isPast: date < todayInDest,
                    pinnedStays: pinnedStays,
                    allDayVouchers: allDay,
                    timedVouchers: timed
                )
            )
        }

        // Sort flexible passes: expiring sooner first
        flexiblePasses.sort { lhs, rhs in
            let le = lhs.endDateString ?? "9999-12-31"
            let re = rhs.endDateString ?? "9999-12-31"
            if le != re { return le < re }
            return lhs.title.localizedCompare(rhs.title) == .orderedAscending
        }

        // Sort used/expired reverse chronologically
        usedOrExpired.sort { lhs, rhs in
            let ld = DestinationClock.startInstant(for: lhs) ?? lhs.updatedAt
            let rd = DestinationClock.startInstant(for: rhs) ?? rhs.updatedAt
            return ld > rd
        }

        let upNext = nextUpcomingVoucher(from: vouchers, now: now)

        return TripTimelineLayout(
            flexiblePasses: flexiblePasses,
            daySections: sections,
            unscheduledVouchers: unscheduled,
            usedOrExpiredVouchers: usedOrExpired,
            upNextVoucher: upNext
        )
    }

    /// Selects the single highest-priority upcoming voucher for Hero Card, Widget, and Live Activity.
    public static func nextUpcomingVoucher(from vouchers: [Voucher], now: Date = Date()) -> Voucher? {
        let candidates = vouchers.filter { !$0.isUsed && !DestinationClock.isExpired($0, now: now) }
        guard !candidates.isEmpty else { return nil }

        // Priority 1: Exact-time or check-in vouchers with a concrete start instant, sorted soonest first
        let timed = candidates
            .filter { $0.timeMode == .exact || $0.timeMode == .multiDaySpan }
            .compactMap { v -> (Voucher, Date)? in
                guard let start = DestinationClock.startInstant(for: v) else { return nil }
                return (v, start)
            }
            .sorted { $0.1 < $1.1 }

        if let next = timed.first?.0 {
            return next
        }

        // Priority 2: Single-day vouchers sorted by date
        let singleDay = candidates
            .filter { $0.timeMode == .singleDay }
            .sorted { ($0.startDateString ?? "9999") < ($1.startDateString ?? "9999") }
        if let next = singleDay.first {
            return next
        }

        // Priority 3: Flexible pass
        return candidates.first
    }

    /// Picks the currently active or soonest upcoming trip for immediate launch view.
    public static func primaryTrip(from trips: [Trip], now: Date = Date()) -> Trip? {
        let active = trips.filter { !$0.isArchived }
        guard !active.isEmpty else { return trips.first }

        // Prefer a trip currently ongoing in its destination timezone
        for trip in active {
            let today = WallClockDate.today(in: trip.effectiveTimeZone, now: now)
            let bounds = trip.inferredDateBounds
            if let s = WallClockDate.parse(bounds.start),
               let e = WallClockDate.parse(bounds.end ?? bounds.start),
               today >= s && today <= e {
                return trip
            }
        }

        // Next, soonest upcoming trip
        let upcoming = active
            .compactMap { trip -> (Trip, WallClockDate)? in
                guard let s = WallClockDate.parse(trip.inferredDateBounds.start) else { return nil }
                let today = WallClockDate.today(in: trip.effectiveTimeZone, now: now)
                return s >= today ? (trip, s) : nil
            }
            .sorted { $0.1 < $1.1 }
        if let next = upcoming.first?.0 {
            return next
        }

        return active.sorted { $0.updatedAt > $1.updatedAt }.first
    }
}
