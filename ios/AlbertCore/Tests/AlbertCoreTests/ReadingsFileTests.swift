import Foundation
import Testing
@testable import AlbertCore

@Suite("Readings file")
struct ReadingsFileTests {
    let today = LocalDay(2026, 6, 1)

    @Test func readsEachRowAsWritten() {
        let text = """
        date,time,kind,value,unit,device
        2025-03-01,08:30,weight,180.40,lb,Smart scale
        2025-03-01,,bodyFatPercent,22.5,%,Smart scale
        2025-03-01,,Skeletal muscle mass,80.2,LB,Smart scale
        2025-03-01,,visceralFatLevel,9,level,Smart scale
        """
        let p = ReadingsFile.parse(text, today: today)
        #expect(p.problems.isEmpty)
        #expect(p.unreadable == nil)
        #expect(p.readings.count == 4)
        let w = p.readings[0]
        #expect(w.kind == .body(.weight))
        #expect(w.valueText == "180.40")
        #expect(w.value == Decimal(string: "180.4"))
        #expect(w.hour == 8 && w.minute == 30)
        #expect(w.device == "Smart scale")
        #expect(w.line == 2)
        #expect(w.rowText == "2025-03-01,08:30,weight,180.40,lb,Smart scale")
        #expect(p.readings[2].unit == "lb")
        #expect(p.readings[3].kind.key == "visceralFatLevel")
    }

    @Test func columnsMayComeInAnyOrderAndTimeAndDeviceAreOptional() {
        let p = ReadingsFile.parse("Value,Unit,Kind,Date\n72.1,kg,Weight,2025-01-02\n", today: today)
        #expect(p.readings.count == 1)
        #expect(p.readings[0].hour == nil)
        #expect(p.readings[0].device == "")
    }

    @Test func missingColumnsMakeTheFileUnreadable() {
        let p = ReadingsFile.parse("date,value\n2025-01-02,72.1\n", today: today)
        #expect(p.unreadable?.contains("kind, unit") == true)
        #expect(p.readings.isEmpty)
        #expect(ReadingsFile.parse("", today: today).unreadable == "The file is empty.")
        #expect(ReadingsFile.parse("date,kind,value,unit\n", today: today).unreadable != nil)
    }

    @Test func reportsRowsItCannotKeepWithoutDroppingTheRest() {
        let text = """
        date,kind,value,unit
        2025-02-30,weight,180,lb
        03/01/2025,weight,180,lb
        2026-07-01,weight,180,lb
        2025-03-01,grip strength,40,kg
        2025-03-01,weight,abc,lb
        2025-03-01,weight,-5,lb
        2025-03-01,bodyFatPercent,22,lb
        2025-03-01,weight,180,stone
        2025-03-02,weight,181,lb
        """
        let p = ReadingsFile.parse(text, today: today)
        #expect(p.readings.count == 1)
        #expect(p.readings[0].line == 10)
        #expect(p.problems.map(\.line) == [2, 3, 4, 5, 6, 7, 8, 9])
        #expect(p.problems[3].reason.contains("grip strength"))
        #expect(p.problems[6].reason == "Body fat is kept in %, not “lb”.")
    }

    @Test func noRowIsJudged() {
        let p = ReadingsFile.parse("date,kind,value,unit\n2025-03-01,weight,1600,lb\n2025-03-01,bodyFatPercent,55,%\n", today: today)
        // 1600 lb can't be a weight (a typo); 55% is kept as written, with no word about it.
        #expect(p.readings.map(\.valueText) == ["55"])
        for problem in p.problems {
            for word in ["high", "low", "normal", "healthy", "good", "bad"] {
                #expect(!problem.reason.lowercased().contains(word))
            }
        }
    }

    @Test func aSecondRowForTheSameKindAndDayIsFlagged() {
        let p = ReadingsFile.parse("date,kind,value,unit\n2025-03-01,weight,180,lb\n2025-03-01,Weight,181,lb\n", today: today)
        #expect(p.readings.count == 1)
        #expect(p.problems.first?.reason == "Line 2 already has weight for this day.")
    }

    @Test func quotedFieldsAndCommentsAndBlankLines() {
        let text = "\u{FEFF}# copied from my scale\n\ndate,kind,value,unit,device\r\n2025-03-01,weight,180,lb,\"Scale, bathroom\"\r\n,,,\n"
        let p = ReadingsFile.parse(text, today: today)
        #expect(p.problems.isEmpty)
        #expect(p.readings.first?.device == "Scale, bathroom")
    }

    @Test func kindsAreMatchedByKeyOrName() {
        #expect(ReadingsFile.Kind.named("body fat") == .body(.bodyFatPercent))
        #expect(ReadingsFile.Kind.named("Visceral fat level")?.key == "visceralFatLevel")
        #expect(ReadingsFile.Kind.named("lean_body_mass")?.key == "leanBodyMass")
        #expect(ReadingsFile.Kind.named("totalBodyWater")?.key == "totalBodyWater")
        #expect(ReadingsFile.Kind.named("testosterone") == nil)
        #expect(ReadingsFile.Kind.named("") == nil)
    }

    @Test func alreadyRecordedNeedsTheSameKindDayValueAndUnit() {
        let r = ReadingsFile.parse("date,kind,value,unit\n2025-03-01,weight,180.0,lb\n", today: today).readings[0]
        let day = LocalDay(2025, 3, 1)
        #expect(ReadingsFile.alreadyRecorded(r, in: [.init(key: "weight", day: day, value: 180, unit: "lb")]))
        #expect(!ReadingsFile.alreadyRecorded(r, in: [.init(key: "weight", day: day, value: 181, unit: "lb")]))
        #expect(!ReadingsFile.alreadyRecorded(r, in: [.init(key: "weight", day: day, value: 180, unit: "kg")]))
        #expect(!ReadingsFile.alreadyRecorded(r, in: [.init(key: "weight", day: LocalDay(2025, 3, 2), value: 180, unit: "lb")]))
        #expect(!ReadingsFile.alreadyRecorded(r, in: [.init(key: "bodyFatPercent", day: day, value: 180, unit: "lb")]))
    }
}
