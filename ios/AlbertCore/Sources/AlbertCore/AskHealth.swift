import Foundation

// Ask ALBERT about what Apple Health shares: daily steps and workouts. These
// are imported, never confirmed by the person, and every answer says so. The
// numbers are shown as they were imported, with the device that recorded
// them; nothing is called high, low, good or bad. When the category is not
// connected, the answer says where it comes from and offers to connect it.

public struct HealthContext: Sendable {
    public var records: [HealthRecord]
    /// Categories the person has switched on.
    public var enabled: Set<ObservationKind>
    public init(records: [HealthRecord], enabled: Set<ObservationKind>) {
        self.records = records; self.enabled = enabled
    }
}

public enum AskHealth {
    /// Words that make a question about steps or workouts, as whole words.
    static let stepWords = ["step", "steps", "walked", "walking"]
    static let workoutWords = ["workout", "workouts", "exercise", "exercised", "gym"]
    /// Days shown when the question names no period.
    public static let defaultDays = 7

    /// The Apple Health category a question is about, if any.
    public static func kind(of question: String) -> ObservationKind? {
        let words = " " + question.lowercased().components(separatedBy: CharacterSet.letters.inverted)
            .filter { !$0.isEmpty }.joined(separator: " ") + " "
        if stepWords.contains(where: { words.contains(" \($0) ") }) { return .steps }
        if workoutWords.contains(where: { words.contains(" \($0) ") }) { return .workout }
        return nil
    }

    /// "Past seven or eight days" → 8: the largest number in the few words before "days".
    static func daysAsked(_ question: String) -> Int? {
        let numbers = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                       "ten": 10, "eleven": 11, "twelve": 12, "fourteen": 14, "thirty": 30]
        let tokens = question.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        guard let i = tokens.firstIndex(where: { $0 == "days" }) else {
            if tokens.contains("month") { return 30 }
            return tokens.contains("week") ? 7 : nil
        }
        let values = tokens[max(0, i - 4)..<i].compactMap { Int($0) ?? numbers[$0] }
        return values.max().map { min(max($0, 1), 31) }
    }

    public static func reply(_ kind: ObservationKind, question: String, context: HealthContext?,
                             query: RecordQuery, today: LocalDay) -> AskReply {
        let noun = kind == .steps ? "steps" : "workouts"
        guard let context, context.enabled.contains(kind) else {
            let line = "\(noun.capitalizedFirst) come from Apple Health, which isn't connected for \(noun) yet."
            let next = "Connect it and ALBERT reads them on this iPhone, labelled as imported."
            var r = AskReply(kind: .noData, lines: [line, next], sources: [], spoken: [line, next])
            r.connectHealth = kind
            return r
        }
        // The period asked for, or the last week.
        let through = query.through ?? today
        let from: LocalDay
        let label: String
        // A number of days said outright ("past seven or eight days") wins
        // over a looser word in the same question ("this week").
        if let n = daysAsked(question), question.lowercased().contains("day") {
            from = through.adding(days: -(n - 1)); label = "Last \(n) days"
        } else if let f = query.from, query.periodLabel != nil {
            from = f; label = query.periodLabel ?? "That period"
        } else {
            let n = daysAsked(question) ?? defaultDays
            from = through.adding(days: -(n - 1)); label = "Last \(n) days"
        }
        let records = context.records.filter { $0.kind == kind && $0.day >= from && $0.day <= through }
            .sorted { $0.start > $1.start }
        guard !records.isEmpty else {
            let line = "Apple Health shared no \(noun) for \(label.lowercased())."
            return AskReply(kind: .noData, lines: [line], sources: [], spoken: [line])
        }
        var lines: [String] = []
        if kind == .steps {
            let avg = records.reduce(0) { $0 + $1.value } / Double(records.count)
            lines.append("\(label): \(Int(avg.rounded()).formatted()) steps a day on average, over \(records.count) \(records.count == 1 ? "day" : "days") with data.")
            for r in records {
                lines.append("\(dayText(r.day)) · \(Int(r.value).formatted()) steps\(r.sourceName.isEmpty ? "" : " · \(r.sourceName)")")
            }
            let span = through.days(since: from) + 1
            if records.count < span {
                let gap = span - records.count
                lines.append("\(gap) \(gap == 1 ? "day has" : "days have") no steps from Apple Health.")
            }
        } else {
            let minutes = records.reduce(0) { $0 + $1.value }
            lines.append("\(label): \(records.count) \(records.count == 1 ? "workout" : "workouts"), \(Int(minutes.rounded())) minutes in all.")
            for r in records.prefix(10) {
                lines.append("\(dayText(r.day)) · \(r.detail.isEmpty ? "Workout" : r.detail) · \(Int(r.value.rounded())) min\(r.sourceName.isEmpty ? "" : " · \(r.sourceName)")")
            }
        }
        lines.append("Imported from Apple Health, as recorded there. Not confirmed by you.")
        return AskReply(kind: .answer, lines: lines, sources: [], spoken: [lines[0], "These are imported from Apple Health."])
    }

    static func dayText(_ day: LocalDay) -> String {
        guard let d = day.date(hour: 12, minute: 0, in: .current) else { return day.description }
        return d.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}
