import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

// Document discovery: finding the right file or note by what it says, when
// the person doesn't remember its name or date. "Which InBody had the note
// about water weight?", "documents that mention free testosterone".
//
// Scope (what is indexed):
//  - each attached file's title and the note written on it (the person's own words);
//  - the text read from the file on this iPhone (PDF text, or text recognised
//    in a photo or scan). That text is *as printed*: it is never a confirmed
//    value, and a hit on it is always labelled so;
//  - the notes written on doses, weigh-ins, supplements and check-ins.
// Not indexed: confirmed values themselves (structured search answers
// those, exactly), and nothing leaves the device.
//
// Ranking is hybrid. Keyword scoring (BM25, with peptide nicknames expanded)
// leads, because lab and report language is exact: "free testosterone"
// must find the page that says it. A sentence-meaning vector, computed on
// this iPhone by the app, adds the near misses: "body scan" finding an
// "InBody" file, "supplies" finding a receipt. This file only ranks; the
// vectors arrive ready-made, so the engine stays testable and the choice of
// embedding stays in one place (the app's `DiscoveryIndexer`).

/// Where a passage came from, which decides how a hit may be presented.
public enum DiscoveryOrigin: String, Codable, Sendable {
    /// Text read from the file itself. Never a confirmed value.
    case fileText
    /// The file's title and the note the person wrote on it.
    case fileDetails
    /// A note the person wrote on a dose, weigh-in, supplement or check-in.
    case note

    /// Text read off a page, not anything the person typed or confirmed.
    public var isUnconfirmed: Bool { self == .fileText }
}

/// A piece of indexed text with its meaning vector (unit length, or none).
public struct DiscoveryPassage: Codable, Equatable, Sendable {
    public var text: String
    public var origin: DiscoveryOrigin
    /// Order within the file, from 0.
    public var chunk: Int
    /// Float32 values, unit length; empty when no vector could be made.
    public var vector: Data

    public init(text: String, origin: DiscoveryOrigin, chunk: Int = 0, vector: [Float] = []) {
        self.text = text; self.origin = origin; self.chunk = chunk
        self.vector = DocumentDiscovery.pack(DocumentDiscovery.unit(vector))
    }

    var floats: [Float] { DocumentDiscovery.unpack(vector) }
    public var hasVector: Bool { !vector.isEmpty }
    public mutating func setVector(_ v: [Float]) { vector = DocumentDiscovery.pack(DocumentDiscovery.unit(v)) }
}

/// One indexed record: a file, or a record with a note.
public struct DiscoveryEntry: Codable, Equatable, Sendable {
    /// The record's ID, as `RecordItem.id` writes it ("doc|…", "weight|…").
    public var recordID: String
    public var title: String
    public var date: Date
    /// Changes when the file's bytes change; the read text is then out of date.
    public var contentKey: String
    /// Changes when the title or note changes.
    public var detailsKey: String
    public var passages: [DiscoveryPassage]

    public init(recordID: String, title: String, date: Date, contentKey: String, detailsKey: String,
                passages: [DiscoveryPassage]) {
        self.recordID = recordID; self.title = title; self.date = date
        self.contentKey = contentKey; self.detailsKey = detailsKey; self.passages = passages
    }

    public var isFile: Bool { recordID.hasPrefix("doc|") }
}

/// A record that may match, with the passage that matched best.
public struct DiscoveryHit: Equatable, Sendable, Identifiable {
    public var recordID: String
    public var title: String
    public var date: Date
    public var snippet: String
    public var origin: DiscoveryOrigin
    public var score: Double
    public var isFile: Bool { recordID.hasPrefix("doc|") }
    public var id: String { recordID }
}

/// Every indexed record, saved by the app as one protected file. A cache:
/// it can always be rebuilt from the files and notes themselves.
public struct DiscoveryIndex: Codable, Equatable, Sendable {
    public static let formatVersion = 1
    public var version = DiscoveryIndex.formatVersion
    /// Which embedding made the vectors; a different one means re-embedding.
    public var embedder: String
    public var entries: [String: DiscoveryEntry] = [:]

    public init(embedder: String) { self.embedder = embedder }

    /// A different embedding: keep every passage's text (no file is read
    /// again) and drop the old vectors, to be made afresh.
    public mutating func adopt(embedder id: String) {
        guard id != embedder else { return }
        embedder = id
        for key in entries.keys {
            for i in entries[key]!.passages.indices { entries[key]!.passages[i].vector = Data() }
        }
    }

    /// Passages still waiting for a vector, as (record, passage index, text).
    public var missingVectors: [(String, Int, String)] {
        entries.values.flatMap { e in
            e.passages.indices.compactMap { i in e.passages[i].hasVector ? nil : (e.recordID, i, e.passages[i].text) }
        }
    }

