import Foundation

// One record: every fact the person has, as a single normalised stream, so it
// can be read, searched and checked as a whole. The query language is
// deterministic and shows how it understood the question; it retrieves the
// person's own records and never interprets, advises or infers causes.

public enum RecordKind: String, CaseIterable, Sendable, Identifiable {
    case dose, skip, weight, measurement, lab, vital, supplement, checkIn, document
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .dose: "Doses"
        case .skip: "Skips"
        case .weight: "Weigh-ins"
        case .measurement: "Body measurements"
        case .lab: "Lab values"
        case .vital: "Vitals"
        case .supplement: "Supplements & medications"
        case .checkIn: "Check-ins"
        case .document: "Documents"
        }
    }

    /// "1 dose", "3 doses", "1 body measurement", "2 supplement entries".
    public func count(_ n: Int) -> String {
        let (one, many): (String, String) = switch self {
        case .dose: ("dose", "doses")
        case .skip: ("skip", "skips")
        case .weight: ("weigh-in", "weigh-ins")
        case .measurement: ("body measurement", "body measurements")
        case .lab: ("lab value", "lab values")
        case .vital: ("vital reading", "vital readings")
        case .supplement: ("supplement entry", "supplement entries")
        case .checkIn: ("check-in", "check-ins")
        case .document: ("document", "documents")
        }
        return "\(n.formatted()) \(n == 1 ? one : many)"
    }
}

/// Where a fact came from, or what happened to it since.
public enum RecordSource: String, CaseIterable, Sendable, Hashable {
    /// Read from an attached document and confirmed by the person.
    case fromDocument
    /// Changed after it was first recorded.
    case corrected
    /// Entered after the day it happened.
    case backdated
    public var title: String {
        switch self {
        case .fromDocument: "From a document"
        case .corrected: "Corrected"
        case .backdated: "Entered later"
        }
    }
}

/// A number the record holds, so values of the same thing can be set side by
/// side. Comparison is arithmetic on the person's own confirmed numbers.
public struct RecordMeasure: Equatable, Sendable {
    /// "<0.1 ng/mL", "512 ng/dL".
    public var display: String {
        LabValueText.display(value: NSDecimalNumber(decimal: value).stringValue, comparator: comparator, unit: unit)
    }
    /// What is measured: a lab marker ID, "weight", or a body-composition kind.
    public var key: String
    /// "Total testosterone", "Weight".
    public var name: String
    public var value: Decimal
    public var unit: String
    /// "<", ">", "≤", "≥" for a reported limit; otherwise "".
    public var comparator: String
    public init(key: String, name: String, value: Decimal, unit: String, comparator: String = "") {
        self.key = key; self.name = name; self.value = value; self.unit = unit; self.comparator = comparator
    }
}

public struct RecordItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: RecordKind
    public var date: Date
    /// "Sample Peptide 2" / "Weight" / "Vitamin D3" / "Lab panel".
    public var title: String
    /// "250 mcg · Left thigh".
    public var detail: String
    /// Extra words the item can be found by: site, unit, file name, note.
    public var keywords: [String]
    public var sources: Set<RecordSource>
    /// The number, for weigh-ins, body measurements and lab values.
    public var measure: RecordMeasure?

    public init(id: String, kind: RecordKind, date: Date, title: String, detail: String,
                keywords: [String] = [], sources: Set<RecordSource> = [], measure: RecordMeasure? = nil) {
        self.id = id; self.kind = kind; self.date = date; self.title = title; self.detail = detail
        self.keywords = keywords; self.sources = sources; self.measure = measure
    }

    var searchText: String { ([title, detail] + keywords).joined(separator: " ").lowercased() }
}

/// What kind of answer a question asks for. Every intent is answered with
/// real records; the count or "most recent" is a fact about them.
public enum RecordIntent: Equatable, Sendable {
    case list
    /// "when did I last…", "latest", "most recent"
    case latest
    /// "first…", "earliest", "when did I start"
    case earliest
    /// "how many…"
    case count
    /// "difference in…", "compare…": the first and last value of each thing measured.
    case compare
    /// "summarize…", "everything I logged…": counts of what the period holds.
    case summary
}

/// One subject of a question: "retatrutide doses" or "testosterone". A
/// question with several ("retatrutide doses and testosterone") matches a
/// record that fits any one of them.
public struct RecordClause: Equatable, Sendable {
    public var kinds: Set<RecordKind> = []
    public var terms: [String] = []
    public init(kinds: Set<RecordKind> = [], terms: [String] = []) { self.kinds = kinds; self.terms = terms }
    public var isEmpty: Bool { kinds.isEmpty && terms.isEmpty }
    func matches(_ item: RecordItem) -> Bool {
        if !kinds.isEmpty && !kinds.contains(item.kind) { return false }
        let text = item.searchText
        return terms.allSatisfy { PeptideNames.matches($0, in: text) }
    }
    var chips: [String] {
        kinds.sorted { $0.rawValue < $1.rawValue }.map(\.title)
            + terms.map { t in PeptideNames.meaning(of: t).map { "“\(t)” = \($0)" } ?? "“\(t)”" }
    }
}

/// A period that starts from something in the record: "in the 30 days after
/// I started retatrutide". It is resolved against the record before searching.
public struct RecordAnchor: Equatable, Sendable {
    public enum Direction: String, Sendable { case after, before }
    public var subject: [String]
    public var direction: Direction
    /// Days in the window; nil means "until today" (after) or "all before".
    public var days: Int?
}

