import Foundation

// Body notes in Ask ALBERT: "show me the nausea notes from the last 10 days".
// The person's own notes on an area, listed with their days, strength and
// words exactly as entered. Nothing is counted into a trend, compared or
// read for meaning: a list, newest first, and where it lives. An area with
// no note in the period is said to have none. See docs/decisions.md,
// "Body notes in Ask ALBERT".

public struct BodyNoteText: Equatable, Sendable, Identifiable {
    public var id: UUID
    /// The area it belongs to, in the person's words: "Nausea", "Right knee".
    public var area: String
    /// Its days; a stretch still going runs to today.
    public var span: BodyNotes.DaySpan
    public var ongoing: Bool
    /// "", or the person's own word for it.
    public var severity: String
    public var note: String
    public init(id: UUID, area: String, span: BodyNotes.DaySpan, ongoing: Bool = false, severity: String = "", note: String = "") {
        self.id = id; self.area = area; self.span = span; self.ongoing = ongoing; self.severity = severity; self.note = note
    }
}

public enum AskBodyNotes {
    /// Notes listed in an answer; the Body notes screen has the rest.
    public static let limit = 5

    /// The notes on the area the question names, inside the period it names
    /// (all of them when it names none). Nil when the question names no
    /// area the person has noted, so something else answers it.
    public static func reply(_ question: String, notes: [BodyNoteText], from: LocalDay?, through: LocalDay?,
                             periodLabel: String?, today: LocalDay) -> AskReply? {
        let areas = Array(Set(notes.map(\.area))).sorted()
        let words = question.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard let area = AskCapture.symptom(in: words, areas: areas, common: false) else { return nil }
        let all = notes.filter { $0.area == area }.sorted { ($0.span.end, $0.span.start) > ($1.span.end, $1.span.start) }
        let found = all.filter { n in
            (from.map { n.span.end >= $0 } ?? true) && (through.map { n.span.start <= $0 } ?? true)
        }
        let period = periodLabel.map { " · \($0)" } ?? ""
        func line(_ n: BodyNoteText) -> String {
            var parts = [BodyNotes.spanText(n.span, ongoing: n.ongoing, today: today)]
            if !n.severity.isEmpty { parts.append(n.severity) }
            if !n.note.isEmpty { parts.append("“\(n.note)”") }
            return parts.joined(separator: " · ")
        }
        guard !found.isEmpty else {
            var lines = ["I don't have a \(area) note\(periodLabel.map { " in that period (\($0))" } ?? "")."]
            if let newest = all.first { lines.append("The newest one in your record: \(line(newest)).") }
            return AskReply(kind: .noData, lines: lines, sources: [], spoken: lines)
        }
        let shown = Array(found.prefix(limit))
        var lines = ["\(found.count) \(area) \(found.count == 1 ? "note" : "notes")\(period)."]
        lines += shown.map(line)
        if found.count > shown.count { lines.append("\(found.count - shown.count) more are in Body notes.") }
        lines.append("As you entered them, in Body notes under \(area).")
        return AskReply(kind: .answer, lines: lines, sources: [], spoken: Array(lines.prefix(1 + min(shown.count, 3))))
    }
}
