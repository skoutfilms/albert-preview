import Foundation

// Spoken capture: "log 2.5 mg sample peptide two, left thigh, this morning".
// A deterministic reading of a log statement — no model, no network — that
// drafts an entry for the person to confirm. Nothing is ever saved from
// here: a dose draft opens the same sheet every log goes through, and only
// the person's tap on Log saves it (the confirmation gate in
// docs/pil-guardrails.md). A question is never read as a capture: when the
// words could be either, they are a question and the record answers them.
// See docs/decisions.md, "Conversational capture".

public enum AskCapture {

    /// A dose statement, holding only what was said. A part that wasn't said
    /// stays nil; the sheet then starts from the entry's usual values, and
    /// the draft says so in plain words.
    public struct DoseDraft: Equatable, Sendable {
        public var entry: String
        public var amount: Decimal?
        public var unit: String?
        public var site: String?
        /// The moment the words name ("this morning" → 8:00 today), or nil
        /// for now. Shown in the sheet for the person to correct.
        public var when: Date?
        /// The words that named it, for the draft line: "this morning".
        public var whenText: String?
    }

    /// A symptom statement: "feeling mild nausea, started yesterday".
    public struct SymptomDraft: Equatable, Sendable {
        public var name: String
        /// "", or one of `BodyNotes.severities`.
        public var severity: String
        public var startedYesterday: Bool
    }

    /// A note on an entry: "used the same BAC water as last time for sample
    /// peptide 2". The person's words, kept as said. Nothing in them is
    /// resolved or worked out ("same as last time" stays those words).
    public struct NoteDraft: Equatable, Sendable {
        public var entry: String
        public var text: String
    }

    public enum Draft: Equatable, Sendable {
        case dose(DoseDraft)
        case symptom(SymptomDraft)
        case note(NoteDraft)
        /// The words fit more than one entry: the person picks one, nothing
        /// is guessed.
        case clarify([String])
    }

    // MARK: Words

    /// A sentence led by one of these is a question, answered from the
    /// record, never drafted. A question mark anywhere does the same.
    static let questionLeads: Set<String> = [
        "how", "what", "whats", "when", "whens", "which", "where", "who", "why", "did", "do", "does",
        "is", "are", "was", "were", "am", "have", "has", "had", "show", "find", "list", "compare",
        "tell", "any", "can", "could", "should", "would", "will",
    ]

    /// Words that say "write this down" for a dose.
    static let doseVerbs: Set<String> = ["log", "logged", "logging", "took", "injected", "inject", "add"]

    /// Words that lead a note about how the body feels.
    static let symptomLeads: Set<String> = ["feeling", "feel", "felt", "having", "have", "note", "noting",
                                            "noticed", "got", "experiencing", "log", "logged", "add"]

    /// Words that lead a note on an entry rather than a dose.
    static let noteLeads: Set<String> = ["note", "noting", "remember", "reconstituted", "reconstitute", "recon",
                                         "mixed", "reordered", "ordered", "opened"]
    /// These lead a note only when no amount was said: "used 2 mg …" is a dose.
    static let softNoteLeads: Set<String> = ["used", "started", "finished"]

    /// Words that say when a symptom began, without a lead word.
    static let sinceYesterday = ["started yesterday", "starting yesterday", "since yesterday", "from yesterday", "began yesterday"]

    // MARK: Reading a statement

    /// Reads `text` as a log statement against the person's own entries,
    /// sites and body areas. Nil when it isn't one — a question, or words
    /// that name nothing the person tracks — so the caller answers it from
    /// the record instead. Fail closed: unsure means nil.
    public static func draft(_ text: String, entries: [String], sites: [String], areas: [String],
                             today: LocalDay, zone: TimeZone) -> Draft? {
        guard !text.contains("?") else { return nil }
        let lower = text.lowercased()
        let words = lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let first = words.first, !questionLeads.contains(first) else { return nil }
        let compactText = PeptideNames.compact(lower)

        // The entries whose name the words contain, as stored.
        let named = entries.filter { e in
            let c = PeptideNames.compact(e)
            return c.count >= 3 && compactText.contains(c)
        }
        let hasDoseVerb = words.contains { doseVerbs.contains($0) }
        let said = amount(in: lower)

        if named.count > 1 { return .clarify(named.sorted()) }
        // A note on the entry, kept as said: "reconstituted … with 2 mL BAC
        // water" is a note, not a 2 mL dose.
        if let entry = named.first, !hasDoseVerb,
           words.contains(where: { noteLeads.contains($0) })
            || (said == nil && words.contains(where: { softNoteLeads.contains($0) })) {
            let said = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return .note(NoteDraft(entry: entry, text: said.prefix(1).uppercased() + said.dropFirst()))
        }
        if let entry = named.first, hasDoseVerb || said != nil {
            let moment = when(lower, today: today, zone: zone)
            return .dose(DoseDraft(entry: entry, amount: said?.value, unit: said?.unit,
                                   site: site(in: lower, sites: sites),
                                   when: moment.date, whenText: moment.text))
        }

        // Symptoms: the person's own areas first, then the common names.
        // A lead word ("feeling"), a strength ("mild") or a start ("starting
        // yesterday") makes it a statement; a bare name is a question.
        let severity = BodyNotes.severities.first { words.contains($0.lowercased()) } ?? ""
        let yesterday = sinceYesterday.contains { lower.contains($0) }
        guard hasDoseVerb || !severity.isEmpty || yesterday
                || words.contains(where: { symptomLeads.contains($0) }) else { return nil }
        guard let name = symptom(in: words, areas: areas) else { return nil }
        return .symptom(SymptomDraft(name: name, severity: severity, startedYesterday: yesterday))
    }