    public mutating func setVector(_ v: [Float], record: String, passage: Int) {
        guard entries[record]?.passages.indices.contains(passage) == true else { return }
        entries[record]!.passages[passage].setVector(v)
    }

    public mutating func upsert(_ entry: DiscoveryEntry) { entries[entry.recordID] = entry }
    public mutating func remove(_ recordID: String) { entries[recordID] = nil }
    /// Drops everything whose record no longer exists.
    public mutating func prune(keeping ids: Set<String>) { entries = entries.filter { ids.contains($0.key) } }

    /// The read text of a file can be kept when only its title or note changed.
    public func fileText(for recordID: String, contentKey: String) -> [DiscoveryPassage]? {
        guard let e = entries[recordID], e.contentKey == contentKey else { return nil }
        return e.passages.filter { $0.origin == .fileText }
    }

    public var passageCount: Int { entries.values.reduce(0) { $0 + $1.passages.count } }

    /// Records that may match `question`, best first. `queryVector` is the
    /// question's meaning vector from the same embedding (nil: keywords only).
    public func search(_ question: String, queryVector: [Float]?, today: LocalDay, zone: TimeZone,
                       limit: Int = 5) -> [DiscoveryHit] {
        let terms = DocumentDiscovery.queryTerms(question)
        let q = queryVector.map(DocumentDiscovery.unit) ?? []
        guard !terms.isEmpty || !q.isEmpty else { return [] }

        // BM25 over every passage.
        let all: [(DiscoveryEntry, DiscoveryPassage, [String])] = entries.values.flatMap { e in
            e.passages.map { (e, $0, DocumentDiscovery.tokens($0.text)) }
        }
        guard !all.isEmpty else { return [] }
        let avg = Double(all.reduce(0) { $0 + $1.2.count }) / Double(all.count)
        var df: [String: Int] = [:]
        for (_, _, toks) in all { for t in Set(toks) where terms.contains(t) { df[t, default: 0] += 1 } }
        let n = Double(all.count)
        func bm25(_ toks: [String]) -> Double {
            var tf: [String: Int] = [:]
            for t in toks where terms.contains(t) { tf[t, default: 0] += 1 }
            let len = Double(toks.count)
            return tf.reduce(0) { s, kv in
                let d = Double(df[kv.key] ?? 0)
                let idf = log(1 + (n - d + 0.5) / (d + 0.5))
                let f = Double(kv.value)
                return s + idf * f * 2.2 / (f + 1.2 * (0.25 + 0.75 * len / max(avg, 1)))
            }
        }
        let keyword = all.map { bm25($0.2) }
        let top = keyword.max() ?? 0
        let period = DocumentDiscovery.period(question, today: today)
        // "the note about…": the person's own words before the printed page.
        let asksForNote = !Set(PeptideNames.normalise(question).split(separator: " ").map(String.init))
            .isDisjoint(with: ["note", "notes", "wrote", "written", "noted"])

        var best: [String: DiscoveryHit] = [:]
        for (i, (e, p, toks)) in all.enumerated() {
            let kw = top > 0 ? keyword[i] / top : 0
            var cos: Double = 0
            let v = p.floats
            if !q.isEmpty, v.count == q.count { cos = Double(zip(q, v).reduce(Float(0)) { $0 + $1.0 * $1.1 }) }
            let meaning = min(1, max(0, (cos - DocumentDiscovery.meaningFloor) / 0.40))
            // A passage needs a keyword, or a meaning close enough on its own.
            guard kw > 0 || cos >= DocumentDiscovery.meaningOnly else { continue }
            var score = 0.65 * kw + 0.35 * meaning
            if let period, period.contains(LocalDay(e.date, in: zone)) { score += 0.15 }
            if asksForNote, p.origin != .fileText { score += 0.35 }
            guard score >= 0.12 else { continue }
            if let old = best[e.recordID], old.score >= score { continue }
            best[e.recordID] = DiscoveryHit(recordID: e.recordID, title: e.title, date: e.date,
                                            snippet: DocumentDiscovery.snippet(p.text, tokens: toks, terms: terms),
                                            origin: p.origin, score: score)
        }
        return best.values.sorted { ($0.score, $0.date) > ($1.score, $1.date) }.prefix(limit).map { $0 }
    }
}

public enum DocumentDiscovery {
    /// Cosine below this adds nothing; at or above `meaningOnly` a passage
    /// can match with no shared word at all. Set from the on-device sentence
    /// embedding, where unrelated English text sits around 0.25–0.45.
    public static let meaningFloor = 0.30
    public static let meaningOnly = 0.52
    /// Words per passage, and the overlap between neighbours.
    public static let passageWords = 60, overlapWords = 15
    /// A long file is indexed up to here (about a dozen report pages).
    public static let maxPassages = 60

