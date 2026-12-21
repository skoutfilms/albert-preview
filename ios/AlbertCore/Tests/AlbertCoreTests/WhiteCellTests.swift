import Foundation
import Testing
@testable import AlbertCore

// A blood count printed with its name and unit split across lines, as a
// common lab portal prints it. Fictional values.
@Suite struct WhiteCellTests {
    let split = [
        "CBC (INCLUDES DIFF/PLT) Collected: 10/02/2026 06:50 PM UTC Received: 10/02/2026 06:50 PM UTC",
        "WHITE BLOOD CELL", "5.2 3.8-10.8 Thousand", "5.0 07/14/2026 OW", "COUNT", "/uL",
        "RED BLOOD CELL", "4.90 4.20-5.80 Million/uL 4.80 07/14/2026 OW", "COUNT",
        "HEMOGLOBIN 14.1 13.2-17.1 g/dL 14.0 07/14/2026 OW",
        "PLATELET COUNT 251 140-400 Thousand", "240.0 07/14/2026 OW", "/uL",
    ]

    @Test func whiteCellsAreFoundWhenTheNameAndUnitWrap() {
        let c = LabExtractor.extract(lines: split).candidates
        let wbc = c.first { $0.marker.id == "wbc" }
        #expect(wbc?.value == "5.2")
        #expect(wbc?.unit == "Thousand/uL")
        // The previous result printed beside it is never taken as today's.
        #expect(c.first { $0.marker.id == "rbc" }?.value == "4.90")
        #expect(c.first { $0.marker.id == "platelets" }?.value == "251")
        #expect(c.first { $0.marker.id == "hemoglobin" }?.value == "14.1")
    }

    @Test func aDifferentialPercentIsNeverTakenAsTheCount() {
        let c = LabExtractor.extract(lines: ["ABSOLUTE", "2832 1500-7800 cells/uL", "NEUTROPHILS",
                                              "NEUTROPHILS 59 38-80 %"]).candidates
        #expect(!c.contains { $0.marker.id == "wbc" })
    }
}
