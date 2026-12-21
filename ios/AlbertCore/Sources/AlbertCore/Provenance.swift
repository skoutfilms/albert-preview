import Foundation

// MARK: - Removal

/// Removing a dose takes it out of the record without destroying it. These
/// rules decide what happens when it is put back.
public enum RemovalPolicy {
    /// The scheduled dose a restored entry answers. It keeps the one it
    /// answered before, unless another entry has answered that dose since;
    /// then it comes back as an extra entry that answers nothing, and no
    /// existing entry is changed.
    public static func restoredOccurrence(_ original: String?, answered: Set<String>) -> String? {
        guard let original, !answered.contains(original) else { return nil }
        return original
    }
}

// MARK: - Record activity

/// One thing that happened to the record itself, as opposed to a dose: an
/// entry was written down, corrected, removed or put back, or a plan was saved.
public struct LedgerEntry: Equatable, Sendable, Identifiable {
    public enum Kind: String, Equatable, Sendable, CaseIterable {
        case recorded, corrected, removed, restored, planSaved
    }
    public var id: String
    public var kind: Kind
    /// When the change was made to the record (not when the dose happened).
    public var at: Date
    public var compoundName: String
    /// The dose this concerns, when it concerns one.
    public var logID: UUID?
    /// When the dose itself happened, for recorded / corrected / removed / restored.
    public var eventTime: Date?
    /// For a correction: the fields that changed ("Amount", "When"…).
    public var fields: [String]
    /// What the record is: "dose", "weigh-in", "entry".
    public var noun: String

    public init(id: String, kind: Kind, at: Date, compoundName: String, logID: UUID? = nil,
                eventTime: Date? = nil, fields: [String] = [], noun: String = "dose") {
        self.id = id; self.kind = kind; self.at = at; self.compoundName = compoundName
        self.logID = logID; self.eventTime = eventTime; self.fields = fields; self.noun = noun
    }
}

/// Counts of record activity over a period, for "since your last backup".
public struct LedgerSummary: Equatable, Sendable {
    public var recorded = 0, corrected = 0, removed = 0, restored = 0, planSaved = 0
    public var total: Int { recorded + corrected + removed + restored + planSaved }
    public init() {}

    /// "3 entries written down · 1 corrected · 1 plan saved". Empty when nothing.
    public var line: String {
        var parts: [String] = []
        func add(_ n: Int, _ one: String, _ many: String) { if n > 0 { parts.append("\(n) \(n == 1 ? one : many)") } }
        add(recorded, "entry written down", "entries written down")
        add(corrected, "correction", "corrections")
        add(removed, "removal", "removals")
        add(restored, "put back", "put back")
        add(planSaved, "plan saved", "plans saved")
        return parts.joined(separator: " · ")
    }
}

/// The record's own history, rebuilt from what is stored. Nothing is inferred:
/// every line comes from a timestamp the app wrote at the moment it happened.
public enum RecordLedger {
    public struct Dose: Sendable {
        public var id: UUID; public var compoundName: String; public var eventTime: Date; public var recordedAt: Date
        public init(id: UUID, compoundName: String, eventTime: Date, recordedAt: Date) {
            self.id = id; self.compoundName = compoundName; self.eventTime = eventTime; self.recordedAt = recordedAt
        }
    }
    public struct Correction: Sendable {
        public var id: UUID; public var logID: UUID; public var changedAt: Date; public var fields: [String]
        public init(id: UUID, logID: UUID, changedAt: Date, fields: [String]) {
            self.id = id; self.logID = logID; self.changedAt = changedAt; self.fields = fields
        }
    }
    public struct PlanSave: Sendable {
        public var id: UUID; public var compoundName: String; public var savedAt: Date
        public init(id: UUID, compoundName: String, savedAt: Date) {
            self.id = id; self.compoundName = compoundName; self.savedAt = savedAt
        }
    }

