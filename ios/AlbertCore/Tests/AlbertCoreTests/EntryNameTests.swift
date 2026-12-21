import Testing
@testable import AlbertCore

@Suite struct EntryNameTests {
    @Test func longCapitalWordsAreOfferedTidied() {
        #expect(EntryName.tidied("RETATRUTIDE / Elora") == "Retatrutide / Elora")
        #expect(EntryName.tidied("TESAMORELIN") == "Tesamorelin")
    }

    @Test func shortCodesAndTidyNamesAreLeftAlone() {
        for name in ["BPC-157", "TB-500", "GHK-Cu", "NAD+", "MOTS-c", "Triple Agonist/Eloralintide Blend 20/5mg", "Tesamorelin"] {
            #expect(EntryName.tidied(name) == nil, "\(name)")
        }
    }

    @Test func aRenamedBlendIsStillFoundByItsNicknames() {
        let text = "triple agonist/eloralintide blend 20/5mg"
        #expect(PeptideNames.matches("reta", in: text))
        #expect(PeptideNames.matches("elora", in: text))
        #expect(PeptideNames.matches("retatrutide", in: "retatrutide / elora"))
        #expect(PeptideNames.matches("eloralintide", in: "retatrutide / elora"))
    }
}