    // MARK: Routing

    /// Words that mean the question is about finding a file or a note,
    /// rather than a value: those go to discovery instead of structured search.
    static let fileWords: Set<String> = ["file", "files", "document", "documents", "doc", "docs", "pdf", "pdfs",
                                         "report", "reports", "printout", "printouts", "paperwork", "receipt",
                                         "receipts", "attachment", "attachments", "upload", "uploads"]
    static let findPhrases = ["mention", "mentions", "mentioned", "mentioning", "note about", "notes about",
                              "note that", "note on", "note saying", "wrote about", "that says", "that said",
                              "says something", "find the", "where is the", "where's the", "which inbody",
                              "the one with", "the one that"]

    /// Any word of a verdict or advice, wherever it sits ("is the testosterone
    /// in my report normal?"). Stricter than the structured parser on purpose:
    /// such a question never becomes a list of files to read.
    static let verdictWords: Set<String> = ["normal", "abnormal", "healthy", "unhealthy", "safe", "unsafe", "dangerous",
                                            "optimal", "elevated", "concerning", "worrying", "worry", "recommend",
                                            "should", "advice", "advise", "good", "bad", "ok", "okay", "fine"]
    public static func judges(_ question: String) -> Bool {
        let words = PeptideNames.normalise(question).split(separator: " ").map(String.init)
        if words.contains(where: verdictWords.contains) { return true }
        return zip(words, words.dropFirst()).contains { ["too", "very"].contains($0) && ["high", "low"].contains($1) }
    }

    /// Is this a question about finding a file or note, not a value?
    public static func looksLikeDiscovery(_ question: String) -> Bool {
        let text = " " + PeptideNames.normalise(question) + " "
        if text.split(separator: " ").contains(where: { fileWords.contains(String($0)) }) { return true }
        return findPhrases.contains { text.contains(" \($0) ") }
    }

    // MARK: Text

    static let stop: Set<String> = [
        "a", "an", "the", "and", "or", "of", "to", "in", "on", "at", "for", "from", "with", "by", "about", "that",
        "this", "these", "those", "it", "its", "is", "was", "were", "be", "been", "are", "am", "i", "me", "my", "mine",
        "we", "our", "you", "your", "had", "has", "have", "do", "did", "does", "which", "what", "where", "when",
        "who", "whose", "how", "any", "some", "all", "one", "ones", "find", "show", "see", "get", "give", "open",
        "look", "pull", "up", "please", "can", "could", "would", "there", "something", "anything", "thing", "things",
        "mention", "mentioned", "mentioning", "say", "said", "saying", "wrote", "write", "written", "note", "notes",
        "file", "document", "doc", "pdf", "attachment", "upload", "record", "albert", "time", "just", "than",
        "then", "into", "out", "over", "under", "again", "also", "very", "really", "kind", "sort", "like",
        // Words of everyday questions that would match any report on their own.
        "count", "counts", "number", "total", "day", "days", "week", "weeks", "month", "past", "last", "recent",
        "think", "know", "let", "take", "tell", "much", "many", "or", "two", "three", "four", "five", "six",
        "seven", "eight", "nine", "ten", "been", "being", "shit", "lately", "today", "yesterday",
    ]

    /// Lowercase words, light plural folding ("panels" → "panel"), no stop words.
    public static func tokens(_ text: String) -> [String] {
        PeptideNames.normalise(text).split(separator: " ").compactMap { w in
            var t = String(w)
            if t.count > 3, t.hasSuffix("s"), !t.hasSuffix("ss") { t.removeLast() }
            return stop.contains(t) || stop.contains(String(w)) ? nil : t
        }
    }

    /// The question's search words, with peptide nicknames spelled out:
    /// "reta" also looks for "retatrutide".
    public static func queryTerms(_ question: String) -> Set<String> {
        var out = Set(tokens(question))
        let words = PeptideNames.normalise(question).split(separator: " ").map(String.init)
        var phrases = words
        if words.count > 1 { phrases += zip(words, words.dropFirst()).map { "\($0) \($1)" } }
        for p in phrases {
            guard let e = PeptideNames.entry(for: p) else { continue }
            out.formUnion(tokens(e.canonical))
            for a in e.aliases where a.count >= 4 && !e.ambiguous.contains(a) { out.formUnion(tokens(a)) }
        }
        return out
    }