/// A question about the record, parsed into filters the person can see.
public struct RecordQuery: Equatable, Sendable {
    public var intent: RecordIntent = .list
    public var kinds: Set<RecordKind> = []
    public var sources: Set<RecordSource> = []
    public var from: LocalDay?
    public var through: LocalDay?
    /// Every term must appear in the item (title, detail or keywords).
    public var terms: [String] = []
    /// A human label for the date filter, e.g. "July 2026".
    public var periodLabel: String?
    /// "last three…": only the newest N results.
    public var limit: Int?
    /// Further subjects joined by "and" / "or": a record may match any one.
    public var alternatives: [RecordClause] = []
    /// Words set aside because no record contains them ("trends" in a
    /// spoken question). Shown, so the person sees what was ignored.
    public var ignored: [String] = []
    /// A period measured from something in the record; see `resolved(in:today:zone:)`.
    public var anchor: RecordAnchor?
    /// The question also asked for a judgment or advice ("is it normal?",
    /// "should I…?"). ALBERT says it doesn't answer that, and shows only
    /// what the record holds.
    public var asksForJudgment = false
    /// The person answered "Did you mean…?": only entries with this name.
    public var entry: String?

    public init() {}

    public var isEmpty: Bool {
        kinds.isEmpty && sources.isEmpty && from == nil && through == nil && terms.isEmpty && limit == nil
            && alternatives.isEmpty && anchor == nil
    }

    /// How ALBERT read the question, as chips: "Doses", "Corrected", "July 2026", "“thigh”".
    /// Subjects joined by "or" appear with an "or" chip between them.
    public var explanation: [String] {
        let subjects = ([RecordClause(kinds: kinds, terms: terms)] + alternatives).filter { !$0.isEmpty }
        var chips: [String] = []
        for (i, c) in subjects.enumerated() {
            if i > 0 { chips.append("or") }
            chips += c.chips
        }
        return sources.sorted { $0.rawValue < $1.rawValue }.map(\.title)
            + (periodLabel.map { [$0] } ?? [])
            + chips
            + (limit.map { ["Newest \($0)"] } ?? [])
            + ignored.map { "Ignored “\($0)”" }
            + (entry.map { ["Only “\($0)”"] } ?? [])
    }

    /// "Did you mean…?": when a peptide nickname in the question fits more
    /// than one of the person's own entries ("wolverine" → a Wolverine entry,
    /// BPC-157 and TB-500; "copper" → GHK-Cu and a copper supplement), their
    /// names, so the person can pick one. Nil when there is nothing to ask.
    public func choices(_ results: [RecordItem]) -> [String]? {
        guard entry == nil else { return nil }
        let named = (terms + alternatives.flatMap(\.terms)).filter { PeptideNames.entry(for: $0) != nil }
        guard !named.isEmpty else { return nil }
        var seen: [String: String] = [:]
        for item in results where [.dose, .skip, .supplement].contains(item.kind) {
            seen[item.title.lowercased()] = seen[item.title.lowercased()] ?? item.title
        }
        let names = seen.values.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return names.count > 1 ? names : nil
    }

    public func matches(_ item: RecordItem, zone: TimeZone) -> Bool {
        if !sources.isSubset(of: item.sources) { return false }
        if let entry, item.title.caseInsensitiveCompare(entry) != .orderedSame { return false }
        let day = LocalDay(item.date, in: zone)
        if let from, day < from { return false }
        if let through, day > through { return false }
        if RecordClause(kinds: kinds, terms: terms).matches(item) { return true }
        return alternatives.contains { $0.matches(item) }
    }

    /// When nothing matches, words that appear in no record at all are set
    /// aside (and listed in `ignored`), so a spoken filler word can't empty
    /// the answer. Words that do appear somewhere are kept. Returns nil when
    /// setting words aside changes nothing or still finds nothing.
    public func settingAsideUnknownWords(_ items: [RecordItem], zone: TimeZone) -> RecordQuery? {
        let texts = items.map(\.searchText)
        func known(_ t: String) -> Bool { texts.contains { PeptideNames.matches(t, in: $0) } }
        var q = self
        let unknown = (terms + alternatives.flatMap(\.terms)).filter { !known($0) }
        guard !unknown.isEmpty else { return nil }
        q.terms.removeAll { unknown.contains($0) }
        for i in q.alternatives.indices { q.alternatives[i].terms.removeAll { unknown.contains($0) } }
        q.alternatives.removeAll { $0.isEmpty }
        q.ignored = Array(Set(unknown)).sorted()
        // Never widen to everything: something specific must remain.
        guard !(q.kinds.isEmpty && q.terms.isEmpty && q.alternatives.isEmpty && q.from == nil && q.sources.isEmpty) else { return nil }
        return q.run(items, zone: zone).isEmpty ? nil : q
    }

    /// Turns an anchored period into dates from the record itself: the first
    /// record of the subject (a dose or supplement entry if there is one).
    /// When the record has none, the period matches nothing and says why.
    public func resolved(in items: [RecordItem], today: LocalDay, zone: TimeZone) -> RecordQuery {
        guard let a = anchor else { return self }
        var q = self
        let matching = items.filter { i in a.subject.allSatisfy { PeptideNames.matches($0, in: i.searchText) } }
        let started = matching.filter { [.dose, .supplement].contains($0.kind) }
        let name = "“\(a.subject.joined(separator: " "))”"
        guard let first = (started.isEmpty ? matching : started).min(by: { $0.date < $1.date }) else {
            q.from = today.adding(days: 1); q.through = today
            q.periodLabel = "No \(name) on record"
            return q
        }
        let day = LocalDay(first.date, in: zone)
        let when = first.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
        switch a.direction {
        case .after:
            q.from = day
            q.through = a.days.map { min(day.adding(days: $0 - 1), today) } ?? today
            q.periodLabel = a.days.map { "\($0) days from \(when) (first \(name))" } ?? "Since \(when) (first \(name))"
        case .before:
            q.through = day.adding(days: -1)
            q.from = a.days.map { day.adding(days: -$0) }
            q.periodLabel = a.days.map { "\($0) days before \(when) (first \(name))" } ?? "Before \(when) (first \(name))"
        }
        q.anchor = nil
        return q
    }

