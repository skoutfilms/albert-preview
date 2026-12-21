import Foundation

// Entry notes: the person's own free-text notes on a peptide or hormone
// ("Reconstituted with 2 mL BAC water", "Running low, reorder"). Kept exactly
// as written, with the date. Ask ALBERT finds them by their words and reads
// the note back verbatim with its date: it never pulls a number out of a
// note or reasons about it. See docs/decisions.md, "Entry notes".

public struct EntryNoteText: Equatable, Sendable, Identifiable {
    public var id: UUID
    /// The entry it belongs to: "Sample Peptide 2".
    public var entryName: String
    public var text: String
    /// When it was written or last edited.
    public var date: Date
    public init(id: UUID, entryName: String, text: String, date: Date) {
        self.id = id; self.entryName = entryName; self.text = text; self.date = date
    }
}

public enum AskNotes {
    /// Question words that never decide a match.
    static let stopWords: Set<String> = [
        "a", "about", "after", "again", "all", "am", "an", "and", "any", "are", "at", "be", "before", "by", "can", "did",
        "do", "does", "for", "from", "had", "has", "have", "how", "i", "if", "in", "is", "it", "its", "last", "latest",
        "me", "most", "much", "my", "note", "notes", "noted", "of", "on", "or", "recent", "remind", "said", "say", "should",
        "so", "tell", "that", "the", "them", "there", "this", "time", "to", "use", "used", "was", "wa", "we", "what", "when",
        "where", "which", "while", "who", "why", "will", "with", "write", "wrote", "written", "you", "your", "many",
        "previous", "ago", "hey", "albert", "please", "know", "remember", "put", "down",
    ]
    /// Words that mean the same thing in a note.
    static let aliases: [String: String] = [
        "bacteriostatic": "bac", "bw": "bac", "recon": "reconstitut", "mixed": "reconstitut", "mix": "reconstitut",
        "reordered": "reorder", "ordered": "order", "low": "low",
    ]

    /// Lowercased words with simple endings removed, so "reconstituted" and
    /// "reconstitution" both read as "reconstitut".
    static func terms(_ text: String) -> [String] {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .map { w in
                if let a = aliases[w] { return a }
                var s = w
                for suffix in ["ions", "ion", "ing", "ed", "es", "e", "s"] where s.count > suffix.count + 3 && s.hasSuffix(suffix) {
                    s.removeLast(suffix.count); break
                }
                return aliases[s] ?? s
            }
    }

    /// The question's words that can decide a match: no filler, and no words
    /// of an entry's name (those choose the entry instead).
    static func searchTerms(_ question: String, entryNames: [String]) -> [String] {
        let nameWords = Set(entryNames.flatMap(terms))
        var seen = Set<String>()
        return terms(question).filter { !stopWords.contains($0) && !nameWords.contains($0) && $0.count > 1 && seen.insert($0).inserted }
    }

    /// Notes that match the question, best match first, then newest. A note
    /// matches when it holds at least half of the question's words (at least
    /// one). Naming an entry keeps only that entry's notes.
    public static func matches(_ question: String, in notes: [EntryNoteText]) -> [EntryNoteText] {
        let names = Array(Set(notes.map(\.entryName)))
        let wanted = searchTerms(question, entryNames: names)
        guard !wanted.isEmpty else { return [] }
        let q = " " + terms(question).joined(separator: " ") + " "
        let named = names.filter { n in
            let t = terms(n).joined(separator: " ")
            return !t.isEmpty && q.contains(" \(t) ")
        }
        let pool = named.isEmpty ? notes : notes.filter { named.contains($0.entryName) }
        let needed = max(1, (wanted.count + 1) / 2)
        return pool.compactMap { n -> (EntryNoteText, Int)? in
            let have = Set(terms(n.text))
            let score = wanted.filter(have.contains).count
            return score >= needed ? (n, score) : nil
        }
        .sorted { ($0.1, $0.0.date) > ($1.1, $1.0.date) }
        .map(\.0)
    }

    /// Reads the best note back as written, with its date and entry, and
    /// names up to two more that also match. Nil when no note matches.
    public static func reply(_ question: String, notes: [EntryNoteText], zone: TimeZone) -> AskReply? {
        let found = matches(question, in: notes)
        guard let best = found.first else { return nil }
        func when(_ d: Date) -> String {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US"); f.timeZone = zone; f.dateFormat = "MMM d, yyyy"
            return f.string(from: d)
        }
        var lines = ["Your note on \(best.entryName), \(when(best.date)): “\(best.text)”"]
        var spoken = ["Your note on \(best.entryName), from \(when(best.date)), says: \(best.text)"]
        let others = Array(found.dropFirst().prefix(2))
        if !others.isEmpty {
            lines.append(others.count == 1 ? "Another note also mentions it:" : "\(others.count) other notes also mention it:")
            lines += others.map { "\($0.entryName), \(when($0.date)): “\($0.text)”" }
            spoken.append(others.count == 1 ? "One other note also mentions it." : "\(others.count) other notes also mention it.")
        }
        lines.append("Notes are kept exactly as you wrote them, on each entry's screen.")
        return AskReply(kind: .answer, lines: lines, sources: [], spoken: spoken)
    }
}
