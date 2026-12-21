import Foundation
import Testing
@testable import AlbertCore

// "How many days have I been skipping …": the question words are not part of
// the name, and the answer is read against the last logged dose.
@Suite("Ask: skips")
struct AskSkipTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 12, 9)
    func at(_ d: Int) -> Date { LocalDay(2026, 12, d).date(hour: 12, minute: 0, in: z)! }
    var record: [RecordItem] {
        [RecordItem(id: "d1", kind: .dose, date: at(1), title: "Sample Peptide 2", detail: "1 mg"),
         RecordItem(id: "d0", kind: .dose, date: at(1), title: "Sample Peptide 1", detail: "1 mg")]
            + (2...9).map { RecordItem(id: "s\($0)", kind: .skip, date: at($0), title: "Sample Peptide 2", detail: "Skipped") }
    }
    func ask(_ q: String, _ items: [RecordItem]? = nil) -> (RecordQuery?, AskReply) {
        AskEngine.reply(to: q, after: nil, items: items ?? record, schedule: [], today: today, zone: z)
    }

    @Test(arguments: ["How many days have i been skipping Sample Peptide 2?",
                      "How many days have I skipped Sample Peptide 2",
                      "how many days have i been off Sample Peptide 2",
                      "How long have I been off of Sample Peptide 2?"])
    func skipQuestionsFindTheSkips(_ question: String) {
        let (q, r) = ask(question)
        #expect(q?.kinds == [.skip])
        #expect(q?.terms == ["sample", "peptide", "2"])
        #expect(r.kind == .answer)
        #expect(r.sources.allSatisfy { $0.kind == .skip && $0.title == "Sample Peptide 2" })
    }

    @Test func theCountIsReadAgainstTheLastDose() {
        let (_, r) = ask("How many days have I been skipping Sample Peptide 2?")
        #expect(r.lines.first == "8 skips.")
        #expect(r.lines.last == "Your last Sample Peptide 2 dose logged was Dec 1, 2026. Since then: 8 skips, the newest Dec 9, 2026.")
    }

    @Test func noDoseLoggedIsSaidPlainly() {
        let items = record.filter { $0.id != "d1" }
        let (_, r) = ask("How many times did I skip Sample Peptide 2", items)
        #expect(r.lines.last == "No Sample Peptide 2 dose is logged in your record.")
    }

    @Test func anEntryInTheRecordIsNeverSaidToBeMissing() {
        // The name is there; the rest of the question matches nothing.
        let items = [RecordItem(id: "t1", kind: .dose, date: at(1), title: "Tirzepatide", detail: "2.5 mg")]
        let (_, r) = ask("Tirzepatide on the left calf", items)
        #expect(r.kind == .noData)
        #expect(!r.lines.joined().contains("There's no"))
        #expect(r.lines.first == "Your record has Tirzepatide, but nothing that answers the whole question.")
        #expect(r.choices == ["Tirzepatide"])
    }
}
