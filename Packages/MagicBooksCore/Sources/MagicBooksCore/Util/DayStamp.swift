import Foundation

/// A calendar day independent of time zone ("2026-12-15").
/// Story dates are calendar days, so they are stored without a time component.
public struct DayStamp: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public var year: Int
    public var month: Int
    public var day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Parses "YYYY-MM-DD".
    public init?(_ iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        self.init(year: parts[0], month: parts[1], day: parts[2])
    }

    public init(date: Date, timeZone: TimeZone = .current) {
        let c = DayStamp.calendar(timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year ?? 1970, month: c.month ?? 1, day: c.day ?? 1)
    }

    public var iso: String { String(format: "%04d-%02d-%02d", year, month, day) }
    public var description: String { iso }

    public static func calendar(_ tz: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    /// Midnight at the start of this day in the given zone.
    public func startDate(in tz: TimeZone = .current) -> Date {
        DayStamp.calendar(tz).date(from: DateComponents(year: year, month: month, day: day, hour: 0)) ?? Date(timeIntervalSince1970: 0)
    }

    /// Noon UTC: a stable instant for astronomy when no time is known.
    public var noonUTC: Date {
        DayStamp.calendar(TimeZone(identifier: "UTC")!).date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date(timeIntervalSince1970: 0)
    }

    public func adding(days: Int) -> DayStamp {
        let utc = TimeZone(identifier: "UTC")!
        let d = DayStamp.calendar(utc).date(byAdding: .day, value: days, to: startDate(in: utc))!
        return DayStamp(date: d, timeZone: utc)
    }

    /// Whole days from `self` to `other` (positive when other is later).
    public func days(to other: DayStamp) -> Int {
        let utc = TimeZone(identifier: "UTC")!
        return DayStamp.calendar(utc).dateComponents([.day], from: startDate(in: utc), to: other.startDate(in: utc)).day ?? 0
    }

    public var weekday: Int { // 1 = Sunday
        DayStamp.calendar(TimeZone(identifier: "UTC")!).component(.weekday, from: noonUTC)
    }

    public var longFormatted: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "MMMM d, yyyy"
        return f.string(from: noonUTC)
    }

    public var weekdayName: String {
        ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"][weekday - 1]
    }

    public static func < (lhs: DayStamp, rhs: DayStamp) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // Encode as a plain ISO string to keep archives readable.
    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = DayStamp(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }
}

/// Injectable clock so scheduling can be tested with a controlled time.
public protocol DestinyClock: Sendable {
    func now() -> Date
}

public struct SystemClock: DestinyClock {
    public init() {}
    public func now() -> Date { Date() }
}

public final class TestClock: DestinyClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    public init(_ start: Date) { current = start }
    public func now() -> Date { lock.lock(); defer { lock.unlock() }; return current }
    public func set(_ d: Date) { lock.lock(); current = d; lock.unlock() }
    public func advance(seconds: TimeInterval) { lock.lock(); current += seconds; lock.unlock() }
}

/// Deterministic RNG (SplitMix64) so genre picks etc. are reproducible per person/day.
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    public init(string: String) {
        var h: UInt64 = 1469598103934665603
        for b in string.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        self.init(seed: h)
    }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    public mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
}

public extension Date {
    var iso8601: String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.string(from: self)
    }
}
