import Foundation

// A record packet: the person's confirmed record for a period, arranged to
// hand to a clinician or keep. Facts only — every value with its date and
// where it came from. No ranges, flags, verdicts or summaries of meaning.
// Files themselves are never included, and a value read from a file is in
// the record only once the person confirmed it.

public enum PacketCategory: String, CaseIterable, Sendable, Identifiable {
    case doses, sites, body, bloodPressure, labs, supplements, notes
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .doses: "Doses & protocols"
        case .sites: "Injection sites"
        case .body: "Weight & body composition"
        case .bloodPressure: "Blood pressure & vitals"
        case .labs: "Lab values"
        case .supplements: "Supplements & medications"
        case .notes: "Check-in notes"
        }
    }

    var kinds: Set<RecordKind> {
        switch self {
        case .doses: [.dose, .skip]
        case .sites: [.dose]
        case .body: [.weight, .measurement]
        case .bloodPressure: [.vital]
        case .labs: [.lab]
        case .supplements: [.supplement]
        case .notes: [.checkIn]
        }
    }

    /// The everyday default: what a clinician most often asks to see.
    public static let defaults: Set<PacketCategory> = [.doses, .body, .bloodPressure, .labs]
}

public enum PacketPeriod: String, CaseIterable, Sendable, Identifiable {
    case days30, days90, days180, yearToDate, all, custom
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .days30: "Last 30 days"
        case .days90: "Last 90 days"
        case .days180: "Last 180 days"
        case .yearToDate: "Year to date"
        case .all: "Everything"
        case .custom: "Custom dates"
        }
    }

    /// First and last day included; nil `from` means from the beginning.
    public func range(today: LocalDay, custom: (LocalDay, LocalDay)? = nil) -> (from: LocalDay?, through: LocalDay) {
        switch self {
        case .days30: (today.adding(days: -29), today)
        case .days90: (today.adding(days: -89), today)
        case .days180: (today.adding(days: -179), today)
        case .yearToDate: (LocalDay(today.year, 1, 1), today)
        case .all: (nil, today)
        case .custom: custom.map { (min($0.0, $0.1), max($0.0, $0.1)) } ?? (today.adding(days: -89), today)
        }
    }
}

public struct PacketRow: Equatable, Sendable, Identifiable {
    /// The source of anything entered in the app itself.
    public static let loggedHere = "Logged in ALBERT"
    public var id: String
    public var date: Date?
    public var name: String
    public var value: String
    public var source: String
}

public struct PacketGroup: Equatable, Sendable, Identifiable {
    /// "Collected Oct 20, 2026 · Sample October labs"; "" when the section has one group.
    public var heading: String
    public var rows: [PacketRow]
    public var id: String { heading + (rows.first?.id ?? "") }
}

public struct PacketSection: Equatable, Sendable, Identifiable {
    public var category: PacketCategory
    public var groups: [PacketGroup]
    /// A plain line under the heading: "Showing the 20 most recent of 64 weigh-ins."
    public var note: String?
    public var id: String { category.rawValue }
    public var title: String { category.title }
    public var isEmpty: Bool { groups.allSatisfy(\.rows.isEmpty) }
    public var rowCount: Int { groups.reduce(0) { $0 + $1.rows.count } }
}

public struct RecordPacket: Equatable, Sendable {
    public var periodText: String
    public var sections: [PacketSection]
    /// "18 doses · 2 lab panels · 6 weigh-ins".
    public var counts: [String]

    public static let footer = "Prepared from my personal record in ALBERT. Values are as recorded or as printed on the source document; ALBERT does not interpret them. Entries without a named source were logged in the app."
}

public enum PacketBuilder {
    /// Weigh-ins beyond this many are summarised by count, newest kept.
    public static let weighInLimit = 20

    public static func build(_ all: [RecordItem], period: PacketPeriod, custom: (LocalDay, LocalDay)? = nil,
                             categories: Set<PacketCategory>, today: LocalDay, zone: TimeZone) -> RecordPacket {
        let (from, through) = period.range(today: today, custom: custom)
        let items = all.filter { item in
            guard item.kind != .document else { return false }
            let day = LocalDay(item.date, in: zone)
            return (from.map { day >= $0 } ?? true) && day <= through
        }
        var sections: [PacketSection] = []
        for c in PacketCategory.allCases where categories.contains(c) {
            let mine = items.filter { c.kinds.contains($0.kind) }
            sections.append(section(c, mine, zone: zone))
        }
        return RecordPacket(periodText: periodText(from: from, through: through, all: items, zone: zone),
                            sections: sections, counts: counts(items, categories: categories))
    }