    /// "12 doses · 3 weigh-ins · 2 lab values": what a period holds, by kind,
    /// largest first. Facts only.
    public func summary(_ results: [RecordItem]) -> [(kind: RecordKind, count: Int, titles: [(String, Int)])] {
        let byKind = Dictionary(grouping: results, by: \.kind)
        return byKind.map { kind, items in
            let titles = Dictionary(grouping: items, by: \.title).map { ($0.key, $0.value.count) }
                .sorted { ($0.1, $1.0) > ($1.1, $0.0) }
            return (kind, items.count, titles)
        }
        .sorted { ($0.count, $1.kind.rawValue) > ($1.count, $0.kind.rawValue) }
    }

    /// Matches, best first: when there are search words, records whose title
    /// matches rank above ones that only match in detail or keywords; then by
    /// date (newest first, or oldest first for "first…" questions).
    public func run(_ items: [RecordItem], zone: TimeZone) -> [RecordItem] {
        let found = items.filter { matches($0, zone: zone) }
        // Scored once per distinct title, not once per comparison: a long
        // record has thousands of doses and a handful of names.
        var titleScores: [String: Int] = [:]
        func score(_ i: RecordItem) -> Int {
            guard !terms.isEmpty, alternatives.isEmpty else { return 0 }
            if let known = titleScores[i.title] { return known }
            let t = i.title.lowercased()
            let s = terms.allSatisfy { PeptideNames.matches($0, in: t) } ? 2 : (terms.contains { PeptideNames.matches($0, in: t) } ? 1 : 0)
            titleScores[i.title] = s
            return s
        }
        let oldestFirst = intent == .earliest
        // Title relevance only reorders within equal dates' neighbours when it
        // is decisive; otherwise the record reads chronologically.
        let scored = found.map { ($0, score($0)) }
        let sorted = scored.sorted { a, b in
            if a.1 != b.1 { return a.1 > b.1 }
            return oldestFirst ? a.0.date < b.0.date : a.0.date > b.0.date
        }.map(\.0)
        guard let limit else { return sorted }
        // "Last three": the newest, whatever the title relevance.
        return Array(found.sorted { $0.date > $1.date }.prefix(limit))
    }

    /// For "compare" questions: for each thing measured in the results, its
    /// first and last value. A difference is given only when it is plain
    /// arithmetic: same unit, and neither value is a reported limit.
    public func comparisons(_ results: [RecordItem]) -> [RecordComparison] {
        var groups: [String: [RecordItem]] = [:]
        var order: [String] = []
        for item in results.sorted(by: { $0.date < $1.date }) {
            guard let m = item.measure else { continue }
            if groups[m.key] == nil { order.append(m.key) }
            groups[m.key, default: []].append(item)
        }
        return order.compactMap { key in
            guard let items = groups[key], let first = items.first, let last = items.last,
                  let name = last.measure?.name else { return nil }
            return RecordComparison(name: name, first: first, last: last, count: items.count)
        }
    }

    /// For "latest" / "earliest" about measured values: one record per thing
    /// measured, so "my current testosterone" answers total and free
    /// together. Records without a number answer with the single record.
    public func answers(_ results: [RecordItem]) -> [RecordItem] {
        guard intent == .latest || intent == .earliest else { return [] }
        let measured = results.filter { $0.measure != nil }
        guard !measured.isEmpty else { return answer(results).map { [$0] } ?? [] }
        var order: [String] = []
        var pick: [String: RecordItem] = [:]
        for item in measured.sorted(by: { $0.date > $1.date }) {
            let key = item.measure!.key
            if pick[key] == nil { order.append(key) }
            if let current = pick[key] {
                let better = intent == .latest ? item.date > current.date : item.date < current.date
                if better { pick[key] = item }
            } else {
                pick[key] = item
            }
        }
        return order.compactMap { pick[$0] }
    }

    /// The record the question points at, for "latest" and "earliest".
    public func answer(_ results: [RecordItem]) -> RecordItem? {
        switch intent {
        case .latest: results.max { $0.date < $1.date }
        case .earliest: results.min { $0.date < $1.date }
        default: nil
        }
    }

    /// For zero results: what each filter would give if it were dropped, so
    /// the person can widen the search with one tap. Only non-empty options.
    public func relaxations(_ items: [RecordItem], zone: TimeZone) -> [(dropped: String, query: RecordQuery, count: Int)] {
        var out: [(String, RecordQuery, Int)] = []
        func tryDrop(_ label: String, _ change: (inout RecordQuery) -> Void) {
            var q = self; change(&q)
            let n = q.run(items, zone: zone).count
            if n > 0 { out.append((label, q, n)) }
        }
        if let label = periodLabel { tryDrop(label) { $0.from = nil; $0.through = nil; $0.periodLabel = nil } }
        for k in kinds.sorted(by: { $0.rawValue < $1.rawValue }) { tryDrop(k.title) { $0.kinds.remove(k) } }
        for s in sources.sorted(by: { $0.rawValue < $1.rawValue }) { tryDrop(s.title) { $0.sources.remove(s) } }
        for t in terms { tryDrop("“\(t)”") { $0.terms.removeAll { $0 == t } } }
        if !alternatives.isEmpty { tryDrop("the other subjects") { $0.alternatives = [] } }
        return out
    }

    // MARK: Parsing

