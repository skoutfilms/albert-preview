import Foundation
import Testing
@testable import AlbertCore

@Suite("Supply count and supplement pause")
struct SupplyCountTests {
    let z = TimeZone(identifier: "America/New_York")!
    func at(_ d: Int, _ h: Int = 8) -> Date { LocalDay(2026, 3, d).date(hour: h, minute: 0, in: z)! }
    func e(_ d: Int, _ a: Decimal?, _ u: String = "capsules", _ h: Int = 8) -> SupplyCount.Entry {
        .init(amount: a, unit: u, takenAt: at(d, h))
    }

    @Test func countsDownFromTheEntriesSinceOpening() {
        // Opened Mar 1 with 60; 2 a day logged Mar 1–10, and one this morning.
        let entries = (1...10).map { e($0, 2) } + [e(11, 2), e(0 + 1, 3, "capsules", 6)]
        let r = SupplyCount.count(held: 60, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(11, 12), zone: z)
        // The 06:00 entry on Mar 1 was before the bottle was opened.
        #expect(r.used == 22)
        #expect(r.left == 38)
        #expect(r.counted == 11)
        #expect(r.perDay == 2)
        #expect(r.daysLeft == 19)
        #expect(SupplyCount.leftLine(r, openedAt: at(1, 7), zone: z) == "About 38 capsules left by your entries since Mar 1, 2026.")
        #expect(SupplyCount.paceLine(r) == "At the 2 a day you've logged, that's about 19 days.")
    }

    @Test func unitsAreComparedInOneSpelling() {
        #expect(SupplyCount.sameUnit("capsule", "Capsules"))
        #expect(SupplyCount.sameUnit("caps", "capsules"))
        #expect(!SupplyCount.sameUnit("mg", "capsules"))
        #expect(SupplyCount.sameUnit("mL", "ml"))
    }

    @Test func entriesThatCantBeCountedAreSaidNotGuessed() {
        let entries = [e(1, 2), e(2, nil), e(3, 500, "mg")]
        let r = SupplyCount.count(held: 30, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(4), zone: z)
        #expect(r.used == 2)
        #expect(r.notCounted == 2)
        #expect(SupplyCount.notCountedLine(r) == "2 entries since then aren't counted: no amount, or a different unit than capsules.")
    }

    @Test func noPaceBeforeAFullDay() {
        let r = SupplyCount.count(held: 30, unit: "capsules", openedAt: at(5, 7), entries: [e(5, 2)], now: at(5, 20), zone: z)
        #expect(r.perDay == nil)
        #expect(r.daysLeft == nil)
        #expect(SupplyCount.paceLine(r) == nil)
        #expect(SupplyCount.notice(name: "Sample Capsule", r, noticeAtDays: 7) == nil)
    }

    @Test func thePaceUsesAtMostTheLastFourteenFullDays() {
        // 4 a day for the first 10 days, then 1 a day for 14 days.
        let entries = (1...10).map { e($0, 4) } + (11...24).map { e($0, 1) }
        let r = SupplyCount.count(held: 100, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(25, 7), zone: z)
        #expect(r.used == 54)
        #expect(r.perDay == 1)
        #expect(r.daysLeft == 46)
    }

    @Test func theNoticeAppearsOnlyAtTheChosenNumberOfDays() {
        let entries = (1...10).map { e($0, 2) }
        let r = SupplyCount.count(held: 30, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(11, 7), zone: z)
        #expect(r.daysLeft == 5)
        #expect(SupplyCount.notice(name: "Sample Capsule", r, noticeAtDays: 7) == "Sample Capsule: about 5 days left by your entries.")
        #expect(SupplyCount.notice(name: "Sample Capsule", r, noticeAtDays: 3) == nil)
        #expect(SupplyCount.notice(name: "Sample Capsule", r, noticeAtDays: 0) == nil)
    }

