import Foundation
import Testing
@testable import AlbertCore

private let zone = TimeZone(identifier: "America/New_York")!
private func item(_ title: String, _ kind: RecordKind, _ v: Decimal, _ unit: String, _ detailSource: String,
                  comparator: String = "") -> RecordItem {
    RecordItem(id: title, kind: kind, date: LocalDay(2026, 10, 20).date(hour: 12, minute: 0, in: zone)!, title: title,
               detail: LabValueText.display(value: "\(v)", comparator: comparator, unit: unit) + detailSource,
               measure: RecordMeasure(key: title, name: title, value: v, unit: unit, comparator: comparator))
}

@Suite struct SpokenAnswerTests {
    @Test func aLabValueSoundsLikeASentence() {
        let s = SpokenAnswer.sentences([item("Total testosterone", .lab, 640, "ng/dL", " · Sample October labs")], latest: true, zone: zone)
        #expect(s == ["Your most recent total testosterone is 640 nanograms per deciliter.",
                      "Collected on October 20, 2026, from Sample October labs."])
    }

    @Test func limitsAbbreviationsAndHandEntries() {
        let psa = SpokenAnswer.sentences([item("PSA", .lab, 0.1, "ng/mL", " · Sample labs", comparator: "<")], latest: true, zone: zone)
        #expect(psa[0] == "Your most recent P S A is less than 0.1 nanograms per milliliter.")
        let w = SpokenAnswer.sentences([item("Weight", .weight, 199.2, "lb", " · entered by hand")], latest: false, zone: zone)
        #expect(w == ["Your first weight on record is 199.2 pounds.", "Recorded on October 20, 2026, entered by hand."])
        #expect(SpokenAnswer.speakable("Hemoglobin A1c") == "Hemoglobin A 1 C")
        #expect(SpokenAnswer.say("22.4 %") == "22.4 percent")
    }

    @Test func spokenAnswersNeverJudgeOrCheer() {
        let s = SpokenAnswer.sentences([item("Total testosterone", .lab, 640, "ng/dL", " · Sample"),
                                        item("Body fat", .measurement, 22.4, "%", "")], latest: true, zone: zone)
        for sentence in s {
            for banned in ["great", "good", "normal", "high", "low", "healthy", "should", "keep", "nice", "improv", "!"] {
                #expect(!sentence.lowercased().contains(banned), "\(sentence)")
            }
        }
    }
}
