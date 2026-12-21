import Foundation

/// How a plan repeats. The app records the user's existing plan; it never
/// suggests one.
public enum Cadence: Hashable, Codable, Sendable {
    /// Every `n` days counted from the start day. `1` is daily, `7` is weekly.
    case everyNDays(Int)
    /// Selected weekdays, 1 = Sunday … 7 = Saturday.
    case weekdays(Set<Int>)
    /// Repeating block of `on` scheduled days then `off` planned days off,
    /// counted from the start day.
    case onOff(on: Int, off: Int)
    /// No schedule. Entries are logged when they happen.
    case asNeeded
}

/// Same JSON shape as the compiler's own, but weekdays are always written in
/// order, so two exports of the same plan are byte-for-byte identical.
extension Cadence {
    private enum Key: String, CodingKey { case everyNDays, weekdays, onOff, asNeeded }
    private enum One: String, CodingKey { case _0 }
    private enum OnOff: String, CodingKey { case on, off }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        guard let key = c.allKeys.first, c.allKeys.count == 1 else {
            throw DecodingError.dataCorrupted(.init(codingPath: c.codingPath, debugDescription: "Unknown cadence"))
        }
        switch key {
        case .everyNDays:
            self = .everyNDays(try c.nestedContainer(keyedBy: One.self, forKey: key).decode(Int.self, forKey: ._0))
        case .weekdays:
            self = .weekdays(Set(try c.nestedContainer(keyedBy: One.self, forKey: key).decode([Int].self, forKey: ._0)))
        case .onOff:
            let n = try c.nestedContainer(keyedBy: OnOff.self, forKey: key)
            self = .onOff(on: try n.decode(Int.self, forKey: .on), off: try n.decode(Int.self, forKey: .off))
        case .asNeeded:
            self = .asNeeded
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        switch self {
        case .everyNDays(let n):
            var o = c.nestedContainer(keyedBy: One.self, forKey: .everyNDays); try o.encode(n, forKey: ._0)
        case .weekdays(let days):
            var o = c.nestedContainer(keyedBy: One.self, forKey: .weekdays); try o.encode(days.sorted(), forKey: ._0)
        case .onOff(let on, let off):
            var o = c.nestedContainer(keyedBy: OnOff.self, forKey: .onOff)
            try o.encode(on, forKey: .on); try o.encode(off, forKey: .off)
        case .asNeeded:
            _ = c.nestedContainer(keyedBy: One.self, forKey: .asNeeded)
        }
    }
}

public struct ReminderTime: Hashable, Codable, Sendable {
    public var hour: Int
    public var minute: Int
    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }
}

/// An inclusive range of paused days. `end == nil` means paused until resumed.
public struct Pause: Hashable, Codable, Sendable {
    public var start: LocalDay
    public var end: LocalDay?
    public init(start: LocalDay, end: LocalDay? = nil) {
        self.start = start
        self.end = end
    }
    func contains(_ day: LocalDay) -> Bool {
        day >= start && (end.map { day <= $0 } ?? true)
    }
}

/// One schedule for one compound or blend.
///
/// `start` is the plan's original start day, which may be before the day the
/// user installed the app. Nothing here creates log entries: a plan only says
/// which days are scheduled.
public struct Plan: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var start: LocalDay
    /// Inclusive last day. `nil` means open-ended.
    public var end: LocalDay?
    public var cadence: Cadence
    /// The zone reminders are scheduled in. Changing it is an explicit user action.
    public var timeZoneID: String
    /// `nil` means no reminders for this plan.
    public var reminder: ReminderTime?
    public var pauses: [Pause]
    /// The usual amount and unit while this revision was in force, so a
    /// step-up (2.5 → 5 mg) is part of the plan's history. `nil` in plans
    /// saved before this existed; callers then use the entry's current amount.
    public var usualAmount: Decimal?
    public var unit: String?
    /// The day the person archived this entry: stopped, set aside, history
    /// kept. `nil` for an active entry and in plans saved before this existed.
    public var archivedOn: LocalDay?

    public init(
        id: UUID = UUID(),
        name: String,
        start: LocalDay,
        end: LocalDay? = nil,
        cadence: Cadence,
        timeZoneID: String,
        reminder: ReminderTime? = nil,
        pauses: [Pause] = [],
        usualAmount: Decimal? = nil,
        unit: String? = nil
    ) {
        self.id = id
        self.name = name
        self.start = start
        self.end = end
        self.cadence = cadence
        self.timeZoneID = timeZoneID
        self.reminder = reminder
        self.usualAmount = usualAmount
        self.unit = unit
        self.pauses = pauses
    }

    /// The inclusive end day of a plan that runs a whole number of weeks.
    public static func endDay(start: LocalDay, weeks: Int) -> LocalDay {
        start.adding(days: weeks * 7 - 1)
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneID) ?? .gmt
    }
}

public enum DayStatus: Hashable, Sendable {
    /// Before the plan's start day.
    case notStarted
    /// A dose is scheduled on this day.
    case scheduled
    /// Inside the plan, and the plan says no dose today. Never a missed dose.
    case plannedOff
    /// Inside a pause. Nothing is due and no reminder fires.
    case paused
    /// After the inclusive end day. The plan stays visible; nothing is due.
    case ended
    /// The plan has no schedule.
    case asNeeded
}

/// Where a day sits inside a plan, for labels like "Week 3 of 8".
public struct PlanPosition: Hashable, Sendable {
    /// 1-based day counted from the original start day.
    public let dayOfPlan: Int
    /// 1-based week counted from the original start day.
    public let weekOfPlan: Int
    public let totalDays: Int?
    public let totalWeeks: Int?
    /// For on/off plans: 1-based day inside the current on or off block.
    public let dayOfBlock: Int?
    public let blockLength: Int?
    public let isOnBlock: Bool?
}

/// One scheduled day of one plan.
public struct Occurrence: Identifiable, Hashable, Sendable {
    /// Stable across launches and edits: plan id plus local day. Confirming an
    /// occurrence twice must resolve to the same record.
    public let id: String
    public let planID: UUID
    public let day: LocalDay
    /// When the reminder fires, or `nil` if the plan has reminders off.
    public let fireDate: Date?
}
