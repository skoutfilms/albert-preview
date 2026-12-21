import Foundation
import Testing
@testable import AlbertCore

private let zone = TimeZone(identifier: "America/New_York")!
private func day(_ m: Int, _ d: Int) -> Date { LocalDay(2026, m, d).date(hour: 9, minute: 0, in: zone)! }
private let notes = [
    EntryNoteText(id: UUID(), entryName: "Sample Peptide 2", text: "Reconstituted 10 mg vial with 2 mL BAC water", date: day(10, 20)),
    EntryNoteText(id: UUID(), entryName: "Sample Peptide 2", text: "New vial, recon with 1 mL bacteriostatic water", date: day(11, 25)),
    EntryNoteText(id: UUID(), entryName: "Sample Peptide 1", text: "Mixed with 3 mL BAC water", date: day(11, 1)),
    EntryNoteText(id: UUID(), entryName: "Sample Peptide 1", text: "Running low, reorder before Dec 10", date: day(11, 28)),
]

@Suite struct EntryNotesTests {
    @Test func theNewestBestMatchIsReadBackAsWritten() throws {
        let r = try #require(AskNotes.reply("How much BAC water did I reconstitute with last time?", notes: notes, zone: zone))
        #expect(r.lines[0] == "Your note on Sample Peptide 2, Nov 25, 2026: “New vial, recon with 1 mL bacteriostatic water”")
        #expect(r.lines[1] == "2 other notes also mention it:")
    }

    @Test func namingAnEntryKeepsToItsNotes() throws {
        let r = try #require(AskNotes.reply("how much bac water did I use for sample peptide 1", notes: notes, zone: zone))
        #expect(r.lines[0] == "Your note on Sample Peptide 1, Nov 1, 2026: “Mixed with 3 mL BAC water”")
        #expect(r.lines.count == 2)
    }

    @Test func reorderNotesAreFound() {
        #expect(AskNotes.matches("what do I need to reorder?", in: notes).map(\.text) == ["Running low, reorder before Dec 10"])
    }

    @Test func fillerAndNamesAloneNeverMatch() {
        #expect(AskNotes.reply("what did I say about sample peptide 2?", notes: notes, zone: zone) == nil)
        #expect(AskNotes.reply("when was the last time", notes: notes, zone: zone) == nil)
        #expect(AskNotes.reply("what's my vitamin D?", notes: notes, zone: zone) == nil)
    }

    @Test func askEngineUsesNotesOnlyWhenTheRecordHasNoAnswer() {
        let (_, r) = AskEngine.reply(to: "How much BAC water did I reconstitute with last time?", after: nil, items: [],
                                     schedule: [], today: LocalDay(2026, 12, 3), zone: zone, notes: notes)
        #expect(r.kind == .answer)
        #expect(r.lines.first?.hasPrefix("Your note on Sample Peptide 2") == true)
    }
}

@Suite struct EntryNoteBackupTests {
    @Test func notesTravelWithTheirEntryOnlyOnce() throws {
        let entry = UUID()
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        let note = BackupFile.EntryNote(id: UUID(), compoundID: entry, text: "Sample note", createdAt: Date(timeIntervalSince1970: 0),
                                        updatedAt: Date(timeIntervalSince1970: 0))
        file.extras = .init(entryNotes: [note])
        let decoded = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(BackupMerge.plan(decoded, existing: ExistingRecords()).entryNotes.isEmpty)
        var here = ExistingRecords(compounds: [entry])
        #expect(BackupMerge.plan(decoded, existing: here).entryNotes == [note])
        here.entryNotes = [note.id]
        #expect(BackupMerge.plan(decoded, existing: here).entryNotes.isEmpty)
    }
}
