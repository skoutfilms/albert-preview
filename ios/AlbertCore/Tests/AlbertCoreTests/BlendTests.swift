import Foundation
import Testing
@testable import AlbertCore

// All records here are fictional.

private let zoneID = "America/New_York"
private let zone = TimeZone(identifier: zoneID)!
private func at(_ d: Int, _ h: Int = 8) -> Date { LocalDay(2026, 9, d).date(hour: h, minute: 0, in: zone)! }

private let parts = [
    BlendComponent(name: "Fictional X", amount: "5", unit: "mg"),
    BlendComponent(name: "Fictional Y", amount: "0.25", unit: "mg"),
    BlendComponent(name: "Fictional Z", amount: "100", unit: "mcg"),
]

private func blendFile() -> BackupFile {
    let blend = UUID(), site = UUID()
    let plan = Plan(id: blend, name: "Fictional Blend", start: LocalDay(2026, 9, 2),
                    cadence: .everyNDays(1), timeZoneID: zoneID)
    return BackupFile(
        exportedAt: at(30),
        compounds: [.init(id: blend, name: "Fictional Blend", unit: "units", usualAmount: "10",
                          colorIndex: 0, isCustom: true, createdAt: at(2), components: parts)],
        sites: [.init(id: site, name: "Thigh, left", sortOrder: 0)],
        plans: [.init(id: UUID(), compoundID: blend, effectiveFrom: at(2), plan: plan)],
        logs: [.init(id: UUID(), compoundID: blend, siteID: site,
                     occurrenceID: plan.occurrenceID(on: LocalDay(2026, 9, 18)),
                     amount: "10", unit: "units", eventTime: at(18), zoneID: zoneID,
                     recordedAt: at(18), note: "", isSkip: false, components: parts)])
}

@Suite struct BlendTests {
    @Test func summaryListsEachComponentWithItsOwnUnit() {
        #expect(parts.summary == "Fictional X 5 mg; Fictional Y 0.25 mg; Fictional Z 100 mcg")
        #expect(parts[1].decimal == Decimal(string: "0.25"))
    }

    @Test func aBlendIsOneRecordAndOneSiteUse() {
        let file = blendFile()
        // Three components, one log, one site entry.
        #expect(file.logs.count == 1)
        #expect(file.logs[0].components?.count == 3)
        let latest = SiteLedger.latestBySite(file.logs, site: \.siteID, time: \.eventTime)
        #expect(latest.count == 1)

        // Confirming the same day again resolves to the same single occurrence.
        let plan = file.plans[0].plan
        #expect(plan.occurrenceID(forEventAt: at(18, 9), taken: [file.logs[0].occurrenceID!]) == nil)
    }

    @Test func backupRoundTripKeepsComponentsOnTheEntryAndOnTheLog() throws {
        let file = blendFile()
        let decoded = try BackupCodec.decode(BackupCodec.encode(file))
        #expect(decoded == file)
        #expect(decoded.compounds[0].components == parts)
        #expect(decoded.logs[0].components == parts)
    }

    @Test func aLoggedBlendKeepsItsSnapshotWhenTheBlendIsEditedLater() {
        var file = blendFile()
        file.compounds[0].components?.removeLast()
        file.compounds[0].components?[0].amount = "7.5"
        #expect(file.compounds[0].components?.count == 2)
        #expect(file.logs[0].components == parts)
    }

    @Test func aBackupMadeBeforeBlendsStillReads() throws {
        var file = blendFile()
        file.compounds[0].components = nil
        file.logs[0].components = nil
        let text = String(decoding: try BackupCodec.encode(file), as: UTF8.self)
        #expect(!text.contains("components"))
        let decoded = try BackupCodec.decode(Data(text.utf8))
        #expect(decoded.compounds[0].components == nil)
        #expect(decoded.logs.count == 1)
    }

    @Test func aComponentAmountThatIsNotANumberIsRejected() throws {
        var file = blendFile()
        file.compounds[0].components?[1].amount = "some"
        #expect(throws: BackupError.badAmount("component Fictional Y of Fictional Blend")) {
            try BackupCodec.decode(BackupCodec.encode(file))
        }
    }
}
