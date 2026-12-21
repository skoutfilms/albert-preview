import Foundation

// Ask ALBERT: a conversation with the person's own record. Every answer is
// composed from records found by `RecordQuery` (the same search Your Record
// uses), so nothing is invented and every sentence has its sources. A file
// whose values were never confirmed is never read out as a value. No model,
// no network: deterministic, and the same question gives the same answer.

/// One line of today's plan, given by the app (plans live outside the record).
public struct AskScheduleLine: Equatable, Sendable {
    public var name: String
    public var amount: String
    public var logged: Bool
    public var time: String?
    public init(name: String, amount: String, logged: Bool, time: String? = nil) {
        self.name = name; self.amount = amount; self.logged = logged; self.time = time
    }
}

public struct AskReply: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case answer, noData, clarify, schedule, sources, documents, info }
    public var kind: Kind
    /// What ALBERT says, a sentence or two at a time.
    public var lines: [String]
    /// The records the answer came from, newest first.
    public var sources: [RecordItem]
    /// For `.clarify`: the entry names to choose from.
    public var choices: [String] = []
    /// Sentences for read-aloud (units in words).
    public var spoken: [String]
    /// More matched than are shown; Your Record has the rest.
    public var moreCount: Int = 0
    /// Files and notes that may match (document discovery). Candidates to
    /// open, never values.
    public var documents: [DiscoveryHit] = []
    /// Set when the answer lives in Apple Health and that category is not
    /// connected: the screen offers to connect it (the person taps Allow).
    public var connectHealth: ObservationKind? = nil

    public init(kind: Kind, lines: [String], sources: [RecordItem], choices: [String] = [],
                spoken: [String], moreCount: Int = 0, documents: [DiscoveryHit] = [],
                connectHealth: ObservationKind? = nil) {
        self.kind = kind; self.lines = lines; self.sources = sources; self.choices = choices
        self.spoken = spoken; self.moreCount = moreCount; self.documents = documents
        self.connectHealth = connectHealth
    }
}

public struct AskTurn: Equatable, Sendable, Identifiable {
    public var id: Int
    public var question: String
    public var query: RecordQuery?
    public var reply: AskReply
    public init(id: Int, question: String, query: RecordQuery?, reply: AskReply) {
        self.id = id; self.question = question; self.query = query; self.reply = reply
    }
}

public enum AskEngine {
    /// Records listed under an answer before "See all in Your Record".
    public static let sourceLimit = 5

    static let beforePhrases = ["the time before that", "time before that", "the one before that", "one before that",
                                "before that", "the one before", "the previous one", "previous one", "the time before",
                                "and before", "prior to that", "earlier than that"]
    static let sourcePhrases = ["show me the sources", "show the sources", "show sources", "what are the sources",
                                "where did that come from", "where is that from", "sources", "source"]
    static let schedulePhrases = ["what's due", "whats due", "what is due", "due today", "today's schedule", "todays schedule",
                                  "what do i take today", "what do i need to take", "what's on today", "whats on today",
                                  "what's scheduled", "what is scheduled", "scheduled today", "what's left today"]
    static let followLeads = ["what about", "how about", "and what about", "and how about", "same for", "and my", "and the", "and"]

