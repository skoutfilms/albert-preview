import Foundation

// Supplements & Medications: the person's own list, their own schedule, and
// what they recorded. Kept apart from peptide plans, so it never touches dose
// numbers or injection-site history. Pure and testable.

public enum SupplementCategory: String, Codable, CaseIterable, Sendable, Identifiable {
    case vitamin, mineral, supplement, hormone, medication, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .vitamin: "Vitamin"
        case .mineral: "Mineral"
        case .supplement: "Supplement"
        case .hormone: "Hormone"
        case .medication: "Medication"
        case .other: "Other"
        }
    }
}

/// When in the day an item is taken: a label the person chose, optionally with
/// a clock time. Each slot is logged on its own, so a morning and an evening
/// entry for one item are separate.
public struct SupplementSlot: Codable, Equatable, Hashable, Sendable, Identifiable {
    /// Stable within its item; part of each occurrence ID.
    public var id: String
    public var label: String
    public var hour: Int?
    public var minute: Int?

    public init(id: String, label: String, hour: Int? = nil, minute: Int? = nil) {
        self.id = id; self.label = label; self.hour = hour; self.minute = minute
    }

    /// The order slots are shown in: by clock time, else by the usual part of day.
    public var sortKey: Int {
        if let hour { return hour * 60 + (minute ?? 0) }
        switch label.lowercased() {
        case "morning": return 8 * 60
        case "midday", "lunch": return 12 * 60
        case "afternoon": return 15 * 60
        case "evening": return 18 * 60
        case "bedtime", "night": return 22 * 60
        default: return 23 * 60 + 59
        }
    }

    public static let presets = ["Morning", "Midday", "Afternoon", "Evening", "Bedtime"]
}

public enum SupplementSchedule: Codable, Equatable, Sendable {
    case daily([SupplementSlot])
    /// Weekdays use Calendar numbering, 1 = Sunday … 7 = Saturday. Kept as a
    /// sorted list so two backups of the same data are identical.
    case weekdays([Int], [SupplementSlot])
    /// Logged whenever it is taken; never counted as scheduled.
    case asNeeded

    public var slots: [SupplementSlot] {
        switch self {
        case .daily(let s), .weekdays(_, let s): s
        case .asNeeded: []
        }
    }

    public func isScheduled(on day: LocalDay) -> Bool {
        switch self {
        case .daily(let s): !s.isEmpty
        case .weekdays(let days, let s): !s.isEmpty && days.contains(day.weekday)
        case .asNeeded: false
        }
    }
}

/// One scheduled moment for one item on one day.
public struct SupplementOccurrence: Equatable, Hashable, Sendable, Identifiable {
    public let itemID: UUID
    public let day: LocalDay
    public let slot: SupplementSlot
    public var id: String { SupplementPlanner.occurrenceID(item: itemID, day: day, slot: slot.id) }
}

public enum SupplementPlanner {
    public static func occurrenceID(item: UUID, day: LocalDay, slot: String) -> String {
        "supp|\(item.uuidString)|\(day.description)|\(slot)"
    }

    /// Scheduled occurrences on `day` for items that were active then.
    /// Saving or editing an item never records anything as taken.
    public static func occurrences(items: [(id: UUID, schedule: SupplementSchedule)], on day: LocalDay)
        -> [SupplementOccurrence] {
        items.flatMap { item in
            item.schedule.isScheduled(on: day)
                ? item.schedule.slots.map { SupplementOccurrence(itemID: item.id, day: day, slot: $0) }
                : []
        }
        .sorted { ($0.slot.sortKey, $0.itemID.uuidString) < ($1.slot.sortKey, $1.itemID.uuidString) }
    }

    /// "5 for today", "2 of 5 logged", "All 5 logged", "4 logged · 1 skipped".
    /// Never opens the day with a zero score. Counts scheduled occurrences
    /// only; as-needed logs and extra logs never inflate it. A skip is the
    /// person's answer for that slot, said plainly, never as a gap.
    public static func summary(scheduled: [SupplementOccurrence], loggedOccurrenceIDs: Set<String>,
                               skippedOccurrenceIDs: Set<String> = [], asNeededToday: Int) -> String {
        if scheduled.isEmpty {
            return asNeededToday > 0 ? "\(asNeededToday) as-needed logged today" : "Nothing scheduled today"
        }
        let done = scheduled.filter { loggedOccurrenceIDs.contains($0.id) }.count
        let skipped = scheduled.filter { !loggedOccurrenceIDs.contains($0.id) && skippedOccurrenceIDs.contains($0.id) }.count
        let n = scheduled.count
        let skippedText = "\(skipped) skipped"
        if done + skipped == n && skipped > 0 {
            if done == 0 { return n == 1 ? "Skipped for today" : "All \(n) skipped" }
            return "\(done) logged · \(skippedText)"
        }
        if done == 0 && skipped == 0 { return "\(n) for today" }
        if done == n { return n == 1 ? "Logged for today" : "All \(n) logged" }
        return skipped > 0 ? "\(done) of \(n) logged · \(skippedText)" : "\(done) of \(n) logged"
    }
}
