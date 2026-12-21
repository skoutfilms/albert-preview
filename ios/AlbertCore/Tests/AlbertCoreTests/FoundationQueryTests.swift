import Foundation
import Testing
@testable import AlbertCore

// The questions the Personal Intelligence Layer dossier uses as its bar,
// asked of a small fictional record. Every answer must come from records.

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 22)
private func at(_ m: Int, _ d: Int, _ h: Int = 9) -> Date { LocalDay(2026, m, d).date(hour: h, minute: 0, in: zone)! }
private func measured(_ id: String, _ kind: RecordKind, _ key: String, _ title: String, _ date: Date, _ v: Decimal, _ unit: String,
                      keywords: [String] = [], comparator: String = "") -> RecordItem {
    RecordItem(id: id, kind: kind, date: date, title: title, detail: "\(v) \(unit)", keywords: keywords,
               sources: [.fromDocument],
               measure: RecordMeasure(key: key, name: title, value: v, unit: unit, comparator: comparator))
}
private func lab(_ id: String, _ marker: String, _ date: Date, _ v: Decimal, _ unit: String, doc: String) -> RecordItem {
    let m = LabCatalog.marker(marker)!
    return measured(id, .lab, marker, m.name, date, v, unit, keywords: m.searchPhrases + [doc, "Quest Diagnostics"])
}

private let record: [RecordItem] = [
    .init(id: "r1", kind: .dose, date: at(7, 2), title: "Sample Retatrutide", detail: "2 mg · Left thigh", keywords: ["left thigh"]),
    .init(id: "r2", kind: .dose, date: at(7, 9), title: "Sample Retatrutide", detail: "2 mg · Right thigh", keywords: ["right thigh"]),
    .init(id: "r3", kind: .dose, date: at(8, 20), title: "Sample Retatrutide", detail: "4 mg · Left abdomen", keywords: ["left abdomen"]),
    .init(id: "b1", kind: .dose, date: at(11, 18), title: "Sample BPC", detail: "250 mcg · Left thigh", keywords: ["left thigh"]),
    .init(id: "z1", kind: .supplement, date: at(11, 20), title: "Zinc", detail: "25 mg"),
    .init(id: "z2", kind: .supplement, date: at(7, 15), title: "Zinc", detail: "25 mg"),
    measured("w1", .weight, "weight", "Weight", at(7, 1), 204, "lb"),
    measured("w2", .weight, "weight", "Weight", at(7, 20), 200.5, "lb"),
    measured("w3", .weight, "weight", "Weight", at(10, 30), 194, "lb"),
    lab("tj", "testosteroneTotal", at(7, 16, 12), 512, "ng/dL", doc: "Sample July labs"),
    lab("fj", "testosteroneFree", at(7, 16, 12), 85.2, "pg/mL", doc: "Sample July labs"),
    lab("ej", "estradiol", at(7, 16, 12), 31, "pg/mL", doc: "Sample July labs"),
    lab("to", "testosteroneTotal", at(10, 20, 12), 640, "ng/dL", doc: "Sample October labs"),
    measured("bfm", .measurement, "bodyFatPercent", "Body fat", at(3, 14, 12), 24.1, "%", keywords: ["Sample InBody March", "inbody"]),
    measured("bfo", .measurement, "bodyFatPercent", "Body fat", at(10, 5, 12), 20.3, "%", keywords: ["Sample InBody October", "inbody"]),
    .init(id: "doc-j", kind: .document, date: at(7, 16, 12), title: "Sample July labs", detail: "PDF"),
    .init(id: "doc-i", kind: .document, date: at(10, 5, 12), title: "Sample InBody October", detail: "Photo"),
]

@Suite struct FoundationQueryTests {
    func q(_ s: String) -> RecordQuery { RecordQuery.parse(s, today: today).resolved(in: record, today: today, zone: zone) }
    func ids(_ s: String) -> [String] { q(s).run(record, zone: zone).map(\.id) }

    @Test func twoTestsJoinedByAndMeanEither() {
        #expect(Set(ids("Show me my testosterone and free testosterone across 2026")) == ["tj", "fj", "to"])
        #expect(Set(ids("testosterone and estradiol in july")) == ["tj", "fj", "ej"])
        #expect(q("testosterone and estradiol").explanation.contains("or"))
    }

    @Test func dosesAndLabValuesInOneQuestion() {
        let query = q("retatrutide doses and testosterone since July")
        #expect(query.kinds == [.dose] && query.terms == ["retatrutide"])
        #expect(query.alternatives == [RecordClause(terms: ["testosterone"])])
        #expect(Set(query.run(record, zone: zone).map(\.id)) == ["r1", "r2", "r3", "tj", "fj", "to"])
    }

