import Foundation

/// One notification that should be pending with the OS.
public struct ReminderRequest: Hashable, Sendable {
    /// Includes the fire time, so changing a plan's reminder time replaces the
    /// old notification instead of leaving it behind.
    public let id: String
    public let planID: UUID
    public let occurrenceID: String
    public let fireDate: Date
}

public enum ReminderQueue {
    public static let prefix = "albert.reminder|"

    /// The reminders that should be queued now, across every plan: future fire
    /// times only, inside a bounded window, earliest first, capped at `limit`
    /// (iOS keeps at most 64 pending notifications per app). Occurrences that
    /// are already confirmed or skipped get no reminder.
    public static func desired(
        plans: [Plan],
        confirmed: Set<String> = [],
        after now: Date,
        windowDays: Int = 14,
        limit: Int = 48
    ) -> [ReminderRequest] {
        plans
            .flatMap { plan in
                plan.desiredReminders(after: now, windowDays: windowDays, limit: limit).compactMap { occ in
                    guard let fire = occ.fireDate, !confirmed.contains(occ.id) else { return nil }
                    return ReminderRequest(
                        id: "\(prefix)\(occ.id)|\(Int(fire.timeIntervalSince1970))",
                        planID: plan.id, occurrenceID: occ.id, fireDate: fire)
                } as [ReminderRequest]
            }
            .sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
            .prefix(limit)
            .map { $0 }
    }

    /// Compares what should be pending with what is. Only this app's own
    /// reminder IDs are ever removed.
    public static func reconcile(
        desired: [ReminderRequest],
        pending: Set<String>
    ) -> (add: [ReminderRequest], remove: [String]) {
        let wanted = Set(desired.map(\.id))
        let add = desired.filter { !pending.contains($0.id) }
        let remove = pending.filter { $0.hasPrefix(prefix) && !wanted.contains($0) }.sorted()
        return (add, remove)
    }
}

// MARK: - Which plans remind, and how they read

/// Which entries send reminders.
public enum ReminderMode: String, Codable, CaseIterable, Sendable {
    /// Only the starred priority peptide.
    case priority
    /// Every active entry.
    case all
    /// Each entry switched on individually.
    case choose

    public var title: String {
        switch self {
        case .priority: "Priority peptide only"
        case .all: "All active peptides"
        case .choose: "Choose individually"
        }
    }
}

/// What a reminder says on the lock screen.
public enum ReminderPreview: String, Codable, CaseIterable, Sendable {
    /// Names nothing. The default.
    case `private`
    /// Names the entry.
    case named

    public var title: String {
        switch self {
        case .private: "Private"
        case .named: "Show peptide name"
        }
    }

    public func title(for name: String) -> String {
        switch self {
        case .private: "ALBERT reminder"
        case .named: "\(name) is scheduled"
        }
    }

    public func body(for name: String) -> String {
        switch self {
        case .private: "An entry in your plan is scheduled. Open ALBERT to review it."
        case .named: "Your plan has an entry scheduled for today. Tap to review and log."
        }
    }
}

/// Every reminder choice in one value. The star (`priorityID`) and the
/// per-entry switches (`chosen`) are separate on purpose: starring an entry
/// never switches anything else off, and switching an entry off never moves
/// the star.
public struct ReminderPrefs: Codable, Equatable, Hashable, Sendable {
    public var enabled: Bool
    public var mode: ReminderMode
    public var priorityID: UUID?
    public var chosen: Set<UUID>
    /// For entries with no usual time of their own.
    public var defaultTime: ReminderTime
    public var preview: ReminderPreview
    public var timeSensitive: Bool

    public init(enabled: Bool = false, mode: ReminderMode = .choose, priorityID: UUID? = nil,
                chosen: Set<UUID> = [], defaultTime: ReminderTime = ReminderTime(hour: 9, minute: 0),
                preview: ReminderPreview = .private, timeSensitive: Bool = false) {
        self.enabled = enabled; self.mode = mode; self.priorityID = priorityID; self.chosen = chosen
        self.defaultTime = defaultTime; self.preview = preview; self.timeSensitive = timeSensitive
    }

    /// Before this setting existed, a plan with a reminder time *was* a
    /// switched-on reminder. Start from exactly that, so nothing changes for
    /// anyone until they change it.
    public static func migrated(from plans: [Plan]) -> ReminderPrefs {
        let on = Set(plans.filter { $0.reminder != nil }.map(\.id))
        return ReminderPrefs(enabled: !on.isEmpty, mode: .choose, chosen: on)
    }

    /// Whether this entry sends reminders under the current mode.
    public func isOn(_ planID: UUID) -> Bool {
        guard enabled else { return false }
        switch mode {
        case .priority: return planID == priorityID
        case .all: return true
        case .choose: return chosen.contains(planID)
        }
    }

