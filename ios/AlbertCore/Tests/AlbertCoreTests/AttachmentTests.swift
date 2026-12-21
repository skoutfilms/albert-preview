import Foundation
import Testing
@testable import AlbertCore

// Fictional files only: a few bytes standing in for a PDF and a photo.

@Suite struct AttachmentBackupTests {
    private func file() -> BackupFile {
        let c = UUID()
        var f = BackupFile(exportedAt: Date(timeIntervalSince1970: 1_800_000_000),
                           compounds: [.init(id: c, name: "Fictional 1", unit: "mg", usualAmount: "2",
                                             colorIndex: 0, isCustom: true, createdAt: Date(timeIntervalSince1970: 0))],
                           sites: [], plans: [], logs: [])
        f.attachments = [
            .init(id: UUID(), title: "Sample lab panel", originalName: "sample-panel.pdf", contentType: "com.adobe.pdf",
                  addedAt: Date(timeIntervalSince1970: 1_799_000_000), day: LocalDay(2026, 7, 16), compoundID: nil,
                  note: "", data: Data("%PDF-1.4 fictional".utf8)),
            .init(id: UUID(), title: "Sample scan photo", originalName: "scan.jpg", contentType: "public.jpeg",
                  addedAt: Date(timeIntervalSince1970: 1_799_100_000), day: nil, compoundID: c,
                  note: "printout", data: Data([0xFF, 0xD8, 0xFF, 0xE0])),
        ]
        return f
    }

    @Test func attachmentsRoundTripByteForByteAndAreCounted() throws {
        let original = file()
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(original))
        #expect(back.attachments == original.attachments)
        #expect(manifest?.attachmentCount == 2)
    }

    @Test func restoringTwiceAddsThemOnce() throws {
        let f = file()
        #expect(BackupMerge.plan(f, existing: ExistingRecords()).attachments.count == 2)
        var after = ExistingRecords(); after.attachments = Set(f.attachments!.map(\.id))
        #expect(BackupMerge.plan(f, existing: after).attachments.isEmpty)
    }

    @Test func aLinkToAMissingEntryIsDroppedButTheFileIsKept() {
        var f = file()
        f.attachments![1].compoundID = UUID()
        let plan = BackupMerge.plan(f, existing: ExistingRecords())
        #expect(plan.attachments.count == 2 && plan.attachments[1].compoundID == nil)
    }

    @Test func anEmptyFileIsRejected() throws {
        var f = file()
        f.attachments![0].data = Data()
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(f)) }
    }

    @Test func confirmedValuesKeepTheirSourceThroughABackup() throws {
        var f = file()
        let source = f.attachments![1].id
        f.weights = [.init(id: UUID(), value: "200.0", unit: "lb", takenAt: Date(timeIntervalSince1970: 1_799_000_000),
                           zoneID: "America/New_York", recordedAt: Date(timeIntervalSince1970: 1_799_100_000),
                           note: "", sourceAttachmentID: source)]
        f.measurements = [.init(id: UUID(), kind: .bodyFatPercent, value: "22.4", unit: "%",
                                takenAt: Date(timeIntervalSince1970: 1_799_000_000),
                                recordedAt: Date(timeIntervalSince1970: 1_799_100_000), sourceAttachmentID: source)]
        f.weights![0].sourceText = "Weight(lb) / 200.0 (read as 200.0 lb, corrected to 201.5 lb)"
        f.weights![0].addedValue = "201.5"; f.weights![0].addedUnit = "lb"
        f.measurements![0].sourceText = "Percent Body Fat(%) / 22.4"
        let (back, m) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(back.weights?.first?.sourceAttachmentID == source)
        #expect(back.weights?.first?.addedValue == "201.5" && back.weights?.first?.sourceText?.contains("corrected to 201.5") == true)
        #expect(back.measurements?.first?.sourceText == "Percent Body Fat(%) / 22.4")
        #expect(back.measurements?.first?.kind == .bodyFatPercent && back.measurements?.first?.sourceAttachmentID == source)
        #expect(m?.measurementCount == 1)
        var after = ExistingRecords(); after.measurements = Set(back.measurements!.map(\.id))
        #expect(BackupMerge.plan(back, existing: after).measurements.isEmpty)
    }

    @Test func olderManifestsWithoutAttachmentCountStillVerify() throws {
        var f = file(); f.attachments = nil
        let (_, m) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(m?.attachmentCount == nil)
    }
}
