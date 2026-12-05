import Foundation

/// The ISO 8601 dates of the API contract and of the files kept on the device,
/// on whole milliseconds: the parsers of Foundation refuse the microseconds the
/// Flutter plugin writes, or round them.
package enum IsoTime {
    /// A date with its time zone, `Z` or `±HH:MM`, and 0 to 6 digits of
    /// fraction, cut to the millisecond. Nil for anything else.
    static func parse(_ text: String) -> Date? {
        guard let parts = IsoParts(text),
              let zone = TimeZone(secondsFromGMT: parts.offsetSeconds),
              let wholeSeconds = calendar(in: zone).date(from: parts.components)
        else { return nil }
        return dateOf(milliseconds: milliseconds(of: wholeSeconds) + parts.milliseconds)
    }

    /// The instant in whole milliseconds since 1970-01-01T00:00:00Z.
    static func milliseconds(of date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 * millisecondsPerSecond).rounded())
    }

    static func dateOf(milliseconds: Int64) -> Date {
        Date(timeIntervalSince1970: Double(milliseconds) / millisecondsPerSecond)
    }

    /// UTC with milliseconds, e.g. `2026-09-03T08:15:00.000Z`, as the files of
    /// the queue keep their dates.
    static func utcString(_ date: Date) -> String {
        let (epochSeconds, millisecond) = splitSeconds(milliseconds(of: date))
        return localString(epochSeconds: epochSeconds, in: utc) + "." + padded(millisecond, width: millisecondWidth) + "Z"
    }

    /// The local time of `timeZone` with its offset and without fraction, e.g.
    /// `2026-09-03T10:15:00+02:00`, as the payload carries its dates.
    package static func offsetString(_ date: Date, timeZone: TimeZone) -> String {
        let (epochSeconds, _) = splitSeconds(milliseconds(of: date))
        let offsetMinutes = timeZone.secondsFromGMT(for: date) / secondsPerMinute
        let sign = offsetMinutes < 0 ? "-" : "+"
        let hours = padded(abs(offsetMinutes) / minutesPerHour, width: 2)
        let minutes = padded(abs(offsetMinutes) % minutesPerHour, width: 2)
        return localString(epochSeconds: epochSeconds, in: timeZone) + sign + hours + ":" + minutes
    }

    /// The whole seconds and the milliseconds left, the latter from 0 to 999.
    private static func splitSeconds(_ milliseconds: Int64) -> (Int64, Int) {
        let perSecond = Int64(millisecondsPerSecond)
        let millisecond = (milliseconds % perSecond + perSecond) % perSecond
        return ((milliseconds - millisecond) / perSecond, Int(millisecond))
    }

    private static let millisecondsPerSecond: Double = 1000
    private static let millisecondWidth = 3
    private static let yearWidth = 4
    private static let secondsPerMinute = 60
    private static let minutesPerHour = 60
    private static let utc = TimeZone(secondsFromGMT: 0)!

    private static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private static func localString(epochSeconds: Int64, in timeZone: TimeZone) -> String {
        let wholeSeconds = Date(timeIntervalSince1970: TimeInterval(epochSeconds))
        let parts = calendar(in: timeZone).dateComponents([.year, .month, .day, .hour, .minute, .second], from: wholeSeconds)
        let day = [padded(parts.year ?? 0, width: yearWidth), padded(parts.month ?? 0, width: 2), padded(parts.day ?? 0, width: 2)]
        let time = [parts.hour, parts.minute, parts.second].map { padded($0 ?? 0, width: 2) }
        return day.joined(separator: "-") + "T" + time.joined(separator: ":")
    }

    private static func padded(_ value: Int, width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

/// The fields of an ISO 8601 date with its time zone.
private struct IsoParts {
    let components: DateComponents
    let milliseconds: Int64
    let offsetSeconds: Int

    private static let pattern = try! NSRegularExpression(
        pattern: #"^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{1,6}))?(?:(Z)|([+-])(\d{2}):(\d{2}))$"#
    )
    private static let millisecondDigits = 3
    private static let secondsPerMinute = 60
    private static let minutesPerHour = 60

    private enum Group: Int {
        case year = 1, month, day, hour, minute, second, fraction, utc, offsetSign, offsetHours, offsetMinutes
    }

    init?(_ text: String) {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = Self.pattern.firstMatch(in: text, range: range) else { return nil }
        func group(_ name: Group) -> String? {
            Range(match.range(at: name.rawValue), in: text).map { String(text[$0]) }
        }
        func number(_ name: Group) -> Int { group(name).flatMap { Int($0) } ?? 0 }
        components = DateComponents(
            year: number(.year), month: number(.month), day: number(.day),
            hour: number(.hour), minute: number(.minute), second: number(.second)
        )
        let paddedFraction = (group(.fraction) ?? "") + String(repeating: "0", count: Self.millisecondDigits)
        milliseconds = Int64(paddedFraction.prefix(Self.millisecondDigits)) ?? 0
        let sign = group(.offsetSign) == "-" ? -1 : 1
        let offsetMinutes = number(.offsetHours) * Self.minutesPerHour + number(.offsetMinutes)
        offsetSeconds = group(.utc) == nil ? sign * offsetMinutes * Self.secondsPerMinute : 0
    }
}
