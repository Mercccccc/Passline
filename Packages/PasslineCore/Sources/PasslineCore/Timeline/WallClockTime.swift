import Foundation

/// Pure calendar date ("YYYY-MM-DD") without timezone shift.
public struct WallClockDate: Comparable, Hashable, Sendable, Codable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public var isoString: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: WallClockDate, rhs: WallClockDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    public static func parse(_ string: String?) -> WallClockDate? {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let normalized = raw.replacingOccurrences(of: "/", with: "-")
        let parts = normalized.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]),
              (1970...2100).contains(y),
              (1...12).contains(m),
              (1...31).contains(d) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let comps = DateComponents(year: y, month: m, day: d)
        guard let date = cal.date(from: comps) else { return nil }
        let verified = cal.dateComponents([.year, .month, .day], from: date)
        guard verified.year == y, verified.month == m, verified.day == d else { return nil }
        return WallClockDate(year: y, month: m, day: d)
    }

    public static func today(in timeZone: TimeZone, now: Date = Date()) -> WallClockDate {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.year, .month, .day], from: now)
        return WallClockDate(year: c.year ?? 2026, month: c.month ?? 1, day: c.day ?? 1)
    }

    public func addingDays(_ delta: Int) -> WallClockDate {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let base = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
        let shifted = cal.date(byAdding: .day, value: delta, to: base) ?? base
        let c = cal.dateComponents([.year, .month, .day], from: shifted)
        return WallClockDate(year: c.year ?? year, month: c.month ?? month, day: c.day ?? day)
    }

    public func daysUntil(_ other: WallClockDate) -> Int {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let d1 = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
        let d2 = cal.date(from: DateComponents(year: other.year, month: other.month, day: other.day, hour: 12)) ?? Date()
        return cal.dateComponents([.day], from: d1, to: d2).day ?? 0
    }

    public static func dateRange(from start: WallClockDate, to end: WallClockDate, maxDays: Int = 60) -> [WallClockDate] {
        guard start <= end else { return [start] }
        let span = min(start.daysUntil(end), maxDays)
        return (0...span).map { start.addingDays($0) }
    }

    public var weekdayShortChinese: String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return ""
        }
        let wd = cal.component(.weekday, from: date)
        let names = ["", "周日", "周一", "周二", "周三", "周四", "周五", "周六"]
        return (1...7).contains(wd) ? names[wd] : ""
    }

    public var displayMonthDayWeekday: String {
        formattedMonthDayWeekday(locale: .current)
    }

    public func formattedMonthDayWeekday(locale: Locale) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return isoString
        }
        let langCode = locale.language.languageCode?.identifier ?? ""
        if langCode == "zh" {
            return "\(month)月\(day)日 \(weekdayShortChinese)"
        }
        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEMMMd")
        return formatter.string(from: date)
    }

    public static func shortMonthDay(_ isoString: String) -> String {
        guard let d = parse(isoString) else { return isoString }
        return "\(d.month)/\(d.day)"
    }
}

/// Pure wall-clock time ("HH:mm") without timezone shift.
public struct WallClockTime: Comparable, Hashable, Sendable, Codable {
    public let hour: Int
    public let minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    public var totalMinutes: Int { hour * 60 + minute }

    public var formatted: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public static func < (lhs: WallClockTime, rhs: WallClockTime) -> Bool {
        lhs.totalMinutes < rhs.totalMinutes
    }

    public static func parse(_ string: String?) -> WallClockTime? {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let parts = raw.split(separator: ":")
        guard parts.count >= 2,
              let h = Int(parts[0]),
              let m = Int(parts[1]),
              (0...23).contains(h),
              (0...59).contains(m) else {
            return nil
        }
        return WallClockTime(hour: h, minute: m)
    }
}

/// Resolves wall-clock voucher timestamps against a destination TimeZone for countdowns, "Today", and expiration.
public enum DestinationClock {
    public static func resolveDate(
        dateString: String?,
        timeString: String?,
        timeZone: TimeZone,
        defaultHour: Int = 9,
        defaultMinute: Int = 0
    ) -> Date? {
        guard let date = WallClockDate.parse(dateString) else { return nil }
        let time = WallClockTime.parse(timeString)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let comps = DateComponents(
            timeZone: timeZone,
            year: date.year,
            month: date.month,
            day: date.day,
            hour: time?.hour ?? defaultHour,
            minute: time?.minute ?? defaultMinute
        )
        return cal.date(from: comps)
    }

