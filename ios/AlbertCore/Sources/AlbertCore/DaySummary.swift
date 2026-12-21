import Foundation

// Home's one line about today, across the whole saved routine: protocols
// (peptides and hormones) and scheduled supplements, vitamins, minerals and
// medications. It counts scheduled occurrences (a morning and an evening
// entry of one item are two), keeps as-needed items out, and keeps logged,
// skipped, planned day off and not-yet-recorded apart. It says what is
// recorded; it never scores the day.

public struct DayEntry: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case protocolEntry, routineItem }
    public enum State: Equatable, Sendable {
        /// Scheduled for now or earlier today, not yet recorded.
        case pending
        /// Scheduled later today; `part` is the person's label ("Evening").
        case later(part: String)
        case logged, skipped
        /// A planned day off inside a plan. Never a gap.
        case dayOff
    }
    public var kind: Kind
    public var state: State
    public init(_ kind: Kind, _ state: State) { self.kind = kind; self.state = state }
}

public enum DaySummary {
    public struct Line: Equatable, Sendable {
        public var headline: String
        public var detail: String
        /// Anything still to record today, now or later.
        public var remaining: Int
        /// True only when every scheduled occurrence today has a record.
        public var complete: Bool
    }

    /// The state of a slot-timed occurrence: pending once its time has come,
    /// otherwise later today under its own label.
    public static func timed(minuteOfDay: Int, label: String, nowMinute: Int) -> DayEntry.State {
        minuteOfDay <= nowMinute ? .pending : .later(part: label)
    }

    public static func line(_ entries: [DayEntry], earlierNotLogged: Int = 0, nextDue: String? = nil) -> Line {
        var pending = 0, logged = 0, skipped = 0, off = 0
        var later: [String] = []
        var loggedProtocols = 0, loggedOthers = 0, openProtocols = 0
        for e in entries {
            if e.kind == .protocolEntry, e.state == .pending || { if case .later = e.state { return true }; return false }() {
                openProtocols += 1
            }
            switch e.state {
            case .pending: pending += 1
            case .later(let part): later.append(part)
            case .logged:
                logged += 1
                if e.kind == .protocolEntry { loggedProtocols += 1 } else { loggedOthers += 1 }
            case .skipped: skipped += 1
            case .dayOff: off += 1
            }
        }
        let handled = logged + skipped
        let remaining = pending + later.count

        let headline: String
        if pending > 0 {
            headline = "\(TodayStatus.spelled(remaining).capitalizedFirst) \(handled > 0 ? "left" : "due") today."
        } else if !later.isEmpty {
            headline = "Nothing due right now."
        } else if handled > 0 {
            headline = "Today's schedule recorded."
        } else {
            headline = "Nothing due today."
        }

        var parts: [String] = []
        if logged > 0 {
            // Say which part of the routine is recorded when it is only one.
            if loggedProtocols > 0 && loggedOthers == 0 && remaining > 0 {
                parts.append("\(loggedProtocols) \(loggedProtocols == 1 ? "protocol" : "protocols") logged")
            } else {
                parts.append("\(logged) logged")
            }
        }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if !later.isEmpty { parts.append(laterText(later)) }
        if off > 0 { parts.append("\(off) on a day off") }
        if earlierNotLogged > 0 {
            parts.append("\(earlierNotLogged) earlier \(earlierNotLogged == 1 ? "day" : "days") not logged")
        }
        // When the next protocol is: once none is waiting today.
        if openProtocols == 0, let nextDue { parts.append("next due \(nextDue)") }
        var detail = parts.joined(separator: " · ")
        detail = detail.capitalizedFirst
        return Line(headline: headline, detail: detail, remaining: remaining, complete: remaining == 0 && handled > 0)
    }

    /// "2 scheduled this evening", or "3 later today" across parts of the day.
    static func laterText(_ parts: [String]) -> String {
        let n = parts.count
        let labels = Set(parts.map { $0.lowercased() })
        guard labels.count == 1, let label = labels.first else { return "\(n) later today" }
        let when: String
        switch label {
        case "morning": when = "this morning"
        case "midday", "lunch": when = "at midday"
        case "afternoon": when = "this afternoon"
        case "evening": when = "this evening"
        case "bedtime", "night": when = "at bedtime"
        default: return "\(n) later today"
        }
        return "\(n) scheduled \(when)"
    }

    /// The usual part of day for a clock time, for protocols with a reminder time.
    public static func partOfDay(hour: Int) -> String {
        switch hour {
        case ..<12: "Morning"
        case ..<17: "Afternoon"
        case ..<21: "Evening"
        default: "Bedtime"
        }
    }
}

// Units as people type them ("Mg", "Units", "Pill") shown in one spelling.
// Display only: the stored text is never rewritten, and nothing is converted.
// Syringe units are their own unit, never mass; turning one into the other
// would need a concentration the person enters and reviews (VialMath).
public enum UnitText {
    static let canonical: [String: String] = [
        "mg": "mg", "mcg": "mcg", "µg": "mcg", "ug": "mcg", "g": "g", "kg": "kg",
        "iu": "IU", "ml": "mL", "l": "L",
        "unit": "unit", "units": "units", "u": "units",
        "pill": "pill", "pills": "pills", "capsule": "capsule", "capsules": "capsules",
        "cap": "capsule", "caps": "capsules", "tablet": "tablet", "tablets": "tablets",
        "tab": "tablet", "tabs": "tablets", "softgel": "softgel", "softgels": "softgels",
        "drop": "drop", "drops": "drops", "scoop": "scoop", "scoops": "scoops",
        "packet": "packet", "packets": "packets", "spray": "spray", "sprays": "sprays",
        "gummy": "gummy", "gummies": "gummies", "click": "click", "clicks": "clicks",
    ]

    public static func display(_ unit: String) -> String {
        let t = unit.trimmingCharacters(in: .whitespaces)
        return canonical[t.lowercased()] ?? t
    }

    /// True for the units an insulin-style syringe is marked in.
    public static func isSyringeUnit(_ unit: String) -> Bool {
        ["unit", "units", "u"].contains(unit.trimmingCharacters(in: .whitespaces).lowercased())
    }
}
