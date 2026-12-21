import Foundation
import Testing
@testable import AlbertCore

// Synthetic pixel grids stand in for photos; no real images are used.

private func grid(_ w: Int, _ h: Int, _ f: (Int, Int) -> UInt8) -> [UInt8] {
    (0..<h).flatMap { y in (0..<w).map { x in f(x, y) } }
}

@Suite struct CaptureQualityTests {
    // Pale paper with crisp dark "text" bars: no issues.
    let sharp = grid(200, 200) { x, y in (y % 20 < 4 && x % 30 < 20) ? 20 : 235 }

    @Test func aSharpWellLitDocumentHasNoIssues() {
        #expect(CaptureQuality.assess(gray: sharp, width: 200, height: 200).isEmpty)
    }

    @Test func darkGlareBlurAndScreenStripesAreEachNamed() {
        let dark = sharp.map { UInt8(Double($0) * 0.25) }
        #expect(CaptureQuality.assess(gray: dark, width: 200, height: 200).contains(.dark))

        let glare = grid(200, 200) { x, y in (x < 80 && y < 80) ? 255 : ((y % 20 < 4 && x % 30 < 20) ? 20 : 235) }
        #expect(CaptureQuality.assess(gray: glare, width: 200, height: 200).contains(.glare))

        // A smooth gradient has almost no edges: reads as out of focus.
        let soft = grid(200, 200) { x, _ in UInt8(120 + x / 4) }
        #expect(CaptureQuality.assess(gray: soft, width: 200, height: 200).contains(.blurry))

        // Alternating single-pixel lines: the interference a screen photo picks up.
        let stripes = grid(200, 200) { x, y in (x + y) % 2 == 0 ? 60 : 200 }
        #expect(CaptureQuality.assess(gray: stripes, width: 200, height: 200).contains(.screenPattern))
    }

    @Test func darknessIsReportedOnceNotAsBlurToo() {
        let dark = grid(200, 200) { x, _ in UInt8(30 + x / 20) }
        let issues = CaptureQuality.assess(gray: dark, width: 200, height: 200)
        #expect(issues.contains(.dark) && !issues.contains(.blurry) && !issues.contains(.lowContrast))
    }

    @Test func everyIssueHasPlainWordsAndATip() {
        for issue in CaptureIssue.allCases { #expect(!issue.title.isEmpty && issue.tip.count > 20) }
    }
}

@Suite struct ExtractionMergeTests {
    @Test func theClearerReadingOfEachValueWins() {
        let a = DocumentExtractor.extract(recognized: [RecognizedLine("Weight(lb)", confidence: 0.4), RecognizedLine("2O0.0", confidence: 0.3)])
        let b = DocumentExtractor.extract(recognized: [RecognizedLine("Weight(lb)", confidence: 0.95), RecognizedLine("200.0", confidence: 0.9),
                                                       RecognizedLine("Percent Body Fat(%) 22.4", confidence: 0.9)])
        let m = DocumentExtractor.merge(a, b)
        #expect(m.candidates.first { $0.kind == .weight }?.value == "200.0")
        #expect(m.candidates.first { $0.kind == .bodyFatPercent }?.value == "22.4")
        #expect(DocumentExtractor.missing(m) == [.skeletalMuscleMass])
        #expect(DocumentExtractor.wantsSecondPass(a))
    }

    @Test func aCompleteClearReadingNeedsNoSecondPass() {
        let r = DocumentExtractor.extract(lines: ["Weight 200.0 lb", "Percent Body Fat 22.4", "Skeletal Muscle Mass 90.5"])
        #expect(!DocumentExtractor.wantsSecondPass(r))
    }
}