    // MARK: Parts

    /// "2.5 mg", "250mcg", "10 iu", "0,5 ml": a number the person said with
    /// its unit, normalised to the app's spellings. Spelled-out numbers are
    /// not read; speech recognition writes digits.
    static func amount(in text: String) -> (value: Decimal, unit: String)? {
        let pattern = /(\d+(?:[.,]\d+)?)\s*(milligrams?|micrograms?|millilit(?:er|re)s?|international units?|units?|mgs?|mcgs?|µg|ug|iu|ml|cc)\b/
        guard let m = try? pattern.firstMatch(in: text) else { return nil }
        guard let value = Decimal(string: m.1.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        let u = String(m.2)
        let unit: String
        if u.hasPrefix("milligram") || u.hasPrefix("mg") { unit = "mg" }
        else if u.hasPrefix("microgram") || u.hasPrefix("mcg") || u == "µg" || u == "ug" { unit = "mcg" }
        else if u.hasPrefix("millilit") || u == "ml" || u == "cc" { unit = "mL" }
        else if u.hasPrefix("international") || u == "iu" { unit = "IU" }
        else { unit = "units" }
        return (value, unit)
    }

    /// The site whose name the words contain, longest first so "left upper
    /// arm" is never read as "left arm".
    static func site(in text: String, sites: [String]) -> String? {
        sites.filter { text.contains($0.lowercased()) }.max { $0.count < $1.count }
    }

    struct Moment { var date: Date?; var text: String? }

    /// The moment the words name. "This morning" reads as 8:00 so the entry
    /// lands on the right day; the sheet shows the time for the person to
    /// correct before anything is saved. No time words means now.
    static func when(_ text: String, today: LocalDay, zone: TimeZone) -> Moment {
        let yesterday = today.adding(days: -1)
        let phrases: [(String, LocalDay, Int, Int)] = [
            ("yesterday morning", yesterday, 8, 0), ("yesterday afternoon", yesterday, 14, 0),
            ("yesterday evening", yesterday, 19, 0), ("last night", yesterday, 22, 0),
            ("this morning", today, 8, 0), ("this afternoon", today, 14, 0),
            ("this evening", today, 19, 0), ("tonight", today, 19, 0),
            ("yesterday", yesterday, 12, 0),
        ]
        for (phrase, day, h, m) in phrases where text.contains(phrase) {
            if let t = clock(in: text) {
                return Moment(date: day.date(hour: t.hour, minute: t.minute, in: zone), text: "\(phrase) \(t.text)")
            }
            return Moment(date: day.date(hour: h, minute: m, in: zone), text: phrase)
        }
        if let t = clock(in: text) {
            return Moment(date: today.date(hour: t.hour, minute: t.minute, in: zone), text: t.text)
        }
        return Moment(date: nil, text: nil)
    }

    /// "at 7", "at 7:30 pm", "7 am". A bare number is only a time after
    /// "at"; otherwise it needs am or pm, so an amount is never read as one.
    static func clock(in text: String) -> (hour: Int, minute: Int, text: String)? {
        var h: Int?, m = 0, suffix = "", shown = ""
        if let match = try? /\bat (\d{1,2})(?::(\d{2}))?\s*(am|pm)?\b/.firstMatch(in: text) {
            h = Int(match.1); m = match.2.flatMap { Int($0) } ?? 0
            suffix = match.3.map(String.init) ?? ""; shown = String(match.0)
        } else if let match = try? /\b(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b/.firstMatch(in: text) {
            h = Int(match.1); m = match.2.flatMap { Int($0) } ?? 0
            suffix = String(match.3); shown = String(match.0)
        }
        guard var hour = h, hour <= 23, m <= 59 else { return nil }
        if suffix == "pm", hour < 12 { hour += 12 }
        if suffix == "am", hour == 12 { hour = 0 }
        return (hour, m, shown.trimmingCharacters(in: .whitespaces))
    }

    /// The area or common symptom the words name: a candidate when any of
    /// its significant words was said, the one with the most said words
    /// winning, the person's own names before the common list.
    static func symptom(in words: [String], areas: [String], common: Bool = true) -> String? {
        let candidates = areas + (common ? BodyNotes.common.flatMap { $0.items.map(\.name) } : [])
        let said = Set(words)
        var best: (name: String, score: Int, own: Bool)?
        for (i, name) in candidates.enumerated() {
            let parts = name.lowercased().split(separator: " ").map(String.init)
                .filter { $0.count >= 4 && $0 != "site" }
            let score = parts.filter(said.contains).count
            guard score > 0 else { continue }
            let own = i < areas.count
            if best == nil || score > best!.score || (score == best!.score && own && !best!.own) {
                best = (name, score, own)
            }
        }
        return best?.name
    }
}