    public static func reply(to question: String, after previous: AskTurn?, items: [RecordItem],
                             schedule: [AskScheduleLine], today: LocalDay, zone: TimeZone,
                             discover: ((String) -> [DiscoveryHit])? = nil,
                             health: HealthContext? = nil,
                             notes: [EntryNoteText] = [],
                             bodyNotes: [BodyNoteText] = []) -> (RecordQuery?, AskReply) {
        let text = " " + question.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "?.!")) + " "

        if schedulePhrases.contains(where: { text.contains(" \($0) ") || text.contains($0) }) {
            return (nil, scheduleReply(schedule))
        }
        // Steps and workouts live in Apple Health, not the record.
        if let kind = AskHealth.kind(of: question), !DocumentDiscovery.looksLikeDiscovery(question) {
            let q = RecordQuery.parse(question, today: today)
            return (nil, AskHealth.reply(kind, question: question, context: health, query: q, today: today))
        }
        // "Which file mentions…": candidates to open, not a value.
        // A judgment question ("is the testosterone in my report normal?") never
        // goes to discovery: it fails closed through the structured path.
        let judging = RecordQuery.parse(question, today: today).asksForJudgment || DocumentDiscovery.judges(question)
        if let discover, !judging, DocumentDiscovery.looksLikeDiscovery(question) {
            return (nil, DocumentDiscovery.reply(discover(question), zone: zone))
        }
        if let prev = previous, let pq = prev.query {
            if sourcePhrases.contains(where: { text.trimmingCharacters(in: .whitespaces) == $0 || text.contains(" \($0) ") }),
               !prev.reply.sources.isEmpty {
                let n = prev.reply.sources.count
                return (pq, AskReply(kind: .sources, lines: ["Here \(n == 1 ? "is the record" : "are the \(n) records") that answer came from."],
                                     sources: prev.reply.sources, spoken: ["Here are the records that answer came from."]))
            }
            if beforePhrases.contains(where: { text.contains(" \($0) ") }) {
                return (pq, before(prev, items: items, zone: zone))
            }
            if let follow = followUp(text, previous: pq, today: today) {
                let q = follow.resolved(in: items, today: today, zone: zone)
                return (q, answer(q, items: items, zone: zone))
            }
        }
        let q = RecordQuery.parse(question, today: today).resolved(in: items, today: today, zone: zone)
        var reply = answer(q, items: items, zone: zone)
        // The person's own body notes: asked for by name ("the nausea
        // notes"), or when nothing else in the record answers. Never for a
        // judgment question, which fails closed above.
        if reply.kind == .noData || text.contains(" note"), reply.kind != .clarify, !judging,
           let fromBody = AskBodyNotes.reply(question, notes: bodyNotes, from: q.from, through: q.through,
                                             periodLabel: q.periodLabel, today: today) {
            return (q, fromBody)
        }
        // Nothing in the record answers it: the person's own notes on an
        // entry may ("how much BAC water did I use last time?").
        if reply.kind == .noData, reply.choices.isEmpty, !judging, let fromNotes = AskNotes.reply(question, notes: notes, zone: zone) {
            return (q, fromNotes)
        }
        // Nothing confirmed answers it: files or notes that mention it may help.
        if reply.kind == .noData, reply.choices.isEmpty, !judging, let discover {
            // Files the answer already names aren't offered twice.
            let shown = Set(reply.sources.map(\.id))
            let hits = discover(question).filter { !shown.contains($0.recordID) }
            if !hits.isEmpty {
                let n = hits.count
                reply.documents = hits
                let more = n == 1 ? "One file or note may mention it." : "\(n) files or notes may mention it."
                reply.lines.append(more)
                reply.spoken.append(more)
            }
        }
        // Asked for a verdict or for what to do: say plainly that ALBERT
        // doesn't, then read back what the record holds.
        if judging, reply.kind != .clarify {
            reply.lines.insert(declines, at: 0)
            reply.spoken.insert(declines, at: 0)
        }
        return (q, reply)
    }

    /// The one sentence for a question that asks for judgment or advice.
    public static let declines = "I read your record back. I don't judge it or say what to do."

    /// "what about free testosterone?": a new subject, asked the same way as before.
    static func followUp(_ text: String, previous: RecordQuery, today: LocalDay) -> RecordQuery? {
        guard let lead = followLeads.first(where: { text.hasPrefix(" \($0) ") }) else { return nil }
        let rest = String(text.dropFirst(lead.count + 2))
        var q = RecordQuery.parse(rest, today: today)
        guard !(q.kinds.isEmpty && q.terms.isEmpty && q.alternatives.isEmpty) else { return nil }
        if q.intent == .list, previous.intent != .list { q.intent = previous.intent }
        if q.from == nil, q.through == nil, q.anchor == nil {
            q.from = previous.from; q.through = previous.through; q.periodLabel = previous.periodLabel
            q.anchor = previous.anchor
        }
        return q
    }

    // MARK: Answers

    public static func answer(_ q: RecordQuery, items: [RecordItem], zone: TimeZone) -> AskReply {
        let results = q.run(items, zone: zone)
        if let names = q.choices(results) {
            let line = names.count == 2 ? "Did you mean \(names[0]) or \(names[1])?" : "Your words fit more than one entry. Which did you mean?"
            return AskReply(kind: .clarify, lines: [line], sources: [], choices: names, spoken: [line])
        }
        guard !results.isEmpty else { return noData(q, items: items) }

        switch q.intent {
        case .latest, .earliest:
            let answers = q.answers(results)
            let values = answers.filter { $0.kind != .document }
            let spoken = SpokenAnswer.sentences(answers, latest: q.intent == .latest, zone: zone)
            let written = SpokenAnswer.sentences(answers, latest: q.intent == .latest, zone: zone, spoken: false)
            return AskReply(kind: values.isEmpty ? .noData : .answer, lines: written, sources: answers, spoken: spoken)
        case .count:
            let n = results.count
            let what = noun(q, n)
            let line = "\(n.formatted()) \(what)\(q.periodLabel.map { " · \($0)" } ?? "")."
            var reply = list(line, results)
            if let since = skipsSinceLastDose(q, results, items: items, zone: zone) {
                reply.lines.append(since); reply.spoken.append(since)
            }
            return reply
        case .compare:
            let comps = q.comparisons(results)
            guard !comps.isEmpty else { return list(countLine(q, results), results) }
            var lines: [String] = []
            for c in comps {
                let a = c.first.measure.map(\.display) ?? c.first.detail
                let b = c.last.measure.map(\.display) ?? c.last.detail
                var line = "\(c.name): \(a) on \(day(c.first.date, zone)), then \(b) on \(day(c.last.date, zone))"
                if let d = c.differenceText { line += " (\(d))" } else if let r = c.noDifferenceReason { line += ". \(r)" }
                lines.append(line + ".")
            }
            let sources = comps.flatMap { [$0.last, $0.first] }
            // Body-composition estimates from different devices or files use
            // different methods: said plainly, never judged.
            let estimates = BodyKind.estimateKeys
            if comps.contains(where: { c in
                estimates.contains(c.first.measure?.key ?? "") && origin(c.first) != origin(c.last)
            }) {
                lines.append("These are device estimates from different sources (\(Set(comps.flatMap { [origin($0.first), origin($0.last)] }).sorted().joined(separator: ", "))). Each uses its own method, so the two numbers aren't measured the same way.")
            }
            return AskReply(kind: .answer, lines: lines, sources: sources,
                            spoken: lines.map { SpokenAnswer.say($0.replacingOccurrences(of: "−", with: "minus ")) })
        default:
            return list(countLine(q, results), results)
        }
    }

    /// Skips of one entry, read against its last logged dose: "Your last
    /// Sample Peptide 2 dose logged was Dec 1, 2026. Since then: 8 skips,
    /// the newest Dec 9, 2026." Facts from the record only; nothing is
    /// inferred about days with no record at all.
    static func skipsSinceLastDose(_ q: RecordQuery, _ results: [RecordItem], items: [RecordItem], zone: TimeZone) -> String? {
        guard q.kinds == [.skip], let name = results.first?.title, results.allSatisfy({ $0.title == name }),
              let newest = results.map(\.date).max() else { return nil }
        guard let lastDose = items.filter({ $0.kind == .dose && $0.title == name }).map(\.date).max() else {
            return "No \(name) dose is logged in your record."
        }
        let after = results.filter { $0.date > lastDose }.count
        let head = "Your last \(name) dose logged was \(day(lastDose, zone))."
        guard after > 0 else { return head + " No skips are recorded after it." }
        return head + " Since then: \(after) \(after == 1 ? "skip" : "skips"), the newest \(day(newest, zone))."
    }

    /// Where a value came from, from its detail: "18.2 % · Sample InBody" → "Sample InBody".
    static func origin(_ item: RecordItem) -> String {
        guard let r = item.detail.range(of: " · ") else { return "" }
        return String(item.detail[r.upperBound...])
    }

    static func list(_ line: String, _ results: [RecordItem]) -> AskReply {
        let shown = Array(results.sorted { $0.date > $1.date }.prefix(sourceLimit))
        return AskReply(kind: .answer, lines: [line], sources: shown, spoken: [line],
                        moreCount: max(0, results.count - shown.count))
    }

    static func countLine(_ q: RecordQuery, _ results: [RecordItem]) -> String {
        let n = results.count
        return "\(n.formatted()) \(noun(q, n)) in your record\(q.periodLabel.map { " · \($0)" } ?? ""). The newest are below."
    }

    static func noun(_ q: RecordQuery, _ n: Int) -> String {
        if q.kinds.count == 1, let k = q.kinds.first {
            return String(k.count(n).drop { $0 != " " }.dropFirst())
        }
        return n == 1 ? "record" : "records"
    }

    static func noData(_ q: RecordQuery, items: [RecordItem] = []) -> AskReply {
        let words = q.terms + q.alternatives.flatMap(\.terms)
        let named = words.compactMap { PeptideNames.entry(for: $0)?.canonical }
        let titles = Set(items.map { $0.title.lowercased() })
        let present = named.filter { titles.contains($0.lowercased()) }
        var lines: [String] = []
        if !present.isEmpty {
            // The entry is there; the rest of the question matched nothing.
            lines.append("Your record has \(present.joined(separator: " and ")), but nothing that answers the whole question\(q.periodLabel.map { " for \($0)" } ?? "").")
            return AskReply(kind: .noData, lines: lines, sources: [], choices: present, spoken: lines)
        } else if !named.isEmpty {
            lines.append("There's no \(named.joined(separator: " or ")) in your record\(q.from == nil ? "" : " for that period").")
        } else {
            lines.append("I don't have a confirmed record for that\(q.periodLabel.map { " in \($0)" } ?? "").")
        }
        // The next useful step: entries whose names are close to what was asked
        // (a typo, a misheard name). Offered, never assumed.
        let near = closest(words, in: items)
        if !near.isEmpty { lines.append(near.count == 1 ? "The closest name in your record is \(near[0])." : "Closest names in your record:") }
        return AskReply(kind: .noData, lines: lines, sources: [], choices: near, spoken: lines)
    }

    /// Entry and test names that look like one of `words`: the same start, or
    /// one or two letters different. At most three, closest first.
    public static func closest(_ words: [String], in items: [RecordItem]) -> [String] {
        let names = Set(items.filter { [.dose, .supplement, .lab, .vital].contains($0.kind) }.map(\.title))
        var scored: [(String, Int)] = []
        for name in names {
            let n = PeptideNames.compact(name)
            for w in words.map(PeptideNames.compact) where w.count >= 3 {
                let head = String(n.prefix(w.count))
                let d = distance(w, head)
                if d <= (w.count >= 6 ? 2 : 1) { scored.append((name, d)); break }
            }
        }
        return scored.sorted { ($0.1, $0.0) < ($1.1, $1.0) }.prefix(3).map(\.0)
    }

    /// Edit distance between two short strings.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var prev = row[0]; row[0] = i
            for j in 1...b.count {
                let cur = row[j]
                row[j] = min(row[j] + 1, row[j - 1] + 1, prev + (a[i - 1] == b[j - 1] ? 0 : 1))
                prev = cur
            }
        }
        return row[b.count]
    }

    /// "and the time before that?": for each thing just answered, the record before it.
    static func before(_ prev: AskTurn, items: [RecordItem], zone: TimeZone) -> AskReply {
        guard let pq = prev.query, !prev.reply.sources.isEmpty else {
            let line = "There's nothing before that to look back from."
            return AskReply(kind: .noData, lines: [line], sources: [], spoken: [line])
        }
        // Widen to all time: "before that" can reach past the period asked about.
        var all = pq
        all.from = nil; all.through = nil; all.periodLabel = nil; all.limit = nil
        let pool = all.run(items, zone: zone)
        var found: [RecordItem] = []
        for s in prev.reply.sources where s.kind != .document {
            let same = pool.filter { key($0) == key(s) && $0.date < s.date }
            if let p = same.max(by: { $0.date < $1.date }), !found.contains(p) {
                // A blood pressure brings its diastolic and pulse with it.
                found += pool.filter { $0.date == p.date && ["bpSystolic", "bpDiastolic", "pulse"].contains($0.measure?.key ?? "") }
                if !found.contains(p) { found.append(p) }
            }
        }
        guard !found.isEmpty else {
            let line = "That's the earliest one in your record."
            return AskReply(kind: .noData, lines: [line], sources: [], spoken: [line])
        }
        let written = SpokenAnswer.sentences(found, latest: true, zone: zone, spoken: false)
            .map { $0.replacingOccurrences(of: "Your most recent", with: "Before that, your") }
        let spoken = SpokenAnswer.sentences(found, latest: true, zone: zone)
            .map { $0.replacingOccurrences(of: "Your most recent", with: "Before that, your") }
        return AskReply(kind: .answer, lines: written, sources: found, spoken: spoken)
    }

    /// What makes two records "the same thing": the measured value, or the entry name.
    static func key(_ i: RecordItem) -> String { i.measure?.key ?? "\(i.kind.rawValue)|\(i.title.lowercased())" }

    static func scheduleReply(_ lines: [AskScheduleLine]) -> AskReply {
        guard !lines.isEmpty else {
            let line = "Nothing is scheduled for today."
            return AskReply(kind: .schedule, lines: [line], sources: [], spoken: [line])
        }
        let due = lines.filter { !$0.logged }
        let done = lines.filter(\.logged)
        var out: [String] = []
        if due.isEmpty {
            out.append("Everything scheduled today is logged.")
        } else {
            out.append((due.count == 1 ? "One due today: " : "\(due.count) due today: ")
                       + due.map { "\($0.name) \($0.amount)" + ($0.time.map { " at \($0)" } ?? "") }.joined(separator: ", ") + ".")
        }
        if !done.isEmpty { out.append("Already logged: " + done.map(\.name).joined(separator: ", ") + ".") }
        return AskReply(kind: .schedule, lines: out, sources: [], spoken: out.map(SpokenAnswer.say))
    }

    static func day(_ d: Date, _ zone: TimeZone) -> String {
        d.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
    }
}

