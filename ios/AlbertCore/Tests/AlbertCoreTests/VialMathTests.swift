import Foundation
import Testing
@testable import AlbertCore

@Suite("Vial: strength, syringe units and count")
struct VialMathTests {
    let z = TimeZone(identifier: "America/New_York")!
    func at(_ d: Int, _ h: Int = 8) -> Date { LocalDay(2026, 3, d).date(hour: h, minute: 0, in: z)! }
    func e(_ d: Int, _ a: Decimal?, _ u: String = "mcg", _ h: Int = 8) -> VialMath.Entry {
        .init(amount: a, unit: u, takenAt: at(d, h))
    }
    /// A fictional 5 mg powder mixed with 2 mL: 2.5 mg per mL.
    let mixed = VialMath.Strength(amount: 5, unit: "mg", volumeML: 2)

    @Test func aDoseIsShownInMillilitresAndSyringeUnits() {
        #expect(mixed.perML == 2.5)
        #expect(VialMath.millilitres(250, unit: "mcg", mixed) == Decimal(string: "0.1"))
        #expect(VialMath.drawLine(250, unit: "mcg", mixed)
                == "250 mcg is 0.1 mL, 10 units on a U-100 syringe, by your vial entry of 5 mg in 2 mL.")
        #expect(VialMath.drawLine(1, unit: "mg", mixed)
                == "1 mg is 0.4 mL, 40 units on a U-100 syringe, by your vial entry of 5 mg in 2 mL.")
    }

    @Test func millilitresKeepEnoughPlacesToMatchTheSyringeUnits() {
        // 10 mg in 3 mL: 250 mcg is 0.075 mL, never rounded to 0.08 beside 7.5 units.
        let thirds = VialMath.Strength(amount: 10, unit: "mg", volumeML: 3)
        #expect(VialMath.drawLine(250, unit: "mcg", thirds)
                == "250 mcg is 0.075 mL, 7.5 units on a U-100 syringe, by your vial entry of 10 mg in 3 mL.")
    }

    @Test func millilitresAndSyringeUnitsReadBackAsTheAmount() {
        #expect(VialMath.drawLine(Decimal(string: "0.1")!, unit: "mL", mixed)
                == "0.1 mL is 250 mcg, 10 units on a U-100 syringe, by your vial entry of 5 mg in 2 mL.")
        #expect(VialMath.drawLine(10, unit: "units", mixed)
                == "10 units on a U-100 syringe is 0.1 mL, 250 mcg, by your vial entry of 5 mg in 2 mL.")
    }

    @Test func aReadyMadeLiquidIsEnteredPerMillilitre() {
        let ready = VialMath.Strength.perML(200, unit: "mg", volumeML: 10)
        #expect(ready.amount == 2000)
        #expect(VialMath.strengthLine(ready) == "10 mL at 200 mg per mL")
        #expect(VialMath.drawLine(Decimal(string: "0.5")!, unit: "mL", ready)
                == "0.5 mL is 100 mg, 50 units on a U-100 syringe, by your vial entry of 200 mg per mL.")
        #expect(VialMath.strengthLine(mixed) == "5 mg mixed with 2 mL · 2.5 mg per mL")
    }

    @Test func unitsThatCantBeTiedAreNeverGuessed() {
        // IU against a vial in mg, and pills, have no conversion.
        #expect(VialMath.drawLine(2, unit: "IU", mixed) == nil)
        #expect(VialMath.drawLine(1, unit: "pill", mixed) == nil)
        let iu = VialMath.Strength(amount: 10, unit: "IU", volumeML: 1)
        #expect(VialMath.drawLine(2, unit: "IU", iu) == "2 IU is 0.2 mL, 20 units on a U-100 syringe, by your vial entry of 10 IU in 1 mL.")
        // An incomplete vial converts nothing.
        #expect(VialMath.drawLine(250, unit: "mcg", .init(amount: 5, unit: "mg", volumeML: 0)) == nil)
    }

    @Test func countsDownFromDosesSinceMixing() {
        // Mixed Mar 1 at 7:00; 250 mcg a day Mar 1–10; one at 6:00 before mixing.
        let entries = (1...10).map { e($0, 250) } + [e(1, 250, "mcg", 6)]
        let r = VialMath.count(mixed, mixedAt: at(1, 7), entries: entries, now: at(11))
        #expect(r.used == Decimal(string: "2.5"))
        #expect(r.left == Decimal(string: "2.5"))
        #expect(r.leftML == 1)
        #expect(r.counted == 10)
        #expect(r.dosesLeft == 10)
        #expect(VialMath.leftLine(r, mixedAt: at(1, 7), zone: z) == "About 2.5 mg left (1 mL) by your entries since Mar 1, 2026.")
        #expect(VialMath.dosesLine(r) == "At your last logged dose of 250 mcg, that's about 10 doses.")
    }

    @Test func dosesLoggedInMillilitresOrUnitsCountToo() {
        let entries = [e(2, Decimal(string: "0.4")!, "mL"), e(3, 20, "units"), e(4, nil), e(5, 1, "pill")]
        let r = VialMath.count(mixed, mixedAt: at(1), entries: entries, now: at(6))
        // 0.4 mL = 1 mg; 20 units = 0.2 mL = 0.5 mg.
        #expect(r.used == Decimal(string: "1.5"))
        #expect(r.notCounted == 2)
        #expect(VialMath.notCountedLine(r) == "2 entries since then aren't counted: no amount, or a unit that can't be tied to mg.")
        #expect(VialMath.leftLine(r, mixedAt: at(1), zone: z) == "About 3.5 mg left (1.4 mL) by your entries since Mar 1, 2026.")
    }

    @Test func moreDrawnThanTheVialHeldIsSaidPlainly() {
        let entries = (2...8).map { e($0, 1, "mg") }
        let r = VialMath.count(mixed, mixedAt: at(1), entries: entries, now: at(9))
        #expect(r.left == 0)
        #expect(VialMath.leftLine(r, mixedAt: at(1), zone: z) == "Your entries since Mar 1, 2026 add up to 7 mg, more than the 5 mg in the vial.")
        #expect(VialMath.dosesLine(r) == nil)
        #expect(VialMath.notice(name: "Sample Peptide 2", r, noticeAtDoses: 3) == "Sample Peptide 2: none left in the vial by your entries.")
    }

    @Test func theNoticeAppearsOnlyAtTheChosenNumberOfDoses() {
        let few = VialMath.count(mixed, mixedAt: at(1), entries: (2...4).map { e($0, 1, "mg") }, now: at(5))
        #expect(few.dosesLeft == 2)
        #expect(VialMath.notice(name: "Sample Peptide 2", few, noticeAtDoses: 0) == nil)
        #expect(VialMath.notice(name: "Sample Peptide 2", few, noticeAtDoses: 1) == nil)
        #expect(VialMath.notice(name: "Sample Peptide 2", few, noticeAtDoses: 3) == "Sample Peptide 2: about 2 doses left in the vial by your entries.")
        // Nothing logged yet: nothing to say.
        let none = VialMath.count(mixed, mixedAt: at(1), entries: [], now: at(5))
        #expect(VialMath.notice(name: "X", none, noticeAtDoses: 5) == nil)
        #expect(VialMath.dosesLine(none) == nil)
    }

    @Test func smallAndLargeAmountsReadInTheirEasierUnit() {
        #expect(VialMath.massText(Decimal(string: "0.25")!, "mg") == "250 mcg")
        #expect(VialMath.massText(2500, "mcg") == "2.5 mg")
        #expect(VialMath.massText(5, "mg") == "5 mg")
    }

    @Test func noWordAdvises() {
        let r = VialMath.count(mixed, mixedAt: at(1), entries: (2...4).map { e($0, 1, "mg") }, now: at(5))
        let text = [VialMath.leftLine(r, mixedAt: at(1), zone: z), VialMath.dosesLine(r) ?? "",
                    VialMath.notice(name: "X", r, noticeAtDoses: 5) ?? "", VialMath.strengthLine(mixed),
                    VialMath.drawLine(250, unit: "mcg", mixed) ?? ""].joined(separator: " ").lowercased()
        for word in ["should", "reorder", "order", "buy", "low", "running out", "take more", "take less",
                     "recommend", "draw up", "inject", "safe"] {
            #expect(!text.contains(word))
        }
    }
}

