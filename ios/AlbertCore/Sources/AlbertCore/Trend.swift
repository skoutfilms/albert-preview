import Foundation

/// One dated measurement, already converted to the unit being displayed.
public struct TrendPoint: Hashable, Sendable {
    public let date: Date
    public let value: Double
    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

/// The latest measurement and the trend, reported separately. A single
/// reading is noisy; the trend compares the average of the last seven days
/// with the average of the seven days before. Nothing here says why a number
/// moved.
public struct TrendSummary: Equatable, Sendable {
    public var latest: TrendPoint?
    /// Mean of the entries in the last seven days, if there are at least two.
    public var recentAverage: Double?
    public var recentCount: Int
    /// Mean of the entries in the seven days before that, if at least two.
    public var previousAverage: Double?
    public var previousCount: Int
    /// `recentAverage - previousAverage`, when both exist.
    public var change: Double? {
        guard let recentAverage, let previousAverage else { return nil }
        return recentAverage - previousAverage
    }
}

public enum Trend {
    public static let windowDays = 7
    public static let minimumEntries = 2
    private static let poundsPerKilogram = 2.2046226218

    public static func convert(_ value: Double, from: String, to: String) -> Double {
        switch (from, to) {
        case ("kg", "lb"): return value * poundsPerKilogram
        case ("lb", "kg"): return value / poundsPerKilogram
        default: return value
        }
    }

    /// The weigh-ins in each window: the last 7 local days including today,
    /// and the 7 days before. The summary and its "How is this calculated?"
    /// screen both read from here, so they can never disagree.
    public static func windows(_ points: [TrendPoint], now: Date, zone: TimeZone)
        -> (recent: [TrendPoint], previous: [TrendPoint]) {
        let today = LocalDay(now, in: zone)
        func members(_ range: ClosedRange<Int>) -> [TrendPoint] {
            points.filter { range.contains(today.days(since: LocalDay($0.date, in: zone))) }
                .sorted { $0.date > $1.date }
        }
        return (members(0...(windowDays - 1)), members(windowDays...(2 * windowDays - 1)))
    }

    public static func summary(_ points: [TrendPoint], now: Date, zone: TimeZone) -> TrendSummary {
        func mean(_ v: [Double]) -> Double? {
            v.count >= minimumEntries ? v.reduce(0, +) / Double(v.count) : nil
        }
        let w = windows(points, now: now, zone: zone)
        let recent = w.recent.map(\.value)
        let previous = w.previous.map(\.value)
        return TrendSummary(
            latest: points.max { $0.date < $1.date },
            recentAverage: mean(recent), recentCount: recent.count,
            previousAverage: mean(previous), previousCount: previous.count)
    }

    /// A trailing seven-day average at each entry, for the chart's trend line.
    /// A point is produced only where the window holds at least two entries.
    public static func movingAverage(_ points: [TrendPoint], zone: TimeZone) -> [TrendPoint] {
        let sorted = points.sorted { $0.date < $1.date }
        let days = sorted.map { LocalDay($0.date, in: zone).dayNumber }
        return sorted.indices.compactMap { i in
            let window = sorted.indices.filter { j in
                j <= i && days[i] - days[j] < windowDays
            }
            guard window.count >= minimumEntries else { return nil }
            let mean = window.map { sorted[$0].value }.reduce(0, +) / Double(window.count)
            return TrendPoint(date: sorted[i].date, value: mean)
        }
    }
}
