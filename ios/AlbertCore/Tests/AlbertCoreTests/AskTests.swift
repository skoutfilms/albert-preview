import Foundation
import Testing
@testable import AlbertCore

// Ask ALBERT conversations over a fictional record.
@Suite struct AskTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 11, 24)
    func at(_ m: Int, _ d: Int, _ h: Int = 9) -> Date { LocalDay(2026, m, d).date(hour: h, minute: 0, in: z)! }
    func lab(_ id: String, _ key: String, _ name: String, _ m: Int, _ d: Int, _ v: Decimal, _ u: String) -> RecordItem {
        RecordItem(id: id, kind: .lab, date: at(m, d), title: name, detail: "\(v) \(u) · Sample \(m)/\(d) labs",
                   measure: RecordMeasure(key: key, name: name, value: v, unit: u))
    }
    func dose(_ id: String, _ name: String, _ m: Int, _ d: Int, _ site: String) -> RecordItem {
        RecordItem(id: id, kind: .dose, date: at(m, d), title: name, detail: "2 mg · \(site)", keywords: [site])
    }
    func weight(_ id: String, _ m: Int, _ d: Int, _ v: Decimal) -> RecordItem {
        RecordItem(id: id, kind: .weight, date: at(m, d), title: "Weight", detail: "\(v) lb",
                   measure: RecordMeasure(key: "weight", name: "Weight", value: v, unit: "lb"))
    }
    var record: [RecordItem] {
        [lab("t1", "testosteroneTotal", "Total testosterone", 7, 16, 512, "ng/dL"),
         lab("t2", "testosteroneTotal", "Total testosterone", 10, 20, 640, "ng/dL"),
         lab("f1", "testosteroneFree", "Free testosterone", 7, 16, 85.2, "pg/mL"),
         dose("d1", "Retatrutide", 11, 14, "Left thigh"), dose("d2", "Retatrutide", 11, 21, "Right abdomen"),
         dose("d3", "Tesamorelin", 11, 23, "Left thigh"),
         weight("w1", 9, 1, 204), weight("w2", 11, 22, 199.2),
         // A photo of a lab report whose values were never confirmed.
         RecordItem(id: "doc", kind: .document, date: at(11, 20), title: "Estradiol lab photo", detail: "JPEG image · 2.5 MB")]
    }
    func ask(_ q: String, after prev: AskTurn? = nil, schedule: [AskScheduleLine] = []) -> AskTurn {
        let (query, reply) = AskEngine.reply(to: q, after: prev, items: record, schedule: schedule, today: today, zone: z)
        return AskTurn(id: (prev?.id ?? 0) + 1, question: q, query: query, reply: reply)
    }

    @Test func aLatestValueIsAnsweredWithItsSource() {
        let t = ask("What's my current testosterone?")
        #expect(t.reply.kind == .answer)
        #expect(t.reply.lines.first == "Your most recent total testosterone is 640 ng/dL.")
        #expect(t.reply.sources.map(\.id).contains("t2"))
        #expect(t.reply.spoken.first == "Your most recent total testosterone is 640 nanograms per deciliter.")
    }

    @Test func andTheTimeBeforeThat() {
        let first = ask("my last total testosterone")
        let next = ask("and the time before that?", after: first)
        #expect(next.reply.sources.map(\.id) == ["t1"])
        #expect(next.reply.lines.first == "Before that, your total testosterone is 512 ng/dL.")
        let again = ask("and before that", after: next)
        #expect(again.reply.lines == ["That's the earliest one in your record."])
    }

    @Test func whatAboutFollowsTheSameKindOfQuestion() {
        let first = ask("my last total testosterone")
        let next = ask("what about free testosterone?", after: first)
        #expect(next.query?.intent == .latest)
        #expect(next.reply.sources.map(\.id) == ["f1"])
    }

    @Test func lastUseOfASite() {
        let t = ask("When did I last use my left thigh?")
        #expect(t.reply.sources.first?.id == "d3")
        #expect(t.reply.lines == ["Your most recent Tesamorelin dose was 2 mg in the left thigh.", "Logged on November 23, 2026."])
    }

    @Test func nicknamesAndHonestNoData() {
        #expect(ask("when was my last reta").reply.sources.first?.id == "d2")
        let none = ask("when was my last bpc")
        #expect(none.reply.kind == .noData)
        #expect(none.reply.lines == ["There's no BPC-157 in your record."])
    }

    @Test func anUnconfirmedDocumentValueNeverBecomesAnAnswer() {
        let t = ask("what's my latest estradiol?")
        #expect(t.reply.kind == .noData)
        #expect(t.reply.lines.first == "Nothing confirmed in your record answers that yet.")
        // The photo is named as a file, never as a value or a measurement.
        #expect(!t.reply.lines.joined().contains("JPEG"))
        #expect(t.reply.sources.allSatisfy { $0.kind == .document && $0.measure == nil })
    }

    @Test func aMisheardNameCorrectedByTheUser() {
        // Dictation heard "read a true tide"; the person fixes it before sending.
        #expect(ask("when was my last read a true tide").reply.kind == .noData)
        #expect(ask("when was my last reta true tide").reply.sources.first?.id == "d2")
    }

    @Test func aTypoOffersTheClosestNamesInsteadOfGuessing() {
        let t = ask("when was my last tesamorlin")
        #expect(t.reply.kind == .noData)
        #expect(t.reply.choices == ["Tesamorelin"])
        #expect(t.reply.lines.last == "The closest name in your record is Tesamorelin.")
    }

    @Test func nothingCloseMeansNoOffer() {
        #expect(ask("when was my last zinc").reply.choices.isEmpty)
    }

    @Test func todaysSchedule() {
        let t = ask("What's due today?", schedule: [AskScheduleLine(name: "Tesamorelin", amount: "1 mg", logged: false, time: "10:00 PM"),
                                                   AskScheduleLine(name: "Retatrutide", amount: "2 mg", logged: true)])
        #expect(t.reply.kind == .schedule)
        #expect(t.reply.lines == ["One due today: Tesamorelin 1 mg at 10:00 PM.", "Already logged: Retatrutide."])
        #expect(ask("what's due", schedule: []).reply.lines == ["Nothing is scheduled for today."])
    }

    @Test func comparisonsAreArithmeticOnly() {
        let t = ask("compare my weight since September")
        #expect(t.reply.lines.first == "Weight: 204 lb on Sep 1, 2026, then 199.2 lb on Nov 22, 2026 (−4.8 lb).")
    }

    @Test func showMeTheSources() {
        let first = ask("my last weight")
        let next = ask("show me the sources", after: first)
        #expect(next.reply.kind == .sources)
        #expect(next.reply.sources.map(\.id) == first.reply.sources.map(\.id))
    }

    @Test func noAnswerJudges() {
        let lines = [ask("What's my current testosterone?"), ask("compare my weight since September"), ask("weight")]
            .flatMap { $0.reply.lines + $0.reply.spoken }.joined(separator: " ").lowercased()
        for w in ["normal", "high", "low", "good", "great", "should", "recommend", "improv", "better", "worse"] {
            #expect(lines.range(of: "\\b\(w)", options: .regularExpression) == nil, "contains \(w)")
        }
    }

    @Test func answersAreFast() {
        var big: [RecordItem] = []
        for i in 0..<5000 { big.append(dose("x\(i)", "Retatrutide", 1 + i % 11, 1 + i % 27, "Left thigh")) }
        let start = Date()
        _ = AskEngine.reply(to: "when was my last reta", after: nil, items: big, schedule: [], today: today, zone: z)
        #expect(Date().timeIntervalSince(start) < 0.5)
    }
}