    @Test func lastTimeAcrossDosesAndMetrics() {
        let left = q("When did I last use my left thigh for anything?")
        #expect(left.answer(left.run(record, zone: zone))?.id == "b1")
        let zinc = q("last time I logged zinc")
        #expect(zinc.answer(zinc.run(record, zone: zone))?.id == "z1")
        let t = q("when was my last testosterone")
        #expect(t.answer(t.run(record, zone: zone))?.id == "to")
        let inj = q("when did I last inject retatrutide")
        #expect(inj.kinds == [.dose])
        #expect(inj.answer(inj.run(record, zone: zone))?.id == "r3")
    }

    @Test func whatLabsFromQuest() {
        #expect(Set(ids("What labs do I have from Quest?")) == ["tj", "fj", "ej", "to"])
    }

    @Test func compareTwoScans() {
        let query = q("Compare my March and October InBody scans")
        #expect(query.intent == .compare)
        #expect(query.kinds.isEmpty)      // the values from the scans, not the files
        let c = query.comparisons(query.run(record, zone: zone))
        #expect(c.count == 1)
        #expect(c[0].first.id == "bfm" && c[0].last.id == "bfo")
        #expect(c[0].differenceText == "−3.8 %")
    }

    @Test func versusComparesTwoSubjects() {
        let query = q("weight vs testosterone july to october")
        #expect(query.intent == .compare)
        #expect(Set(query.comparisons(query.run(record, zone: zone)).map(\.name)) == ["Weight", "Total testosterone", "Free testosterone"])
    }

    @Test func aPeriodFromTheFirstDoseOfSomething() {
        let query = q("Summarize everything I logged in the 30 days after I started retatrutide")
        #expect(query.intent == .summary)
        #expect(query.from == LocalDay(2026, 7, 2) && query.through == LocalDay(2026, 7, 31))
        #expect(query.periodLabel?.hasPrefix("30 days from") == true)
        #expect(query.periodLabel?.contains("retatrutide") == true)
        let results = query.run(record, zone: zone)
        // Every kind of record in that window, not only retatrutide.
        #expect(Set(results.map(\.id)) == ["r1", "r2", "z2", "w2", "tj", "fj", "ej", "doc-j"])
        let s = query.summary(results)
        #expect(s.first { $0.kind == .lab }?.count == 3)
        #expect(s.first { $0.kind == .dose }?.titles.first?.0 == "Sample Retatrutide")
    }

    @Test func sinceAndBeforeAStart() {
        let since = q("weight since I started retatrutide")
        #expect(since.from == LocalDay(2026, 7, 2) && since.through == today)
        #expect(Set(since.run(record, zone: zone).map(\.id)) == ["w2", "w3"])
        let before = q("weight before I started retatrutide")
        #expect(before.through == LocalDay(2026, 7, 1))
        #expect(before.run(record, zone: zone).map(\.id) == ["w1"])
    }

    @Test func anAnchorThatIsNotInTheRecordFindsNothingAndSaysSo() {
        let query = q("everything after I started tirzepatide")
        #expect(query.run(record, zone: zone).isEmpty)
        #expect(query.periodLabel == "No “tirzepatide” on record")
    }

    @Test func aComparisonShowsTheMeasureNotTheDetail() {
        #expect(RecordMeasure(key: "psa", name: "PSA", value: 0.1, unit: "ng/mL", comparator: "<").display == "<0.1 ng/mL")
    }
}

@Suite struct ReadingGroupingTests {
    @Test func bloodPressureReadsAsOneReading() {
        let t = Date(timeIntervalSince1970: 1_790_000_000)
        func v(_ id: String, _ key: String, _ value: Decimal, _ unit: String, _ when: Date = t) -> RecordItem {
            RecordItem(id: id, kind: .vital, date: when, title: key, detail: "\(value) \(unit) · entered by hand",
                       measure: RecordMeasure(key: key, name: key, value: value, unit: unit))
        }
        let items = [v("s", "bpSystolic", 128, "mmHg"), v("d", "bpDiastolic", 82, "mmHg"), v("p", "pulse", 64, "bpm"),
                     v("s2", "bpSystolic", 131, "mmHg", t.addingTimeInterval(-86_400)),
                     RecordItem(id: "w", kind: .weight, date: t.addingTimeInterval(-60), title: "Weight", detail: "200 lb")]
        let grouped = RecordGrouping.readings(items)
        #expect(grouped.map(\.id) == ["s", "s2", "w"])
        #expect(grouped[0].title == "Blood pressure")
        #expect(grouped[0].detail == "128/82 mmHg · pulse 64 bpm · entered by hand")
        // A lone systolic stays as it is.
        #expect(grouped[1].title == "bpSystolic")
    }
}