    /// Newest first. A removed dose keeps its "written down" line, so the trail
    /// reads: written down, (corrected), removed, (put back).
    public static func entries(doses: [Dose], removals: [BackupFile.Removal], corrections: [Correction],
                               plans: [PlanSave]) -> [LedgerEntry] {
        var out: [LedgerEntry] = []
        var names: [UUID: String] = [:]
        var times: [UUID: Date] = [:]
        var seenRecorded = Set<UUID>()
        for d in doses {
            names[d.id] = d.compoundName; times[d.id] = d.eventTime
            if seenRecorded.insert(d.id).inserted {
                out.append(.init(id: "r-\(d.id)", kind: .recorded, at: d.recordedAt, compoundName: d.compoundName,
                                 logID: d.id, eventTime: d.eventTime))
            }
        }
        for r in removals {
            let id = r.log.id
            if names[id] == nil { names[id] = r.compoundName; times[id] = r.log.eventTime }
            if seenRecorded.insert(id).inserted {
                out.append(.init(id: "r-\(id)", kind: .recorded, at: r.log.recordedAt, compoundName: r.compoundName,
                                 logID: id, eventTime: r.log.eventTime))
            }
            out.append(.init(id: "x-\(r.id)", kind: .removed, at: r.removedAt, compoundName: r.compoundName,
                             logID: id, eventTime: r.log.eventTime))
            if let back = r.restoredAt {
                out.append(.init(id: "b-\(r.id)", kind: .restored, at: back, compoundName: r.compoundName,
                                 logID: id, eventTime: r.log.eventTime))
            }
        }
        for c in corrections {
            // A note whose dose was erased for good has nothing left to describe.
            guard let name = names[c.logID] else { continue }
            out.append(.init(id: "c-\(c.id)", kind: .corrected, at: c.changedAt, compoundName: name,
                             logID: c.logID, eventTime: times[c.logID], fields: c.fields))
        }
        for p in plans {
            out.append(.init(id: "p-\(p.id)", kind: .planSaved, at: p.savedAt, compoundName: p.compoundName))
        }
        return out.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    /// A record other than a dose (a weigh-in, a supplement entry): written
    /// down, and removed / put back if it was. `removals` are (id, removedAt,
    /// restoredAt) for this record; a live record with none has only its
    /// "written down" line.
    public static func otherEntries(recordID: UUID, name: String, noun: String, eventTime: Date, recordedAt: Date,
                                    removals: [(id: UUID, removedAt: Date, restoredAt: Date?)]) -> [LedgerEntry] {
        var out = [LedgerEntry(id: "r-\(recordID)", kind: .recorded, at: recordedAt, compoundName: name,
                               logID: recordID, eventTime: eventTime, noun: noun)]
        for r in removals {
            out.append(.init(id: "x-\(r.id)", kind: .removed, at: r.removedAt, compoundName: name,
                             logID: recordID, eventTime: eventTime, noun: noun))
            if let back = r.restoredAt {
                out.append(.init(id: "b-\(r.id)", kind: .restored, at: back, compoundName: name,
                                 logID: recordID, eventTime: eventTime, noun: noun))
            }
        }
        return out
    }

    public static func sorted(_ entries: [LedgerEntry]) -> [LedgerEntry] {
        entries.sorted { ($0.at, $0.id) > ($1.at, $1.id) }
    }

    /// What changed in the record after `date` (strictly), e.g. since the last backup.
    public static func summary(_ entries: [LedgerEntry], after date: Date?) -> LedgerSummary {
        var s = LedgerSummary()
        for e in entries where date.map({ e.at > $0 }) ?? true {
            switch e.kind {
            case .recorded: s.recorded += 1
            case .corrected: s.corrected += 1
            case .removed: s.removed += 1
            case .restored: s.restored += 1
            case .planSaved: s.planSaved += 1
            }
        }
        return s
    }
}

// MARK: - What the record shows

/// Plain facts about one peptide's history, counted from the person's own
/// entries. Descriptive only: no judgement, comparison with any norm, or
/// suggestion. Each fact needs enough entries to be worth stating, and is
/// left out (nil / empty) otherwise rather than guessed.
public struct RecordFacts: Equatable, Sendable {
    public struct Dose: Sendable {
        public var eventTime: Date; public var amount: Decimal; public var unit: String
        public var site: String; public var isSkip: Bool
        public init(eventTime: Date, amount: Decimal, unit: String, site: String = "", isSkip: Bool = false) {
            self.eventTime = eventTime; self.amount = amount; self.unit = unit; self.site = site; self.isSkip = isSkip
        }
    }
    /// A stretch of consecutive doses at the same amount: the step-up ladder as lived.
    public struct AmountRun: Equatable, Sendable {
        public var amount: Decimal; public var unit: String
        public var first: LocalDay; public var last: LocalDay; public var count: Int
    }

