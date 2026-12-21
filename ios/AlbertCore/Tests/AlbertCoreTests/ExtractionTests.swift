import Foundation
import Testing
@testable import AlbertCore

// Every document here is invented. Layouts imitate common body-composition
// screens and printouts; no real person's results are used.

@Suite struct ExtractionTests {
    @Test func aScanScreenWithValuesUnderTheirLabels() {
        let lines = ["Body Composition Results", "ID 0000", "Height 5'10.0\"", "Age 40",
                     "Weight(lb)", "200.0", "Skeletal Muscle Mass(lb)", "90.5", "Percent Body Fat(%)", "22.4"]
        let r = DocumentExtractor.extract(lines: lines)
        #expect(r.candidates.map(\.kind) == [.weight, .bodyFatPercent, .skeletalMuscleMass])
        #expect(r.candidates.first { $0.kind == .weight }?.value == "200.0")
        #expect(r.candidates.first { $0.kind == .weight }?.unit == "lb")
        #expect(r.candidates.first { $0.kind == .bodyFatPercent }?.value == "22.4")
        #expect(r.candidates.first { $0.kind == .bodyFatPercent }?.unit == "%")
        #expect(r.candidates.first { $0.kind == .skeletalMuscleMass }?.value == "90.5")
        // Every value says where it came from.
        #expect(r.candidates.first { $0.kind == .weight }?.sourceText == "Weight(lb) / 200.0")
    }

    @Test func valuesOnTheSameLineAndKilograms() {
        let r = DocumentExtractor.extract(lines: ["Test date: 2026-03-04", "Weight 82.3 kg", "Body Fat % 18"])
        #expect(r.candidates.first { $0.kind == .weight }.map { ($0.value, $0.unit) } ?? ("", "") == ("82.3", "kg"))
        #expect(r.candidates.first { $0.kind == .bodyFatPercent }?.value == "18")
        #expect(r.date == LocalDay(2026, 3, 4))
    }

    @Test func relatedLabelsAreNotMistakenForWeight() {
        let r = DocumentExtractor.extract(lines: ["Lean Body Mass 150.2", "Body Fat Mass 40.1", "Ideal Weight 180", "Target weight 175"])
        #expect(!r.candidates.contains { $0.kind == .weight })
    }

    @Test func noiseIsNotProposed() {
        let r = DocumentExtractor.extract(lines: ["Weight", "3", "Percent Body Fat", "0"])
        #expect(r.candidates.isEmpty)
    }

    @Test func commonDateFormats() {
        #expect(DocumentExtractor.date(in: "Collected 07/16/2026 08:12") == LocalDay(2026, 7, 16))
        #expect(DocumentExtractor.date(in: "Date: 7/16/26") == LocalDay(2026, 7, 16))
        #expect(DocumentExtractor.date(in: "Reported Jul 16, 2026") == LocalDay(2026, 7, 16))
        #expect(DocumentExtractor.date(in: "July 16 2026") == LocalDay(2026, 7, 16))
        #expect(DocumentExtractor.date(in: "16 Jul 2026") == LocalDay(2026, 7, 16))
        #expect(DocumentExtractor.date(in: "Ref 13/45/2026") == nil)
        #expect(DocumentExtractor.date(in: "Weight 200.0") == nil)
    }

    @Test func aValueTakesTheLowerConfidenceOfItsLabelAndNumber() {
        let r = DocumentExtractor.extract(recognized: [RecognizedLine("Weight(lb)", confidence: 0.9),
                                                       RecognizedLine("2O0.0", confidence: 0.3),
                                                       RecognizedLine("Percent Body Fat(%) 22.4", confidence: 0.95)])
        // "2O0.0" still yields a number, but it is flagged for a careful check.
        let w = r.candidates.first { $0.kind == .weight }
        #expect(w == nil || w!.needsCareCheck)
        #expect(r.candidates.first { $0.kind == .bodyFatPercent }?.needsCareCheck == false)
        #expect(abs((r.overallConfidence ?? 0) - (0.9 + 0.3 + 0.95) / 3) < 1e-9)
    }

    @Test func nothingReadMeansNoConfidence() {
        #expect(DocumentExtractor.extract(lines: []).overallConfidence == nil)
    }

    @Test func aDocumentWithNothingRecognisableProposesNothing() {
        let r = DocumentExtractor.extract(lines: ["Dear patient,", "Please arrive 10 minutes early."])
        #expect(r.candidates.isEmpty && r.date == nil)
    }

    /// Non-Latin digits (here Arabic-Indic) once crashed the date reader and
    /// the "last N days" search, because the pattern matched them and Int() did not.
    @Test func nonLatinDigitsAreIgnoredNotFatal() {
        #expect(DocumentExtractor.date(in: "\u{0662}\u{0660}\u{0662}\u{0666}-\u{0660}\u{0667}-\u{0661}\u{0666}") == nil)
        #expect(DocumentExtractor.date(in: "\u{0667}/\u{0661}\u{0666}/\u{0662}\u{0666}") == nil)
        let q = RecordQuery.parse("doses last \u{0663} days", today: LocalDay(2026, 11, 22))
        #expect(q.from == nil)
    }
}