    public static func startInstant(for voucher: Voucher) -> Date? {
        let tz = voucher.effectiveTimeZone
        switch voucher.timeMode {
        case .exact:
            return resolveDate(dateString: voucher.startDateString, timeString: voucher.startTimeString, timeZone: tz, defaultHour: 9, defaultMinute: 0)
        case .singleDay:
            return resolveDate(dateString: voucher.startDateString, timeString: nil, timeZone: tz, defaultHour: 0, defaultMinute: 0)
        case .multiDaySpan:
            return resolveDate(dateString: voucher.startDateString, timeString: voucher.startTimeString, timeZone: tz, defaultHour: 15, defaultMinute: 0)
        case .flexiblePass:
            return resolveDate(dateString: voucher.startDateString, timeString: nil, timeZone: tz, defaultHour: 0, defaultMinute: 0)
        }
    }

    public static func expirationInstant(for voucher: Voucher) -> Date? {
        let tz = voucher.effectiveTimeZone
        switch voucher.timeMode {
        case .exact:
            if let endDate = voucher.endDateString ?? voucher.startDateString,
               let endTime = voucher.endTimeString,
               let explicitEnd = resolveDate(dateString: endDate, timeString: endTime, timeZone: tz) {
                return explicitEnd
            }
            // Default grace window: 3 hours after start time
            return startInstant(for: voucher)?.addingTimeInterval(3 * 3600)
        case .singleDay:
            return resolveDate(dateString: voucher.startDateString, timeString: "23:59", timeZone: tz)
        case .multiDaySpan:
            let endDate = voucher.endDateString ?? voucher.startDateString
            return resolveDate(dateString: endDate, timeString: voucher.endTimeString, timeZone: tz, defaultHour: 12, defaultMinute: 0)
        case .flexiblePass:
            guard let endDate = voucher.endDateString else { return nil }
            return resolveDate(dateString: endDate, timeString: "23:59", timeZone: tz)
        }
    }

    public static func isExpired(_ voucher: Voucher, now: Date = Date()) -> Bool {
        guard let exp = expirationInstant(for: voucher) else { return false }
        return now > exp
    }

    public static func relativeCountdownText(for voucher: Voucher, now: Date = Date()) -> String {
        if voucher.isUsed { return String(localized: "Used", bundle: .module) }
        if isExpired(voucher, now: now) { return String(localized: "Expired", bundle: .module) }

        switch voucher.timeMode {
        case .flexiblePass:
            if let end = voucher.endDateString {
                let shortDate = WallClockDate.shortMonthDay(end)
                return String(localized: "Valid until \(shortDate)", bundle: .module)
            }
            return String(localized: "Anytime", bundle: .module)
        case .singleDay:
            guard let d = WallClockDate.parse(voucher.startDateString) else {
                return String(localized: "All Day", bundle: .module)
            }
            let today = WallClockDate.today(in: voucher.effectiveTimeZone, now: now)
            let diff = today.daysUntil(d)
            if diff == 0 { return String(localized: "Valid Today", bundle: .module) }
            if diff == 1 { return String(localized: "Valid Tomorrow", bundle: .module) }
            if diff > 1 { return String(localized: "In \(diff)d", bundle: .module) }
            return String(localized: "Expired", bundle: .module)
        case .multiDaySpan:
            guard let start = WallClockDate.parse(voucher.startDateString) else {
                return String(localized: "Hotel Stay", bundle: .module)
            }
            let end = WallClockDate.parse(voucher.endDateString) ?? start
            let today = WallClockDate.today(in: voucher.effectiveTimeZone, now: now)
            if today >= start && today <= end {
                return today == end
                    ? String(localized: "Check-out Today", bundle: .module)
                    : String(localized: "Staying", bundle: .module)
            }
            let diff = today.daysUntil(start)
            if diff == 1 { return String(localized: "Check-in Tomorrow", bundle: .module) }
            if diff > 1 { return String(localized: "Check-in in \(diff)d", bundle: .module) }
            return String(localized: "Checked Out", bundle: .module)
        case .exact:
            guard let start = startInstant(for: voucher) else {
                return String(localized: "Time TBD", bundle: .module)
            }
            let seconds = start.timeIntervalSince(now)
            if seconds <= 0 {
                return String(localized: "In Progress", bundle: .module)
            }
            let minutes = Int(seconds / 60)
            if minutes < 60 {
                let mins = max(1, minutes)
                return String(localized: "In \(mins)m", bundle: .module)
            }
            let hours = minutes / 60
            if hours < 24 {
                let remMin = minutes % 60
                if remMin > 0 {
                    return String(localized: "In \(hours)h \(remMin)m", bundle: .module)
                }
                return String(localized: "In \(hours)h", bundle: .module)
            }
            let days = hours / 24
            return String(localized: "In \(days)d", bundle: .module)
        }
    }
}