    static let numberWords = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
                              "eight": 8, "nine": 9, "ten": 10, "twelve": 12]
    static let comparePhrases = ["how much has", "how much have", "how has", "how have", "how did",
                                 "what's the difference in", "what is the difference in", "difference in",
                                 "difference between", "the difference", "difference", "compare", "compared",
                                 "comparison", "change in", "versus", "vs",
                                 // A trend is the first and last value over the period, said plainly.
                                 "trending", "trends", "trend", "over time", "progression", "progress"]
    /// Test names a question may use, longest first, so "free testosterone"
    /// and "vitamin d" are read as one name, not as words or a kind.
    static let labPhrases: [String] = Array(Set(LabCatalog.markers.flatMap(\.searchPhrases)
        .filter { $0.contains(" ") })).sorted { $0.count > $1.count }

    static let kindWords: [(String, RecordKind)] = [
        ("doses", .dose), ("dose", .dose), ("injections", .dose), ("injection", .dose), ("shots", .dose), ("shot", .dose),
        ("injected", .dose), ("inject", .dose),
        ("skipped", .skip), ("skips", .skip), ("skip", .skip), ("skipping", .skip),
        // "How long have I been off it": the skips recorded for it.
        ("been off of", .skip), ("been off", .skip),
        ("weigh-ins", .weight), ("weigh-in", .weight), ("weighins", .weight), ("weight", .weight), ("weights", .weight), ("weighed", .weight),
        ("body fat", .measurement), ("muscle", .measurement), ("measurements", .measurement), ("measurement", .measurement), ("body composition", .measurement),
        ("supplements", .supplement), ("supplement", .supplement), ("vitamins", .supplement), ("vitamin", .supplement),
        ("medications", .supplement), ("medication", .supplement), ("meds", .supplement),
        ("check-ins", .checkIn), ("check-in", .checkIn), ("checkins", .checkIn), ("checkin", .checkIn), ("feeling", .checkIn), ("mood", .checkIn),
        ("documents", .document), ("document", .document), ("files", .document), ("file", .document),
        ("pdfs", .document), ("pdf", .document), ("scans", .document), ("photos", .document),
        ("vitals", .vital), ("vital signs", .vital),
        ("lab values", .lab), ("lab value", .lab), ("lab results", .lab), ("lab result", .lab), ("bloodwork", .lab),
        ("blood work", .lab), ("blood tests", .lab), ("blood test", .lab), ("blood panel", .lab),
        // "labs" may mean the values or the reports themselves: both.
        ("labs", .lab), ("labs", .document), ("lab", .lab), ("lab", .document),
    ]
    static let sourceWords: [(String, RecordSource)] = [
        ("from documents", .fromDocument), ("from a document", .fromDocument), ("from document", .fromDocument),
        ("from scans", .fromDocument), ("from a scan", .fromDocument), ("extracted", .fromDocument),
        ("corrected", .corrected), ("corrections", .corrected), ("edited", .corrected), ("changed", .corrected),
        ("backdated", .backdated), ("entered later", .backdated), ("logged late", .backdated),
    ]
    static let stopwords: Set<String> = ["the", "a", "an", "my", "in", "on", "of", "for", "at", "when", "did", "i", "was",
                                        "were", "what", "show", "me", "all", "and", "with", "time", "last", "from", "to",
                                        "during", "since", "any", "every", "is", "where", "how", "many", "much", "?",
                                        "use", "used", "using", "take", "took", "taken", "have", "had", "do", "does", "list", "find",
                                        "results", "result", "confirmed", "level", "levels", "value", "values", "between",
                                        "and", "it", "its", "it's", "s", "whats", "what's", "level?", "number", "numbers", "reading", "readings",
                                        "logged", "log", "entered", "recorded", "everything", "anything", "something", "across",
                                        "over", "about", "give", "tell", "please", "can", "you", "are", "be", "been", "has",
                                        "summarize", "summary", "overview", "there", "any?", "got", "get", "see", "more", "less", "about?",
                                        // Talking to ALBERT by name: "Hey Albert, …".
                                        "hey", "hi", "hello", "ok", "okay", "albert", "albert's",
                                        // "How many days…": the count is of records, not a word to find.
                                        "days", "day", "times", "long"]
    /// Questions ALBERT never answers: whether a value is good or normal, and
    /// what to do. Matched as phrases, so a check-in's own "energy low" is
    /// still searchable.
    static let judgmentPatterns: [(String, String)] = [
        // "is my testosterone normal" → "testosterone": keep the subject, drop the verdict.
        (#" (?:is|are|was|were|has|have) (?:my |this |that |it |these |those )?((?:(?!too |very |been )[a-z0-9\-]+ ){0,3})(?:been |too |very )?(?:normal|abnormal|good|bad|ok|okay|fine|healthy|unhealthy|high|low|safe|dangerous|optimal|elevated|improved|improving|better|worse)(?= )"#, " $1"),
        (#" (?:too|very|dangerously) (?:high|low)(?= )"#, " "),
        (#" (?:the )?(?:normal|optimal|healthy|reference|target) (?:range|level|levels|value|values)(?: for| of)?(?= )"#, " "),
        (#" (?:in|out of) range(?= )"#, " "),
        (#" (?:what )?should i(?: (?:raise|lower|increase|decrease|change|stop|start|take|keep|adjust|up|cut|do|be|worry))?(?= )"#, " "),
        (#" what does ((?:[a-z0-9\-]+ ){0,4})mean(?= )"#, " $1"),
        (#" (?:do you |would you |can you )?recommend(?= )"#, " "),
        (#" (?:how (?:do|can|should) i|help me) (?:raise|lower|increase|decrease|boost|reduce|improve|fix)(?= )"#, " "),
        (#" (?:improved|improving|getting better|getting worse|worse|better)(?= )"#, " "),
    ]

    /// Words that join subjects: "testosterone and estradiol", "doses or weigh-ins".
    static let joiners: Set<String> = ["and", "or", "plus", "&", "vs", "versus"]
    static let summaryPhrases = ["summarize", "summarise", "summary of", "summary", "overview of", "overview",
                                 "everything i logged", "everything"]
    static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                         "september", "october", "november", "december"]

    /// Parses plain language into filters. Phrases are consumed longest
    /// first; whatever is left (minus filler words) must match the record.
    public static func parse(_ raw: String, today: LocalDay) -> RecordQuery {
        var q = RecordQuery()
        var text = " " + raw.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "?", with: " ")
            .replacingOccurrences(of: ",", with: " ") + " "
        // "the last 10 days", "last 2 weeks": a period, not "the last one".
        // Read as "past N days" before "last" is taken to mean the latest.
        if let re = try? NSRegularExpression(pattern: #" (?:the )?(?:last|past) ([0-9]{1,3}) (day|week)s? "#),
           let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let nr = Range(m.range(at: 1), in: text), let ur = Range(m.range(at: 2), in: text),
           let whole = Range(m.range, in: text), let n = Int(text[nr]) {
            let days = min(999, text[ur] == "week" ? n * 7 : n)
            text.replaceSubrange(whole, with: " past \(days) days ")
        }
        // Fail closed on judgment and advice: note it, remove the words, and
        // keep only the part of the question the record can answer.
        for (pattern, keep) in judgmentPatterns {
            if let re = try? NSRegularExpression(pattern: pattern),
               re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
                q.asksForJudgment = true
                text = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: keep)
                text = " " + text.trimmingCharacters(in: .whitespaces) + " "
            }
        }
        func take(_ phrase: String) -> Bool {
            let padded = " \(phrase) "
            guard text.contains(padded) else { return false }
            text = text.replacingOccurrences(of: padded, with: " ")
            return true
        }

        // "last three …": the newest N. Read before "last" means anything else;
        // "last 30 days" is a period, not a count.
        if let n = firstMatch(#" (?:the )?(?:last|latest|past|recent) (\d{1,2}|one|two|three|four|five|six|seven|eight|nine|ten|twelve) (?!days |day |weeks |week |months |month |years |year )"#, in: text) {
            q.limit = Int(n) ?? numberWords[n]
            text = text.replacingOccurrences(of: #" (?:the )?(?:last|latest|past|recent) "# + n + " ", with: " ", options: .regularExpression)
        }
        // "testosterone vs estradiol": a comparison of two subjects.
        if text.contains(" vs ") || text.contains(" versus ") {
            q.intent = .compare
            text = text.replacingOccurrences(of: " versus ", with: " and ").replacingOccurrences(of: " vs ", with: " and ")
        }
        if q.intent == .list { for phrase in comparePhrases where take(phrase) { q.intent = .compare; break } }
        if q.intent == .list, summaryPhrases.contains(where: { text.contains(" \($0) ") }) { q.intent = .summary }
        for phrase in summaryPhrases where take(phrase) {}
        if let (anchor, rest) = anchorIn(text) { q.anchor = anchor; text = rest }
        // "How has it changed" asks for a comparison, not for corrected records;
        // "current" in "my current weight trend" adds nothing to it.
        if q.intent == .compare {
            for w in ["changed", "change", "changes", "differ", "current", "currently", "right now", "lately", "recently"] where take(w) {}
        }

        // "How much do I weigh?" asks for the latest weigh-in.
        if q.intent == .list, q.limit == nil {
            for phrase in ["how much do i weigh", "how much did i weigh", "what do i weigh", "what did i weigh", "how heavy am i",
                           "what's my weight", "whats my weight", "what is my weight"] where text.contains(phrase) {
                text = text.replacingOccurrences(of: phrase, with: " weight ")
                q.intent = .latest
                break
            }
        }
        // What kind of answer: consumed first so "last" is not read as "last week".
        if q.intent == .list, q.limit == nil {
        for phrase in ["when did i last", "when was the last time", "when was my last", "last time", "most recent", "latest",
                       "current", "currently", "right now", "these days", "at the moment", "the last"]
        where take(phrase) { q.intent = .latest; break }
        // "my last testosterone", but not "my last week" or "my last 3 weigh-ins".
        if q.intent == .list, let re = try? NSRegularExpression(pattern: #"(?:^ ?| (?:my|the) )last (?!(?:week|weeks|month|months|year|years|day|days|\d+|one|two|three|four|five|six|seven|eight|nine|ten|twelve) )"#),
           re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            q.intent = .latest
            text = re.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
        }
        }
        if q.intent == .list {
            for phrase in ["when did i start", "when did i first", "first time", "earliest", "first"] where take(phrase) { q.intent = .earliest; break }
        }
        if q.intent == .list {
            for phrase in ["how many times", "how many", "how often", "count", "number of"] where take(phrase) { q.intent = .count; break }
        }

        // Sources before kinds, so "from documents" is a source, not the Documents kind.
        for (phrase, source) in sourceWords.sorted(by: { $0.0.count > $1.0.count }) where take(phrase) { q.sources.insert(source) }

        // Periods.
        func set(_ from: LocalDay, _ through: LocalDay, _ label: String) { q.from = from; q.through = through; q.periodLabel = label }
        let monthAlt = months.map { "\($0)|\($0.prefix(3))" }.joined(separator: "|")
        if let r = monthRange(in: text, monthAlt: monthAlt, today: today) {
            set(r.from, r.through, r.label)
            text = r.rest
        } else if let r = since(in: text, monthAlt: monthAlt, today: today) {
            set(r.from, today, r.label)
            text = r.rest
        } else if let n = firstMatch(#" (?:last|past) ([0-9]{1,3}) days "#, in: text) {
            set(today.adding(days: -(Int(n)! - 1)), today, "Last \(n) days")
            text = text.replacingOccurrences(of: #" (?:last|past) [0-9]{1,3} days "#, with: " ", options: .regularExpression)
        } else if take("today") { set(today, today, "Today") }
        else if take("yesterday") { set(today.adding(days: -1), today.adding(days: -1), "Yesterday") }
        else if take("this week") || take("past week") || take("last 7 days") { set(today.adding(days: -6), today, "Last 7 days") }
        else if take("last week") { set(today.adding(days: -13), today.adding(days: -7), "The week before last 7 days") }
        else if take("this month") { set(LocalDay(today.year, today.month, 1), today, "This month") }
        else if take("last month") {
            let m = today.month == 1 ? 12 : today.month - 1, y = today.month == 1 ? today.year - 1 : today.year
            set(LocalDay(y, m, 1), LocalDay(y, m, daysIn(y, m)), "\(months[m - 1].capitalized) \(y)")
        } else if take("this year") { set(LocalDay(today.year, 1, 1), today, "\(today.year)") }
        else {
            for (i, name) in months.enumerated() {
                let short = String(name.prefix(3))
                for word in [name, short] {
                    if let y = firstMatch(" \(word) (\\d{4}) ", in: text), let year = Int(y) {
                        set(LocalDay(year, i + 1, 1), LocalDay(year, i + 1, daysIn(year, i + 1)), "\(name.capitalized) \(year)")
                        text = text.replacingOccurrences(of: " \(word) \(y) ", with: " ")
                    } else if take(word) {
                        // A month without a year: the most recent one, this year or last.
                        let year = i + 1 > today.month ? today.year - 1 : today.year
                        set(LocalDay(year, i + 1, 1), LocalDay(year, i + 1, daysIn(year, i + 1)), "\(name.capitalized) \(year)")
                    }
                    if q.from != nil { break }
                }
                if q.from != nil { break }
            }
            if q.from == nil, let y = firstMatch(#" (20\d\d) "#, in: text), let year = Int(y) {
                set(LocalDay(year, 1, 1), LocalDay(year, 12, 31), "\(year)")
                text = text.replacingOccurrences(of: " \(y) ", with: " ")
            }
        }

        // Test names before kinds, so "vitamin d" is a name, not "vitamins".
        // Each becomes a placeholder token, so it keeps its place in the
        // sentence for splitting at "and" / "or".
        var phraseTerms: [String] = []
        // Peptide names of more than one word ("bpc 157", "reta true tide") too.
        for phrase in labPhrases + PeptideNames.phrases where text.contains(" \(phrase) ") {
            text = text.replacingOccurrences(of: " \(phrase) ", with: " §\(phraseTerms.count) ")
            phraseTerms.append(phrase)
        }

        // Split into subjects at joining words; each subject has its own kinds and words.
        let tokens = text.split(separator: " ").map(String.init)
        var segments: [[String]] = [[]]
        for t in tokens {
            if joiners.contains(t) { segments.append([]) } else { segments[segments.count - 1].append(t) }
        }
        let phrases = Dictionary(grouping: kindWords, by: \.0)
        var clauses: [RecordClause] = []
        for words in segments {
            var seg = " " + words.joined(separator: " ") + " "
            var clause = RecordClause()
            for phrase in phrases.keys.sorted(by: { $0.count > $1.count }) where seg.contains(" \(phrase) ") {
                seg = seg.replacingOccurrences(of: " \(phrase) ", with: " ")
                for (_, kind) in phrases[phrase] ?? [] { clause.kinds.insert(kind) }
            }
            clause.terms = seg.split(separator: " ").map(String.init).compactMap { w -> String? in
                if w.hasPrefix("§"), let k = Int(w.dropFirst()), k < phraseTerms.count { return phraseTerms[k] }
                return w.isEmpty || stopwords.contains(w) ? nil : w
            }
            if !clause.isEmpty { clauses.append(clause) }
        }
        // A comparison of "scans" means the values from them, not the files.
        if q.intent == .compare {
            for i in clauses.indices where clauses[i].kinds == [.document] { clauses[i].kinds = [] }
        }
        if let first = clauses.first {
            q.kinds = first.kinds
            q.terms = first.terms
            q.alternatives = Array(clauses.dropFirst())
        }
        return q
    }

    /// "in the 30 days after I started retatrutide", "since I started BPC",
    /// "before I started tirzepatide": a period measured from the record.
    static func anchorIn(_ text: String) -> (RecordAnchor, String)? {
        let verbs = "started taking|started using|started on|started|began taking|began|first took|first used|first injected|first logged|added"
        guard let re = try? NSRegularExpression(pattern: #" (after|since|before) i (?:"# + verbs + #") "#),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(m.range, in: text), let dirRange = Range(m.range(at: 1), in: text) else { return nil }
        let direction: RecordAnchor.Direction = text[dirRange] == "before" ? .before : .after
        // The subject: up to three words, until a joining or period word.
        let stops: Set<String> = ["and", "or", "in", "on", "during", "what", "how", "with", "vs", "versus", "to", "for"]
        var subject: [String] = []
        var consumed = 0
        for w in text[whole.upperBound...].split(separator: " ").map(String.init) {
            if stops.contains(w) || subject.count == 3 { break }
            consumed += w.count + 1
            if !stopwords.contains(w) { subject.append(w) }
        }
        guard !subject.isEmpty else { return nil }
        // A window before the trigger: "30 days", "the first two weeks".
        var head = String(text[..<whole.lowerBound])
        var days: Int?
        if let re2 = try? NSRegularExpression(pattern: #"(?:in |during |for |over )?(?:the )?(?:first )?(\d{1,3}|one|two|three|four|five|six|seven|eight|nine|ten|twelve) (days?|weeks?|months?)\s*$"#),
           let m2 = re2.firstMatch(in: head, range: NSRange(head.startIndex..., in: head)),
           let nr = Range(m2.range(at: 1), in: head), let ur = Range(m2.range(at: 2), in: head),
           let all = Range(m2.range, in: head) {
            let n = Int(head[nr]) ?? numberWords[String(head[nr])] ?? 0
            let unit = head[ur]
            days = unit.hasPrefix("week") ? n * 7 : unit.hasPrefix("month") ? n * 30 : n
            head = String(head[..<all.lowerBound])
        }
        let tailStart = text.index(whole.upperBound, offsetBy: min(consumed, text.distance(from: whole.upperBound, to: text.endIndex)))
        return (RecordAnchor(subject: subject, direction: direction, days: days), head + " " + text[tailStart...])
    }

    /// "since March", "since the March DXA", "since 2025". The word after the
    /// month names the occasion ("DXA", "labs"); it anchors the date and is
    /// not a search word, so later values from other sources still count.
    static func since(in text: String, monthAlt: String, today: LocalDay)
        -> (from: LocalDay, label: String, rest: String)? {
        let occasion = "dxa|dexa|scan|scans|inbody|labs|lab|panel|test|tests|report|visit|bloodwork|results|appointment|checkup"
        let pattern = #" since (?:the |my |our |last )?(?:("# + monthAlt + #")(?: (\d{4}))?|(\d{4}))(?: (?:"# + occasion + #"))? "#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(m.range, in: text) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
        let rest = text.replacingCharacters(in: whole, with: " ")
        if let y = group(3).flatMap(Int.init) {
            return (LocalDay(y, 1, 1), "Since \(y)", rest)
        }
        guard let word = group(1), let month = months.firstIndex(where: { $0 == word || $0.prefix(3) == word }).map({ $0 + 1 }) else { return nil }
        let year = group(2).flatMap(Int.init) ?? (month > today.month ? today.year - 1 : today.year)
        return (LocalDay(year, month, 1), "Since \(months[month - 1].capitalized) \(year)", rest)
    }

    /// "between July and October", "from Jan to March 2026", "July to October".
    static func monthRange(in text: String, monthAlt: String, today: LocalDay)
        -> (from: LocalDay, through: LocalDay, label: String, rest: String)? {
        let pattern = #" (?:between |from )?("# + monthAlt + #")(?: (\d{4}))? (?:and|to|through|until|-) ("# + monthAlt + #")(?: (\d{4}))? "#
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        func group(_ i: Int) -> String? { Range(m.range(at: i), in: text).map { String(text[$0]) } }
        func monthIndex(_ word: String) -> Int? { months.firstIndex { $0 == word || $0.prefix(3) == word }.map { $0 + 1 } }
        guard let a = group(1).flatMap(monthIndex), let b = group(3).flatMap(monthIndex) else { return nil }
        // Without years: the most recent end month, and the start month before it.
        let endYear = group(4).flatMap(Int.init) ?? (b > today.month ? today.year - 1 : today.year)
        let startYear = group(2).flatMap(Int.init) ?? (a <= b ? endYear : endYear - 1)
        let from = LocalDay(startYear, a, 1), through = LocalDay(endYear, b, daysIn(endYear, b))
        guard from <= through, let whole = Range(m.range, in: text) else { return nil }
        let label = startYear == endYear
            ? "\(months[a - 1].capitalized)–\(months[b - 1].capitalized) \(endYear)"
            : "\(months[a - 1].capitalized) \(startYear)–\(months[b - 1].capitalized) \(endYear)"
        return (from, through, label, text.replacingCharacters(in: whole, with: " "))
    }

    static func firstMatch(_ pattern: String, in s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), m.numberOfRanges > 1,
              let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r])
    }

    static func daysIn(_ y: Int, _ m: Int) -> Int {
        var c = DateComponents(); c.year = y; c.month = m
        let cal = Calendar(identifier: .gregorian)
        return cal.range(of: .day, in: .month, for: cal.date(from: c) ?? Date())?.count ?? 30
    }
}

/// How records read as people think of them.
public enum RecordGrouping {
    /// Systolic and diastolic taken at the same moment read as one blood
    /// pressure, "128/82 mmHg · pulse 64 bpm", keeping the source. Each value
    /// is still its own record for search and comparison; this is display only.
    public static func readings(_ items: [RecordItem]) -> [RecordItem] {
        let vitals = items.filter { $0.kind == .vital }
        let byMoment = Dictionary(grouping: vitals, by: \.date)
        var used = Set<String>()
        var out: [RecordItem] = []
        for item in items {
            if used.contains(item.id) { continue }
            guard item.kind == .vital, let group = byMoment[item.date],
                  let sys = group.first(where: { $0.measure?.key == "bpSystolic" }),
                  let dia = group.first(where: { $0.measure?.key == "bpDiastolic" }),
                  let s = sys.measure, let d = dia.measure else { out.append(item); continue }
            let pulse = group.first { $0.measure?.key == "pulse" }
            var detail = "\(NSDecimalNumber(decimal: s.value).stringValue)/\(NSDecimalNumber(decimal: d.value).stringValue) \(s.unit)"
            if let p = pulse?.measure { detail += " · pulse \(p.display)" }
            if let r = sys.detail.range(of: " · ") { detail += sys.detail[r.lowerBound...] }
            for g in [sys, dia] + (pulse.map { [$0] } ?? []) { used.insert(g.id) }
            out.append(RecordItem(id: sys.id, kind: .vital, date: sys.date, title: "Blood pressure", detail: detail,
                                  keywords: sys.keywords + dia.keywords, sources: sys.sources))
        }
        return out
    }
}

/// The first and last value of one thing measured, for "compare" questions.
public struct RecordComparison: Equatable, Sendable, Identifiable {
    public var name: String
    public var first: RecordItem
    public var last: RecordItem
    /// How many values of it the results hold.
    public var count: Int
    public var id: String { first.id + last.id }

    /// last − first, only when that is plain arithmetic.
    public var difference: Decimal? {
        guard count > 1, let a = first.measure, let b = last.measure,
              a.unit.lowercased() == b.unit.lowercased(), a.comparator.isEmpty, b.comparator.isEmpty else { return nil }
        return b.value - a.value
    }

    /// Why no difference is shown, in plain words; nil when one is.
    public var noDifferenceReason: String? {
        guard difference == nil, let a = first.measure, let b = last.measure else { return nil }
        if count < 2 { return "Only one value in this period." }
        if a.unit.lowercased() != b.unit.lowercased() { return "Recorded in different units (\(a.unit), \(b.unit)), so no difference is calculated." }
        return "One value is a reported limit, not a number, so no difference is calculated."
    }

    /// "+128 ng/dL", "−4.2 lb", "No change".
    public var differenceText: String? {
        guard let d = difference, let unit = last.measure?.unit else { return nil }
        if d == 0 { return "No difference" }
        let magnitude = NSDecimalNumber(decimal: d < 0 ? -d : d).stringValue
        return "\(d < 0 ? "−" : "+")\(magnitude) \(unit)".trimmingCharacters(in: .whitespaces)
    }
}

/// What the record holds and where it is incomplete: counts and facts only.
public struct RecordSummary: Equatable, Sendable {
    public var total: Int
    public var byKind: [RecordKind: Int]
    public var fromDocuments: Int
    public var corrected: Int
    public var earliest: Date?

    public static func of(_ items: [RecordItem]) -> RecordSummary {
        var byKind: [RecordKind: Int] = [:]
        for i in items { byKind[i.kind, default: 0] += 1 }
        return RecordSummary(total: items.count, byKind: byKind,
                             fromDocuments: items.filter { $0.sources.contains(.fromDocument) }.count,
                             corrected: items.filter { $0.sources.contains(.corrected) }.count,
                             earliest: items.map(\.date).min())
    }
}

/// A scheduled dose with no record at all (neither logged nor skipped).
public struct RecordGap: Equatable, Sendable, Identifiable {
    public var planID: UUID
    public var day: LocalDay
    public var id: String { "\(planID.uuidString)|\(day)" }
}

public enum RecordGaps {
    /// Scheduled days in `from…through` with no confirmed or skipped record,
    /// newest first. Paused, planned-off and ended days are never gaps, and
    /// neither is any day before the entry was added to ALBERT
    /// (`trackedFrom`): a plan entered mid-cycle has no history to miss.
    /// Each day is judged by the plan in force that day, exactly as
    /// `Opportunities.tally` judges it, so the two always agree on the
    /// same dates.
    public static func unrecorded(histories: [PlanHistory], answered: Set<String>, from: LocalDay, through: LocalDay,
                                  trackedFrom: [UUID: LocalDay] = [:]) -> [RecordGap] {
        guard from <= through else { return [] }
        var gaps: [RecordGap] = []
        for h in histories {
            let start = h.earliestStart
            let first = max(from, start, trackedFrom[h.id] ?? start)
            for day in h.scheduledDays(from: first, through: through) where !answered.contains(h.occurrenceID(on: day)) {
                gaps.append(RecordGap(planID: h.id, day: day))
            }
        }
        return gaps.sorted { $0.day > $1.day }
    }

    /// Plans without revision history: every day judged by the given plan.
    public static func unrecorded(plans: [Plan], answered: Set<String>, from: LocalDay, through: LocalDay,
                                  trackedFrom: [UUID: LocalDay] = [:]) -> [RecordGap] {
        unrecorded(histories: plans.map { PlanHistory(current: $0) }, answered: answered, from: from, through: through,
                   trackedFrom: trackedFrom)
    }
}


/// A filtered slice of the record as a spreadsheet: what was searched, and
/// every matching record with its time, kind, source flags and detail.
public enum RecordExport {
    public static func csv(_ items: [RecordItem], query: RecordQuery, zone: TimeZone, exportedAt: Date) -> String {
        let stamp = Date.ISO8601FormatStyle(includingFractionalSeconds: false)
        func cell(_ s: String) -> String {
            var t = s
            if let f = t.first, "=+-@\t\r".contains(f) { t = "'" + t }
            return t.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + t.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : t
        }
        var lines = ["# ALBERT record export, \(exportedAt.formatted(stamp))",
                     "# Search: \(query.isEmpty ? "everything" : query.explanation.joined(separator: " · "))",
                     "# \(items.count) records. Values are as recorded; ALBERT does not interpret them.",
                     "When (local),Kind,Title,Detail,From a document,Corrected,Entered later"]
        for i in items {
            let local = i.date.formatted(Date.VerbatimFormatStyle(
                format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                timeZone: zone, calendar: Calendar(identifier: .gregorian)))
            lines.append([local, i.kind.title, i.title, i.detail,
                          i.sources.contains(.fromDocument) ? "yes" : "", i.sources.contains(.corrected) ? "yes" : "",
                          i.sources.contains(.backdated) ? "yes" : ""].map(cell).joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