    @Test func moreLoggedThanTheBottleHeldIsSaidPlainly() {
        let entries = (1...20).map { e($0, 2) }
        let r = SupplyCount.count(held: 30, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(21, 7), zone: z)
        #expect(r.left == 0)
        #expect(SupplyCount.leftLine(r, openedAt: at(1, 7), zone: z) == "Your entries since Mar 1, 2026 add up to 40 capsules, more than the 30 it held.")
        #expect(SupplyCount.notice(name: "Sample Capsule", r, noticeAtDays: 7) == "Sample Capsule: none left by your entries.")
    }

    @Test func noWordAdvises() {
        let entries = (1...10).map { e($0, 2) }
        let r = SupplyCount.count(held: 30, unit: "capsules", openedAt: at(1, 7), entries: entries, now: at(11, 7), zone: z)
        let text = [SupplyCount.leftLine(r, openedAt: at(1, 7), zone: z), SupplyCount.paceLine(r) ?? "",
                    SupplyCount.notice(name: "X", r, noticeAtDays: 9) ?? ""].joined(separator: " ").lowercased()
        for word in ["should", "reorder", "order", "buy", "low", "running out", "take more", "take less"] {
            #expect(!text.contains(word))
        }
    }

    @Test func aPauseCoversFromItsDayUntilTheDayItIsResumed() {
        let open = SupplementPausePeriod(from: LocalDay(2026, 3, 10), until: nil)
        #expect(!open.covers(LocalDay(2026, 3, 9)))
        #expect(open.covers(LocalDay(2026, 3, 10)))
        #expect(open.covers(LocalDay(2026, 6, 1)))
        let ended = SupplementPausePeriod(from: LocalDay(2026, 3, 10), until: LocalDay(2026, 3, 20))
        #expect(ended.covers(LocalDay(2026, 3, 19)))
        #expect(!ended.covers(LocalDay(2026, 3, 20)))
        #expect(SupplementPausePeriod.isPaused(LocalDay(2026, 3, 12), in: [ended]))
        #expect(!SupplementPausePeriod.isPaused(LocalDay(2026, 3, 25), in: [ended]))
    }
}

@Suite("Supply: backups") struct SupplyBackupTests {
    @Test func pausesAndBottlesTravelOnceAndOnlyWithTheirItem() throws {
        let itemID = UUID(), strangerID = UUID()
        let item = BackupFile.SupplementItem(id: itemID, name: "Sample Capsule", category: .supplement, amount: "2",
                                             unit: "capsules", schedule: .daily([]), notes: "",
                                             createdAt: Date(timeIntervalSince1970: 1), archivedAt: nil, sortOrder: 0)
        let pause = BackupFile.SupplementPause(id: UUID(), itemID: itemID, fromDay: "2026-12-01", untilDay: nil,
                                               note: "Out of it", recordedAt: Date(timeIntervalSince1970: 10))
        let bottle = BackupFile.SupplementSupply(id: UUID(), itemID: itemID, held: "90", unit: "capsules",
                                                 openedAt: Date(timeIntervalSince1970: 20), noticeAtDays: 7, finishedAt: nil)
        let orphan = BackupFile.SupplementPause(id: UUID(), itemID: strangerID, fromDay: "2026-12-01", untilDay: "2026-12-03",
                                                note: "", recordedAt: Date(timeIntervalSince1970: 10))
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [], sites: [], plans: [], logs: [])
        file.supplementItems = [item]
        file.extras = .init(supplementPauses: [pause, orphan], supplementSupplies: [bottle])
        let back = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(back.extras?.supplementPauses == [pause, orphan] && back.extras?.supplementSupplies == [bottle])
        // Only the pause whose item comes along is brought in.
        let first = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(first.supplementPauses == [pause] && first.supplementSupplies == [bottle])
        // A second restore brings nothing new.
        var after = ExistingRecords()
        after.supplementItems = [itemID]; after.supplementPauses = [pause.id]; after.supplementSupplies = [bottle.id]
        #expect(BackupMerge.plan(back, existing: after).isEmpty)
        // A bottle whose amount can't be read is refused.
        var bad = file; bad.extras = .init(supplementSupplies: [.init(id: UUID(), itemID: itemID, held: "lots", unit: "capsules",
                                                                       openedAt: Date(), noticeAtDays: 7, finishedAt: nil)])
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(bad)) }
    }
}
