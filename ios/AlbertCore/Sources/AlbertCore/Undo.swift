import Foundation

/// Everything about a saved entry that a correction can change.
public struct LogSnapshot: Equatable, Codable, Sendable {
    public var amount: String
    public var unit: String
    public var eventTime: Date
    public var siteID: UUID?
    public var occurrenceID: String?
    public var isSkip: Bool

    public init(amount: String, unit: String, eventTime: Date, siteID: UUID?,
                occurrenceID: String?, isSkip: Bool) {
        self.amount = amount; self.unit = unit; self.eventTime = eventTime
        self.siteID = siteID; self.occurrenceID = occurrenceID; self.isSkip = isSkip
    }
}

/// What a receipt remembers so that Undo can put things back.
public struct UndoTicket: Equatable, Sendable {
    public var recordID: UUID
    /// The record before this save, or nil if the save created it.
    public var before: LogSnapshot?
    /// The record exactly as this save left it.
    public var after: LogSnapshot

    public init(recordID: UUID, before: LogSnapshot?, after: LogSnapshot) {
        self.recordID = recordID; self.before = before; self.after = after
    }
}

public enum UndoOutcome: Equatable, Sendable {
    /// The save created the record: remove that record and nothing else.
    case remove
    /// The save edited the record: put these values back.
    case restore(LogSnapshot)
    /// The record has been changed again since the receipt. Leave it alone.
    case changedSince
    /// The record no longer exists.
    case gone
}

public enum UndoPlanner {
    /// Decides what Undo may do. It acts only if the record is still exactly
    /// as the receipt's save left it, so a newer change is never overwritten.
    public static func decide(_ ticket: UndoTicket, current: LogSnapshot?) -> UndoOutcome {
        guard let current else { return .gone }
        guard current == ticket.after else { return .changedSince }
        if let before = ticket.before { return .restore(before) }
        return .remove
    }
}

/// Which fields a correction actually changed, so a receipt can show old → new
/// for exactly those and nothing else.
public struct LogChange: Equatable, Sendable {
    public var amount = false
    public var unit = false
    /// The entry moved to another local day.
    public var day = false
    /// The time changed on the same day.
    public var time = false
    public var site = false

    public init() {}

    public var isEmpty: Bool { !(amount || unit || day || time || site) }

    /// Compares two versions of one record. Amounts compare by value, so
    /// "250" and "250.0" are the same; days compare in the given time zone.
    public static func between(_ before: LogSnapshot, _ after: LogSnapshot, zone: TimeZone) -> LogChange {
        var change = LogChange()
        change.amount = Decimal(string: before.amount) != Decimal(string: after.amount)
        change.unit = before.unit != after.unit
        if before.eventTime != after.eventTime {
            if LocalDay(before.eventTime, in: zone) != LocalDay(after.eventTime, in: zone) {
                change.day = true
            } else {
                change.time = true
            }
        }
        change.site = before.siteID != after.siteID
        return change
    }
}
