import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

@Suite struct PhotoBackupTests {
    private let when = Date(timeIntervalSince1970: 1_790_000_000)
    private let bytes = Data((0..<4096).map { UInt8($0 % 251) })

    private func weight() -> BackupFile.Weight {
        .init(id: UUID(), value: "198.4", unit: "lb", takenAt: when,
              zoneID: "America/New_York", recordedAt: when, note: "")
    }
    private func file(_ weights: [BackupFile.Weight], _ photos: [BackupFile.Photo]?) -> BackupFile {
        var f = BackupFile(exportedAt: when, compounds: [], sites: [], plans: [], logs: [], weights: weights)
        f.photos = photos
        return f
    }

    @Test func photoBytesAndCaptureDateRoundTripExactly() throws {
        let w = weight()
        let original = file([w], [.init(weightID: w.id, jpeg: bytes, takenAt: when.addingTimeInterval(-86_400))])
        let decoded = try BackupCodec.decode(BackupCodec.encode(original))
        #expect(decoded == original)
        #expect(decoded.photos?[0].jpeg == bytes)
        #expect(decoded.photos?[0].takenAt == when.addingTimeInterval(-86_400))
    }

    @Test func cleanRestoreAddsThePhotoWithItsWeighIn() {
        let w = weight()
        let plan = BackupMerge.plan(file([w], [.init(weightID: w.id, jpeg: bytes, takenAt: nil)]),
                                    existing: ExistingRecords())
        #expect(plan.weights.count == 1)
        #expect(plan.photos.map(\.weightID) == [w.id])
    }

    @Test func restoringTwiceAddsNothing() {
        let w = weight()
        let plan = BackupMerge.plan(file([w], [.init(weightID: w.id, jpeg: bytes, takenAt: nil)]),
                                    existing: ExistingRecords(weights: [w.id], photos: [w.id]))
        #expect(plan.isEmpty)
        #expect(plan.alreadyPresent == 2)
    }

    @Test func aPhotoAlreadyOnTheDeviceIsNeverReplaced() {
        let w = weight()
        let other = Data([9, 9, 9])
        let plan = BackupMerge.plan(file([w], [.init(weightID: w.id, jpeg: other, takenAt: nil)]),
                                    existing: ExistingRecords(weights: [w.id], photos: [w.id]))
        #expect(plan.photos.isEmpty)
    }

    @Test func aMissingPhotoIsRestoredOntoAnExistingWeighIn() {
        let w = weight()
        let plan = BackupMerge.plan(file([w], [.init(weightID: w.id, jpeg: bytes, takenAt: nil)]),
                                    existing: ExistingRecords(weights: [w.id]))
        #expect(plan.weights.isEmpty)
        #expect(plan.photos.count == 1)
        #expect(!plan.isEmpty)
    }

    @Test func aBackupWithoutPhotosStillReads() throws {
        let data = try BackupCodec.encode(file([weight()], nil))
        #expect(!String(decoding: data, as: UTF8.self).contains("photos"))
        #expect(try BackupCodec.decode(data).photos == nil)
    }

    @Test func badPhotoRowsAreRejected() throws {
        let w = weight()
        let stray = UUID()
        #expect(throws: BackupError.orphanPhoto(stray.uuidString)) {
            try BackupCodec.decode(BackupCodec.encode(file([w], [.init(weightID: stray, jpeg: bytes, takenAt: nil)])))
        }
        #expect(throws: BackupError.emptyPhoto(w.id.uuidString)) {
            try BackupCodec.decode(BackupCodec.encode(file([w], [.init(weightID: w.id, jpeg: Data(), takenAt: nil)])))
        }
        let twice = [BackupFile.Photo(weightID: w.id, jpeg: bytes, takenAt: nil),
                     BackupFile.Photo(weightID: w.id, jpeg: bytes, takenAt: nil)]
        #expect(throws: BackupError.duplicateID(w.id.uuidString)) {
            try BackupCodec.decode(BackupCodec.encode(file([w], twice)))
        }
    }
}