@Suite("Vial: backups") struct VialBackupTests {
    @Test func vialsTravelOnceAndOnlyWithTheirEntry() throws {
        let compoundID = UUID()
        let compound = BackupFile.Compound(id: compoundID, name: "Sample Peptide 2", unit: "mcg", usualAmount: "250",
                                           colorIndex: 1, isCustom: true, createdAt: Date(timeIntervalSince1970: 1))
        let vial = BackupFile.Vial(id: UUID(), compoundID: compoundID, amount: "5", unit: "mg", volumeML: "2", readyMade: false,
                                   mixedAt: Date(timeIntervalSince1970: 20), lot: "LOT-A1", noticeAtDoses: 3,
                                   finishedAt: nil, recordedAt: Date(timeIntervalSince1970: 21))
        let orphan = BackupFile.Vial(id: UUID(), compoundID: UUID(), amount: "10", unit: "mg", volumeML: "3", readyMade: false,
                                     mixedAt: Date(timeIntervalSince1970: 20), lot: "", noticeAtDoses: 0,
                                     finishedAt: nil, recordedAt: Date(timeIntervalSince1970: 21))
        var file = BackupFile(exportedAt: Date(timeIntervalSince1970: 0), compounds: [compound], sites: [], plans: [], logs: [])
        file.extras = .init(vials: [vial, orphan])
        let back = try BackupCodec.decode(try BackupCodec.encode(file))
        #expect(back.extras?.vials == [vial, orphan])
        let first = BackupMerge.plan(back, existing: ExistingRecords())
        #expect(first.vials == [vial])
        var after = ExistingRecords()
        after.compounds = [compoundID]; after.vials = [vial.id]
        #expect(BackupMerge.plan(back, existing: after).vials.isEmpty)
        // A vial with no liquid can't be read and is refused.
        var bad = file
        bad.extras = .init(vials: [.init(id: UUID(), compoundID: compoundID, amount: "5", unit: "mg", volumeML: "0", readyMade: false,
                                         mixedAt: Date(), lot: "", noticeAtDoses: 0, finishedAt: nil, recordedAt: Date())])
        #expect(throws: BackupError.self) { try BackupCodec.decode(try BackupCodec.encode(bad)) }
    }
}