    /// File text cut into overlapping passages of about `passageWords` words.
    public static func chunks(_ lines: [String]) -> [String] {
        let words = lines.joined(separator: " ").split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        var out: [String] = []
        var start = 0
        while start < words.count, out.count < maxPassages {
            let end = min(words.count, start + passageWords)
            out.append(words[start..<end].joined(separator: " "))
            if end == words.count { break }
            start = end - overlapWords
        }
        return out
    }

    /// About 160 characters of `text` around the first matching word.
    static func snippet(_ text: String, tokens toks: [String], terms: Set<String>) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count > 26 else { return text }
        let hit = words.firstIndex { tokens($0).contains(where: terms.contains) } ?? 0
        let from = max(0, hit - 8)
        let to = min(words.count, from + 26)
        return (from > 0 ? "…" : "") + words[from..<to].joined(separator: " ") + (to < words.count ? "…" : "")
    }

    // MARK: Time

    /// A period the question names: "in October", "since September", "the summer".
    static func period(_ question: String, today: LocalDay) -> ClosedRange<LocalDay>? {
        let q = RecordQuery.parse(question, today: today)
        if q.from != nil || q.through != nil {
            return (q.from ?? LocalDay(1970, 1, 1))...(q.through ?? today)
        }
        let words = Set(PeptideNames.normalise(question).split(separator: " ").map(String.init))
        let seasons: [(Set<String>, Int, Int)] = [(["summer"], 6, 8), (["spring"], 3, 5),
                                                  (["fall", "autumn"], 9, 11)]
        for (names, first, last) in seasons where !words.isDisjoint(with: names) {
            let year = today.month > last ? today.year : today.year - 1
            let end = LocalDay(year, last + 1, 1).adding(days: -1)
            return LocalDay(year, first, 1)...end
        }
        if words.contains("winter") {
            let year = today.month >= 12 ? today.year : today.year - 1
            return LocalDay(year, 12, 1)...LocalDay(year + 1, 3, 1).adding(days: -1)
        }
        return nil
    }

    // MARK: Vectors

    public static func unit(_ v: [Float]) -> [Float] {
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        return norm > 0 ? v.map { $0 / norm } : []
    }
    static func pack(_ v: [Float]) -> Data { v.withUnsafeBufferPointer { Data(buffer: $0) } }
    static func unpack(_ d: Data) -> [Float] {
        d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }

    // MARK: Reply

    /// Ask ALBERT's reply for a discovery question: records that may match,
    /// never an answer. Nothing read from a file is said aloud as a value.
    public static func reply(_ hits: [DiscoveryHit], zone: TimeZone) -> AskReply {
        guard let first = hits.first else {
            let line = "No matching documents found in your record."
            return AskReply(kind: .noData, lines: [line], sources: [], spoken: [line])
        }
        let n = hits.count
        let what = hits.allSatisfy(\.isFile) ? (n == 1 ? "file" : "files") : (n == 1 ? "record" : "records")
        var lines = [n == 1 ? "One \(what) may match. Open it to check." : "\(n) \(what) may match, closest first. Open one to check."]
        if hits.contains(where: { $0.origin.isUnconfirmed }) {
            lines.append("Text read from a file is shown as printed. It isn't part of your confirmed record.")
        }
        let day = first.date.formatted(Date.FormatStyle(date: .long, time: .omitted, timeZone: zone))
        let spoken = ["I found \(n == 1 ? "one \(what)" : "\(n) \(what)") that may match.",
                      "The closest is “\(first.title)”, from \(day)."]
        return AskReply(kind: .documents, lines: lines, sources: [], spoken: spoken, documents: hits)
    }
}

#if canImport(NaturalLanguage)
/// Apple's sentence embedding for English: built into iOS (no download, no
/// network, nothing added to the app), 512 numbers per passage. Chosen over a
/// bundled Core ML model (tens of MB) and the iOS 17 contextual embedding
/// (its assets may need downloading). Quality is modest, which is why
/// keywords lead the ranking.
public final class SentenceEmbedder: @unchecked Sendable {
    private let embedding: NLEmbedding
    private let lock = NSLock()
    /// Names the model and its revision; a change means re-embedding.
    public let id: String

    public init?() {
        guard let e = NLEmbedding.sentenceEmbedding(for: .english) else { return nil }
        embedding = e
        id = "nl-sentence-en-\(e.revision)"
    }

    /// Unit-length vector for `text`, or nil when it can't be embedded.
    public func vector(_ text: String) -> [Float]? {
        let trimmed = String(text.prefix(1_000))
        lock.lock(); defer { lock.unlock() }
        guard let v = embedding.vector(for: trimmed) else { return nil }
        let u = DocumentDiscovery.unit(v.map(Float.init))
        return u.isEmpty ? nil : u
    }
}
#endif