    public var logged: Int
    public var skipped: Int
    public var first: LocalDay?
    public var latest: LocalDay?
    /// Oldest first. Only when the amount changed at least once.
    public var amountRuns: [AmountRun]
    /// The middle value of the days between consecutive logged doses. Needs 3 doses.
    public var medianDaysBetween: Int?
    /// The hours that hold the middle half of logged doses, as local hours
    /// 0–23 (e.g. 7...9 means "between 7 and 9 AM"). Needs 5 doses, and is
    /// left out when that spread is wider than 6 hours.
    public var usualHours: ClosedRange<Int>?
    /// Most used sites among the last `recentSiteWindow` logged doses with a site.
    public var recentSites: [(name: String, count: Int)]
    public static let recentSiteWindow = 12

    public static func == (a: RecordFacts, b: RecordFacts) -> Bool {
        a.logged == b.logged && a.skipped == b.skipped && a.first == b.first && a.latest == b.latest
            && a.amountRuns == b.amountRuns && a.medianDaysBetween == b.medianDaysBetween
            && a.usualHours == b.usualHours
            && a.recentSites.map(\.name) == b.recentSites.map(\.name) && a.recentSites.map(\.count) == b.recentSites.map(\.count)
    }

    public init(doses: [Dose], zone: TimeZone) {
        let taken = doses.filter { !$0.isSkip }.sorted { $0.eventTime < $1.eventTime }
        logged = taken.count
        skipped = doses.count - taken.count
        let days = taken.map { LocalDay($0.eventTime, in: zone) }
        first = days.first
        latest = days.last

        var runs: [AmountRun] = []
        for (dose, day) in zip(taken, days) {
            if var last = runs.last, last.amount == dose.amount, last.unit == dose.unit {
                last.last = day; last.count += 1; runs[runs.count - 1] = last
            } else {
                runs.append(AmountRun(amount: dose.amount, unit: dose.unit, first: day, last: day, count: 1))
            }
        }
        amountRuns = runs.count > 1 ? runs : []

        let distinctDays = days.reduce(into: [LocalDay]()) { if $0.last != $1 { $0.append($1) } }
        if distinctDays.count >= 3 {
            let gaps = zip(distinctDays.dropFirst(), distinctDays).map { $0.days(since: $1) }.sorted()
            medianDaysBetween = gaps[gaps.count / 2]
        } else {
            medianDaysBetween = nil
        }

        if taken.count >= 5 {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
            let hours = taken.map { cal.component(.hour, from: $0.eventTime) }.sorted()
            let lo = hours[hours.count / 4], hi = hours[(hours.count * 3 - 1) / 4]
            usualHours = hi - lo <= 6 ? lo...max(lo, hi) : nil
        } else {
            usualHours = nil
        }

        let recent = taken.filter { !$0.site.isEmpty }.suffix(Self.recentSiteWindow)
        var counts: [String: Int] = [:]
        var lastUse: [String: Date] = [:]
        for d in recent { counts[d.site, default: 0] += 1; lastUse[d.site] = d.eventTime }
        recentSites = counts.map { (name: $0.key, count: $0.value) }
            .sorted { ($0.count, lastUse[$0.name] ?? .distantPast) > ($1.count, lastUse[$1.name] ?? .distantPast) }
            .prefix(3).map { $0 }
    }
}