    /// Changes in wording or delivery replace every queued reminder, so the
    /// variant is part of each identifier.
    public var variant: String { "\(preview.rawValue)\(timeSensitive ? "-ts" : "")" }

    /// Stars an entry; starring the starred one clears it. Only one at a time.
    public mutating func toggleStar(_ id: UUID) {
        priorityID = priorityID == id ? nil : id
    }
}

public enum ReminderPolicy {
    /// The plans that remind, each with the time it reminds at: its own usual
    /// time, or the default. Rest days, pauses and end dates still come from
    /// the plan itself.
    public static func plans(_ plans: [Plan], prefs: ReminderPrefs) -> [Plan] {
        plans.filter { prefs.isOn($0.id) }.map { plan in
            var p = plan
            if p.reminder == nil { p.reminder = prefs.defaultTime }
            return p
        }
    }

    /// The next time this entry would remind, if it were on.
    public static func nextFire(_ plan: Plan, prefs: ReminderPrefs, after now: Date, windowDays: Int) -> Date? {
        var p = plan
        if p.reminder == nil { p.reminder = prefs.defaultTime }
        return p.desiredReminders(after: now, windowDays: windowDays, limit: 1).first?.fireDate
    }
}

// MARK: - Opening a reminder

/// What a reminder points at, read back from its occurrence ID.
public struct ReminderTarget: Hashable, Sendable {
    public let planID: UUID
    public let day: LocalDay

    /// Occurrence IDs are "<plan UUID>|YYYY-MM-DD".
    public init?(occurrenceID: String) {
        let parts = occurrenceID.split(separator: "|")
        guard parts.count == 2, let id = UUID(uuidString: String(parts[0])) else { return nil }
        let d = parts[1].split(separator: "-").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        planID = id
        day = LocalDay(d[0], d[1], d[2])
    }
}

/// The honest state of the occurrence a reminder was sent for, at the moment
/// it is opened. A reminder can be stale; the app never pretends it is not.
public enum ReminderLanding: Equatable, Sendable {
    /// Still to do: show the log sheet for this day.
    case open
    case logged
    case skipped
    /// The plan changed (new days, pause, end) and this day is no longer scheduled.
    case noLongerScheduled
    /// The entry itself was deleted.
    case entryRemoved

    public static func resolve(target: ReminderTarget, occurrenceID: String, plan: Plan?,
                               answered: [String: Bool]) -> ReminderLanding {
        if let isSkip = answered[occurrenceID] { return isSkip ? .skipped : .logged }
        guard let plan else { return .entryRemoved }
        return plan.status(on: target.day) == .scheduled ? .open : .noLongerScheduled
    }
}

// MARK: - Snoozes

extension ReminderQueue {
    public static let snoozePrefix = "albert.reminder|snooze|"

    /// The queue including "Remind me in 15 minutes" reminders. A snooze stays
    /// tied to its occurrence: it is dropped as soon as that occurrence is
    /// logged or skipped, or once its time has passed.
    public static func desired(
        plans: [Plan],
        prefs: ReminderPrefs,
        confirmed: Set<String>,
        snoozes: [String: Date],
        after now: Date,
        windowDays: Int,
        limit: Int
    ) -> [ReminderRequest] {
        guard prefs.enabled else { return [] }
        let scheduled = desired(plans: ReminderPolicy.plans(plans, prefs: prefs), confirmed: confirmed,
                                after: now, windowDays: windowDays, limit: limit)
            .map { ReminderRequest(id: "\($0.id)|\(prefs.variant)", planID: $0.planID,
                                   occurrenceID: $0.occurrenceID, fireDate: $0.fireDate) }
        let snoozed = snoozes.compactMap { occ, fire -> ReminderRequest? in
            guard fire > now, !confirmed.contains(occ), let t = ReminderTarget(occurrenceID: occ) else { return nil }
            return ReminderRequest(id: snoozeID(occurrenceID: occ, fire: fire, variant: prefs.variant),
                                   planID: t.planID, occurrenceID: occ, fireDate: fire)
        }
        return (scheduled + snoozed).sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
    }

    /// One identifier per snoozed occurrence and time, the same whether the
    /// snooze was added from the notification or re-queued by a reconcile.
    public static func snoozeID(occurrenceID: String, fire: Date, variant: String) -> String {
        "\(snoozePrefix)\(occurrenceID)|\(Int(fire.timeIntervalSince1970))|\(variant)"
    }

    /// Snoozes still worth keeping.
    public static func liveSnoozes(_ snoozes: [String: Date], confirmed: Set<String>, now: Date) -> [String: Date] {
        snoozes.filter { $0.value > now && !confirmed.contains($0.key) }
    }
}
