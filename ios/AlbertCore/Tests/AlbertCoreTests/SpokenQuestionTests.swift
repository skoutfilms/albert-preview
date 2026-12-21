import Foundation
import Testing
@testable import AlbertCore

// Questions as people say them out loud, and as keyboard dictation types
// them: full sentences, "what is", capital letters, a question mark.

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 22)
private func at(_ m: Int, _ d: Int) -> Date { LocalDay(2026, m, d).date(hour: 12, minute: 0, in: zone)! }
private func lab(_ id: String, _ marker: String, _ m: Int, _ d: Int, _ v: Decimal, _ unit: String) -> RecordItem {
    let mk = LabCatalog.marker(marker)!
    return RecordItem(id: id, kind: .lab, date: at(m, d), title: mk.name, detail: "\(v) \(unit) · Sample labs",
                      keywords: mk.searchPhrases, sources: [.fromDocument],
                      measure: RecordMeasure(key: marker, name: mk.name, value: v, unit: unit))
}
private let record: [RecordItem] = [
    lab("tj", "testosteroneTotal", 7, 16, 512, "ng/dL"),
    lab("fj", "testosteroneFree", 7, 16, 85.2, "pg/mL"),
    lab("to", "testosteroneTotal", 10, 20, 640, "ng/dL"),
    lab("pj", "psa", 7, 16, 0.4, "ng/mL"),
    RecordItem(id: "w", kind: .weight, date: at(11, 20), title: "Weight", detail: "199 lb",
               measure: RecordMeasure(key: "weight", name: "Weight", value: 199, unit: "lb")),
]

@Suite struct SpokenQuestionTests {
    func q(_ s: String) -> RecordQuery { RecordQuery.parse(s, today: today) }
    func answer(_ s: String) -> [String] { let query = q(s); return query.answers(query.run(record, zone: zone)).map(\.id) }

    @Test func currentMeansTheMostRecentOfEachTest() {
        for s in ["What's my current testosterone level?", "What’s my current testosterone level?",
                  "What is my current testosterone level", "my testosterone right now",
                  "Show my last testosterone result", "latest testosterone", "what is my most recent testosterone"] {
            let query = q(s)
            #expect(query.intent == .latest, "\(s)")
            #expect(query.terms == ["testosterone"], "\(s) → \(query.terms)")
            // Total from October, and free from July: the latest of each, never a mix-up.
            #expect(Set(answer(s)) == ["to", "fj"], "\(s)")
        }
    }

    @Test func oneTestOneAnswer() {
        #expect(answer("current total testosterone") == ["to"])
        #expect(answer("What was my last PSA?") == ["pj"])
        #expect(answer("current weight") == ["w"])
    }

    @Test func lastStillMeansAPeriodOrACountWhenItShould() {
        #expect(q("my last week of doses").intent != .latest || q("my last week of doses").from != nil)
        #expect(q("my last week of doses").from == today.adding(days: -13))
        #expect(q("my last 3 weigh-ins").limit == 3)
        #expect(q("testosterone last month").periodLabel == "October 2026")
    }

    @Test func dictationNoiseIsHarmless() {
        // Capitals, a trailing question mark, "please", "can you show me".
        let query = q("Can you show me my current Testosterone level please?")
        #expect(query.intent == .latest && query.terms == ["testosterone"])
    }
}

private let weights: [RecordItem] = (0..<6).map { i in
    RecordItem(id: "w\(i)", kind: .weight, date: LocalDay(2026, 6 + i, 1).date(hour: 8, minute: 0, in: zone)!,
               title: "Weight", detail: "\(210 - i * 2) lb",
               measure: RecordMeasure(key: "weight", name: "Weight", value: Decimal(210 - i * 2), unit: "lb"))
}

@Suite struct TrendQuestionTests {
    func q(_ s: String) -> RecordQuery { RecordQuery.parse(s, today: today) }

    @Test func aTrendIsFirstAndLastOverThePeriod() {
        for s in ["What's my current weight trends?", "weight trend", "how is my weight trending",
                  "my weight over time", "weight progress since July"] {
            let query = q(s)
            #expect(query.intent == .compare, "\(s)")
            #expect(query.kinds == [.weight] && query.terms.isEmpty, "\(s) → \(query.kinds) \(query.terms)")
        }
        let query = q("What's my current weight trends?")
        let c = query.comparisons(query.run(weights, zone: zone))
        #expect(c.first?.first.id == "w0" && c.first?.last.id == "w5")
        #expect(c.first?.differenceText == "−10 lb")
        #expect(c.first?.count == 6)
    }

    @Test func aWordNoRecordContainsIsSetAsideAndShown() {
        let query = q("weight numbers chart please")
        #expect(query.run(weights, zone: zone).isEmpty)
        let relaxed = query.settingAsideUnknownWords(weights, zone: zone)
        #expect(relaxed?.run(weights, zone: zone).count == 6)
        #expect(relaxed?.ignored == ["chart"])
        #expect(relaxed?.explanation.contains("Ignored “chart”") == true)
    }

    @Test func settingAsideNeverWidensToEverything() {
        // Every word unknown and nothing else specific: still nothing, honestly.
        #expect(q("tirzepatide").settingAsideUnknownWords(weights, zone: zone) == nil)
        // A word that exists somewhere is never set aside.
        #expect(q("weight 999").settingAsideUnknownWords(weights, zone: zone)?.ignored == ["999"])
    }
}

@Suite struct WeighQuestionTests {
    @Test(arguments: ["How much do I weigh", "How much do I weigh?", "what do I weigh", "What's my weight?", "how heavy am i"])
    func askingYourWeightIsTheLatestWeighIn(_ s: String) {
        let q = RecordQuery.parse(s, today: today)
        #expect(q.intent == .latest)
        #expect(q.kinds == [.weight])
        #expect(q.terms.isEmpty)
    }
}
