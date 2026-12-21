import Foundation

// What an entry is, as the person files it. A hormone is scheduled, logged,
// site-rotated and reminded exactly like a peptide; the kind only changes
// the words ALBERT uses for it. Entries made before kinds existed are peptides.

public enum EntryKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case peptide, hormone
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .peptide: "Peptide"
        case .hormone: "Hormone"
        }
    }

    /// Lowercase, for sentences: "Delete hormone", "Add a peptide".
    public var noun: String { rawValue }

    /// Names commonly filed as hormones. Only used to pre-select the kind
    /// while a new entry is typed; the person's own choice always wins.
    static let hormoneNames: [String] = [
        "testosterone", "test cyp", "test e", "test c", "test p", "trt",
        "hcg", "estradiol", "progesterone", "nandrolone", "dhea", "pregnenolone",
        "levothyroxine", "liothyronine", "thyroid",
    ]

    /// The kind a typed name is usually filed under.
    public static func suggested(for name: String) -> EntryKind {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !n.isEmpty else { return .peptide }
        if n == "test" { return .hormone }
        return hormoneNames.contains { n == $0 || n.hasPrefix($0 + " ") || n.hasPrefix($0) && $0.count >= 6 }
            ? .hormone : .peptide
    }
}

/// What kind of document a file is, when the person says. A certificate of
/// analysis is kept like any other file: stored as given, never interpreted.
public enum DocumentKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case coa
    public var id: String { rawValue }
    public var title: String { "Certificate of analysis" }
    public var short: String { "COA" }

    /// "COA · Lot A-1024", or "COA".
    public func label(lot: String) -> String {
        let l = lot.trimmingCharacters(in: .whitespacesAndNewlines)
        return l.isEmpty ? short : "\(short) · \(l)"
    }
}

// Pause tracking: every scheduled entry is paused from a day until the person
// resumes. It uses each plan's own pauses, so paused days are never due, never
// reminded and never counted, exactly like a single entry's pause.

public enum QuietMode {
    /// The plan with a pause starting on `day`, or nil when there is nothing
    /// to pause: no schedule, already paused, already ended.
    public static func pausing(_ plan: Plan, from day: LocalDay) -> Plan? {
        if case .asNeeded = plan.cadence { return nil }
        if let end = plan.end, end < day { return nil }
        if activePause(in: plan, on: day) != nil { return nil }
        var p = plan
        p.pauses.append(Pause(start: day))
        return p
    }

    /// The plan with its open pause ended the day before `day` (or removed,
    /// if it began on or after `day`). Nil when it has no open pause.
    public static func resuming(_ plan: Plan, on day: LocalDay) -> Plan? {
        guard let i = plan.pauses.lastIndex(where: { $0.end == nil && $0.start <= day }) else { return nil }
        var p = plan
        if p.pauses[i].start >= day { p.pauses.remove(at: i) } else { p.pauses[i].end = day.adding(days: -1) }
        return p
    }

    public static func activePause(in plan: Plan, on day: LocalDay) -> Pause? {
        plan.pauses.first { $0.start <= day && ($0.end.map { day <= $0 } ?? true) }
    }
}

// Archive: stop an entry and set it aside, keeping every dose. It pauses the
// plan from the day it is archived, so nothing after that is ever due,
// reminded or counted as not logged, and marks the plan archived so the entry
// leaves Home and Protocols' active lists. Restore resumes it from that day.

public enum EntryArchive {
    public static func archiving(_ plan: Plan, on day: LocalDay) -> Plan? {
        guard plan.archivedOn == nil else { return nil }
        var p = QuietMode.pausing(plan, from: day) ?? plan
        p.archivedOn = day
        return p
    }

    public static func restoring(_ plan: Plan, on day: LocalDay) -> Plan? {
        guard plan.archivedOn != nil else { return nil }
        var p = QuietMode.resuming(plan, on: day) ?? plan
        p.archivedOn = nil
        return p
    }
}
