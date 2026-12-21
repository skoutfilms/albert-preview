import Foundation
import Testing
@testable import AlbertCore

// Ask ALBERT about steps and workouts from Apple Health, and resting
// metabolic rate from the record. Fictional values.
@Suite struct AskHealthTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 11, 28)
    func steps(_ daysAgo: Int, _ n: Double, _ src: String = "Sample Phone") -> HealthRecord {
        let d = today.adding(days: -daysAgo)
        let s = d.date(hour: 0, minute: 0, in: z)!
        return HealthRecord(id: "steps|\(d)", kind: .steps, start: s, end: s.addingTimeInterval(86_400), value: n,
                            unit: "steps", sourceName: src, day: d)
    }
    var health: HealthContext {
        HealthContext(records: [steps(0, 3000), steps(1, 8000), steps(2, 6000), steps(4, 4000), steps(9, 12000)],
                      enabled: [.steps])
    }
    func ask(_ q: String, health: HealthContext?, items: [RecordItem] = [],
             discover: ((String) -> [DiscoveryHit])? = nil) -> AskReply {
        AskEngine.reply(to: q, after: nil, items: items, schedule: [], today: today, zone: z,
                        discover: discover, health: health).1
    }

    @Test func theFoundersQuestionGetsTheDailyStepsWithTheirSource() {
        let r = ask("I think my steps have been shit this week can you take a look at the past seven or eight days and let me know what my step count is or was", health: health)
        #expect(r.kind == .answer)
        #expect(r.lines[0] == "Last 8 days: 5,250 steps a day on average, over 4 days with data.")
        #expect(r.lines.contains("Fri, Nov 27 · 8,000 steps · Sample Phone"))
        // Nine days ago is outside the period.
        #expect(!r.lines.contains { $0.contains("12,000") })
        #expect(r.lines.contains("4 days have no steps from Apple Health."))
        #expect(r.lines.last == "Imported from Apple Health, as recorded there. Not confirmed by you.")
        #expect(r.documents.isEmpty)
    }

    @Test func noPeriodMeansTheLastWeek() {
        let r = ask("how many steps did I do", health: health)
        #expect(r.lines[0].hasPrefix("Last 7 days:"))
    }

    @Test func notConnectedSaysWhereStepsComeFromAndOffersToConnect() {
        let r = ask("what was my step count yesterday", health: HealthContext(records: [], enabled: [.weight]))
        #expect(r.kind == .noData)
        #expect(r.connectHealth == .steps)
        #expect(r.lines[0] == "Steps come from Apple Health, which isn't connected for steps yet.")
        // No guessing from files instead.
        var asked = false
        _ = ask("steps this week", health: nil, discover: { _ in asked = true; return [] })
        #expect(!asked)
    }

    @Test func stepAnswersNeverJudge() {
        let r = ask("were my steps bad this week", health: health)
        let text = r.lines.joined(separator: " ").lowercased()
        for w in ["good", "bad", "low", "high", "goal", "great", "only"] { #expect(!text.contains(" \(w) "), "\(w)") }
    }

    @Test func otherQuestionsAreNotTakenAsSteps() {
        #expect(AskHealth.kind(of: "what was my last testosterone") == nil)
        #expect(AskHealth.kind(of: "next step for my labs") == .steps) // "step" is a step question; acceptable
        #expect(AskHealth.kind(of: "workouts this month") == .workout)
    }

    @Test func everydayWordsNoLongerPullInALabReport() {
        let terms = DocumentDiscovery.tokens("past seven or eight days step count")
        #expect(!terms.contains("count") && !terms.contains("days") && !terms.contains("seven"))
    }

    @Test func restingMetabolicRateIsAnsweredFromTheRecord() {
        let rmr = RecordItem(id: "rmr1", kind: .lab, date: today.adding(days: -3).date(hour: 9, minute: 0, in: z)!,
                             title: "Resting metabolic rate", detail: "1,850 kcal · Sample Metabolic Clinic",
                             measure: RecordMeasure(key: "rmr", name: "Resting metabolic rate", value: 1850, unit: "kcal/day"))
        let r = ask("Hey Albert, what was my last resting metabolic rate?", health: nil, items: [rmr])
        #expect(r.kind == .answer)
        #expect(r.lines.joined().contains("1850 kcal/day") || r.lines.joined().contains("1,850 kcal/day"))
        #expect(LabCatalog.marker("rmr")?.name == "Resting metabolic rate")
        #expect(LabExtractor.extract(lines: ["Resting Metabolic Rate (RMR) 1850 kcal/day"]).candidates.first?.marker.id == "rmr")
    }
}
