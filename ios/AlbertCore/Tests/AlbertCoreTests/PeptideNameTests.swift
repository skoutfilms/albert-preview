import Foundation
import Testing
@testable import AlbertCore

// Questions the way people talk about their peptides. Fictional records.
@Suite struct PeptideNameTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 11, 24)
    func at(_ d: Int) -> Date { LocalDay(2026, 11, d).date(hour: 9, minute: 0, in: z)! }
    func dose(_ id: String, _ name: String, _ d: Int, _ amt: String = "1 mg") -> RecordItem {
        RecordItem(id: id, kind: .dose, date: at(d), title: name, detail: "\(amt) · Left abdomen")
    }
    var record: [RecordItem] {
        [dose("r1", "Retatrutide", 18, "2 mg"), dose("r2", "Retatrutide", 21, "2 mg"),
         dose("t1", "Tesamorelin", 23), dose("b1", "BPC-157", 20, "250 mcg"), dose("tb", "TB-500", 20, "2 mg"),
         dose("g1", "GHK-Cu", 19, "1 mg"), dose("s1", "Semaglutide", 10, "0.5 mg"),
         RecordItem(id: "sup", kind: .supplement, date: at(22), title: "Magnesium", detail: "400 mg")]
    }
    func ids(_ s: String) -> [String] {
        let q = RecordQuery.parse(s, today: today)
        return q.run(record, zone: z).map(\.id)
    }
    func latest(_ s: String) -> String? {
        let q = RecordQuery.parse(s, today: today)
        return q.answer(q.run(record, zone: z))?.id
    }

    @Test func shortNamesFindTheFullName() {
        #expect(latest("When was my last Reta?") == "r2")
        #expect(latest("when was the last time I took reta") == "r2")
        #expect(latest("last tesa") == "t1")
        #expect(Set(ids("tirz")).isEmpty)
    }

    @Test func dictationSpellingsAndBrandNames() {
        #expect(latest("when was my last reta true tide") == "r2")
        #expect(Set(ids("ozempic")) == ["s1"])
        #expect(Set(ids("BPC 157")) == ["b1"])
        #expect(Set(ids("bpc157")) == ["b1"])
    }

    @Test func aBlendFindsItsPartsLoggedTogether() {
        #expect(Set(ids("how much wolverine have I had")) == ["b1", "tb"])
    }

    @Test func aBlendEntryIsFoundByItsOwnName() {
        let items = [dose("w", "Wolverine blend", 22)]
        let q = RecordQuery.parse("wolverine", today: today)
        #expect(q.run(items, zone: z).map(\.id) == ["w"])
    }

    @Test func copperFindsGHKCuAndSaysItCouldMeanMore() {
        let q = RecordQuery.parse("when did I last take copper", today: today)
        #expect(q.answer(q.run(record, zone: z))?.id == "g1")
        #expect(q.explanation.contains("“copper” = GHK-Cu, or anything named “copper”"))
    }

    var withBlend: [RecordItem] {
        record + [dose("w1", "Wolverine", 22, "500 mcg"),
                  RecordItem(id: "cu", kind: .supplement, date: at(22), title: "Copper", detail: "2 mg")]
    }

    @Test func aNameThatFitsSeveralEntriesAsksWhichOne() {
        let q = RecordQuery.parse("how much wolverine have I had", today: today)
        #expect(q.choices(q.run(withBlend, zone: z)) == ["BPC-157", "TB-500", "Wolverine"])
        let c = RecordQuery.parse("my last copper", today: today)
        #expect(c.choices(c.run(withBlend, zone: z)) == ["Copper", "GHK-Cu"])
    }

    @Test func pickingAnEntryNarrowsToIt() {
        var q = RecordQuery.parse("my last copper", today: today)
        q.entry = "GHK-Cu"
        #expect(q.run(withBlend, zone: z).map(\.id) == ["g1"])
        #expect(q.answer(q.run(withBlend, zone: z))?.id == "g1")
        #expect(q.choices(q.run(withBlend, zone: z)) == nil)
        #expect(q.explanation.contains("Only “GHK-Cu”"))
    }

    @Test func nothingToAskWhenOneEntryFits() {
        let q = RecordQuery.parse("my last reta", today: today)
        #expect(q.choices(q.run(withBlend, zone: z)) == nil)
        // Plain words never ask.
        let m = RecordQuery.parse("magnesium or copper", today: today)
        #expect(m.choices(m.run([RecordItem(id: "a", kind: .supplement, date: at(1), title: "Magnesium", detail: "")], zone: z)) == nil)
    }

    @Test func theFullNameNeverBringsInAnAmbiguousNickname() {
        let q = RecordQuery.parse("ghk-cu", today: today)
        #expect(Set(q.run(withBlend, zone: z).map(\.id)) == ["g1"])
    }

    @Test func glowCouldBeASpaCocktailToo() {
        #expect(PeptideNames.meaning(of: "glow") == "GLOW (GHK-Cu + BPC-157 + TB-500), or anything named “glow”")
    }

    @Test func theChipSaysHowANicknameWasRead() {
        let q = RecordQuery.parse("my last reta", today: today)
        #expect(q.explanation.contains("“reta” = Retatrutide"))
        #expect(RecordQuery.parse("wolverine", today: today).explanation.contains("“wolverine” = Wolverine (BPC-157 + TB-500)"))
    }

    @Test func unknownWordsStillMatchPlainly() {
        #expect(Set(ids("magnesium")) == ["sup"])
        #expect(PeptideNames.meaning(of: "magnesium") == nil)
    }

    @Test func everyAliasIsLowercaseAndNamesOnly() {
        for n in PeptideNames.all {
            #expect(n.aliases.contains { PeptideNames.compact($0) == PeptideNames.compact(n.canonical) }, "\(n.canonical) lacks its own name")
            for a in n.aliases { #expect(a == a.lowercased()) }
        }
    }
}