    /// How much each category would hold, for the selection screen.
    public static func preview(_ all: [RecordItem], period: PacketPeriod, custom: (LocalDay, LocalDay)? = nil,
                               today: LocalDay, zone: TimeZone) -> [PacketCategory: String] {
        let packet = build(all, period: period, custom: custom, categories: Set(PacketCategory.allCases), today: today, zone: zone)
        var out: [PacketCategory: String] = [:]
        for s in packet.sections { out[s.category] = summary(s) }
        return out
    }

    // MARK: Sections

    static func section(_ c: PacketCategory, _ items: [RecordItem], zone: TimeZone) -> PacketSection {
        let newestFirst = items.sorted { $0.date > $1.date }
        switch c {
        case .doses:
            // One line per entry: count, first and last day, the most recent amount.
            let byName = Dictionary(grouping: newestFirst, by: \.title)
            let rows = byName.keys.sorted().map { name -> PacketRow in
                let all = byName[name]!
                let doses = all.filter { $0.kind == .dose }
                let skips = all.count - doses.count
                let latest = doses.first.map { amount($0) } ?? "—"
                var value = "\(plural(doses.count, "dose", "doses"))"
                if let first = doses.last, let last = doses.first {
                    value += ", \(span(first.date, last.date, zone))"
                }
                if skips > 0 { value += " · \(plural(skips, "skip", "skips"))" }
                return PacketRow(id: "dose-\(name)", date: nil, name: name,
                                 value: doses.isEmpty ? value : "\(latest) most recently · \(value)",
                                 source: "Logged in ALBERT")
            }
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: rows)])
        case .sites:
            let byName = Dictionary(grouping: newestFirst.filter { $0.kind == .dose }, by: \.title)
            let rows = byName.keys.sorted().compactMap { name -> PacketRow? in
                var tally: [String: Int] = [:]
                for d in byName[name]! { if let s = site(d) { tally[s, default: 0] += 1 } }
                guard !tally.isEmpty else { return nil }
                let text = tally.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
                    .map { "\($0.key) ×\($0.value)" }.joined(separator: ", ")
                return PacketRow(id: "site-\(name)", date: nil, name: name, value: text, source: "Logged in ALBERT")
            }
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: rows)])
        case .body:
            let weights = newestFirst.filter { $0.kind == .weight }
            let shown = Array(weights.prefix(weighInLimit))
            let others = newestFirst.filter { $0.kind != .weight }
            let rows = (shown + others).sorted { $0.date > $1.date }.map { row($0, zone: zone) }
            let note = weights.count > weighInLimit
                ? "Showing the \(weighInLimit) most recent of \(weights.count) weigh-ins in this period." : nil
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: rows)], note: note)
        case .bloodPressure:
            let rows = RecordGrouping.readings(newestFirst).map { row($0, zone: zone) }
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: rows)])
        case .labs:
            // One group per collection: the same day and the same source.
            var order: [String] = []
            var groups: [String: [RecordItem]] = [:]
            for item in newestFirst {
                let key = "Collected \(day(item.date, zone))" + (source(item).map { " · \($0)" } ?? "")
                if groups[key] == nil { order.append(key) }
                groups[key, default: []].append(item)
            }
            return PacketSection(category: c, groups: order.map { key in
                PacketGroup(heading: key, rows: groups[key]!.sorted { $0.title < $1.title }.map {
                    PacketRow(id: $0.id, date: $0.date, name: $0.title, value: value($0), source: source($0) ?? "Entered in ALBERT")
                })
            })
        case .supplements:
            let byName = Dictionary(grouping: newestFirst, by: \.title)
            let rows = byName.keys.sorted().map { name -> PacketRow in
                let all = byName[name]!
                let amount = all.first?.detail ?? ""
                return PacketRow(id: "supp-\(name)", date: nil, name: name,
                                 value: "\(plural(all.count, "time", "times")) logged, most recently \(amount == "Logged" ? "" : amount + " on ")\(day(all.first!.date, zone))",
                                 source: "Logged in ALBERT")
            }
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: rows)])
        case .notes:
            return PacketSection(category: c, groups: [PacketGroup(heading: "", rows: newestFirst.map {
                PacketRow(id: $0.id, date: $0.date, name: "Check-in", value: $0.detail, source: "Logged in ALBERT")
            })])
        }
    }

    static func row(_ item: RecordItem, zone: TimeZone) -> PacketRow {
        PacketRow(id: item.id, date: item.date, name: item.title, value: value(item),
                  source: source(item) ?? "Logged in ALBERT")
    }

    /// The value as recorded: "640 ng/dL", "126/78 mmHg · pulse 71 bpm".
    static func value(_ item: RecordItem) -> String {
        if let m = item.measure { return m.display }
        let parts = item.detail.components(separatedBy: " · ")
        // A grouped blood pressure keeps its pulse with it.
        if parts.count > 1, parts[1].hasPrefix("pulse ") { return parts[0] + " · " + parts[1] }
        return parts.first ?? item.detail
    }

    /// Where it came from: the document or lab, or "entered by hand"; nil when logged in the app.
    static func source(_ item: RecordItem) -> String? {
        let parts = item.detail.components(separatedBy: " · ").dropFirst().filter { !$0.hasPrefix("pulse ") }
        guard let s = parts.first(where: { !$0.isEmpty }) else { return nil }
        return s == "entered by hand" ? "Entered by hand" : s.prefix(1).uppercased() + s.dropFirst()
    }

    static func amount(_ dose: RecordItem) -> String { dose.detail.components(separatedBy: " · ").first ?? dose.detail }
    static func site(_ dose: RecordItem) -> String? {
        let parts = dose.detail.components(separatedBy: " · ")
        guard parts.count > 1, parts[1] != "site not recorded" else { return nil }
        return parts[1]
    }

    // MARK: Words

    static func day(_ d: Date, _ zone: TimeZone) -> String {
        d.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
    }

    /// "Aug 30 – Nov 22, 2026"; the year once when both days share it.
    static func span(_ a: Date, _ b: Date, _ zone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone
        if cal.component(.year, from: a) == cal.component(.year, from: b) {
            let short = Date.FormatStyle(timeZone: zone).month(.abbreviated).day()
            return "\(a.formatted(short)) – \(day(b, zone))"
        }
        return "\(day(a, zone)) – \(day(b, zone))"
    }

    static func plural(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

    static func periodText(from: LocalDay?, through: LocalDay, all: [RecordItem], zone: TimeZone) -> String {
        let end = through.date(hour: 12, minute: 0, in: zone).map { day($0, zone) } ?? ""
        if let from, let start = from.date(hour: 12, minute: 0, in: zone) { return "\(day(start, zone)) – \(end)" }
        if let first = all.map(\.date).min() { return "\(day(first, zone)) – \(end)" }
        return "Through \(end)"
    }

    static func summary(_ s: PacketSection) -> String {
        guard !s.isEmpty else { return "Nothing confirmed in this period" }
        switch s.category {
        case .doses: return plural(s.rowCount, "entry", "entries")
        case .sites: return plural(s.rowCount, "entry", "entries") + " with sites"
        case .labs: return plural(s.rowCount, "value", "values") + " from " + plural(s.groups.count, "collection", "collections")
        case .bloodPressure: return plural(s.rowCount, "reading", "readings")
        case .body: return plural(s.rowCount, "reading", "readings")
        case .supplements: return plural(s.rowCount, "item", "items")
        case .notes: return plural(s.rowCount, "note", "notes")
        }
    }

    static func counts(_ items: [RecordItem], categories: Set<PacketCategory>) -> [String] {
        var out: [String] = []
        let n = { (k: RecordKind) in items.filter { $0.kind == k }.count }
        if categories.contains(.doses), n(.dose) > 0 { out.append(plural(n(.dose), "dose", "doses")) }
        if categories.contains(.labs), n(.lab) > 0 { out.append(plural(n(.lab), "lab value", "lab values")) }
        if categories.contains(.body) {
            if n(.weight) > 0 { out.append(plural(n(.weight), "weigh-in", "weigh-ins")) }
            if n(.measurement) > 0 { out.append(plural(n(.measurement), "body measurement", "body measurements")) }
        }
        if categories.contains(.bloodPressure), n(.vital) > 0 {
            let readings = RecordGrouping.readings(items.filter { $0.kind == .vital }).count
            out.append(plural(readings, "vital reading", "vital readings"))
        }
        return out
    }
}
