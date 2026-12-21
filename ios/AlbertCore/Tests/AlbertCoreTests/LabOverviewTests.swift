import Foundation
import Testing
@testable import AlbertCore

// The lab tile overview, with fictional values only.
@Suite struct LabOverviewTests {
    let doc = BodySource.document(title: "Sample hormone panel")
    let hand = BodySource.hand(device: "Sample Lab Co.")
    func e(_ id: String, _ m: String, _ v: Decimal, _ u: String, _ day: Int, _ s: BodySource, cmp: String = "") -> LabEntry {
        LabEntry(id: id, markerID: m, value: v, comparator: cmp, unit: u,
                 date: Date(timeIntervalSince1970: Double(day) * 86_400), source: s)
    }

    @Test func groupsAndOrdersByCatalog() {
        let s = LabOverview.sections([
            e("1", "ldl", 101, "mg/dL", 10, doc), e("2", "testosteroneFree", 85.2, "pg/mL", 20, doc),
            e("3", "testosteroneTotal", 640, "ng/dL", 20, doc), e("4", "hdl", 55, "mg/dL", 10, doc),
        ])
        #expect(s.map(\.group) == [.hormones, .lipids])
        #expect(s[0].tiles.map(\.marker.id) == ["testosteroneTotal", "testosteroneFree"])
        #expect(s[1].tiles.map(\.marker.id) == ["hdl", "ldl"])
    }

    @Test func latestIsShownAsRecordedAndSourcesAreCounted() {
        let all = [e("1", "testosteroneTotal", 610, "ng/dL", 5, hand), e("2", "testosteroneTotal", 640, "ng/dL", 20, doc),
                   e("3", "psa", 0.1, "ng/mL", 20, doc, cmp: "<")]
        let tiles = LabOverview.sections(all)[0].tiles
        let total = tiles.first { $0.marker.id == "testosteroneTotal" }!
        #expect(total.latest.display == "640 ng/dL")
        #expect(LabOverview.countText(total) == "2 values · 2 sources")
        #expect(tiles.first { $0.marker.id == "psa" }!.latest.display == "<0.1 ng/mL")
        // History keeps each value with its own source, newest first; nothing is averaged.
        #expect(LabOverview.history(all, markerID: "testosteroneTotal").map(\.source) == [doc, hand])
    }

    @Test func bodyCompositionCanBeLeftToItsOwnScreenAndIsAnEstimate() {
        let all = [e("1", "leanBodyMass", 150, "lb", 3, hand), e("2", "tsh", 1.9, "mIU/L", 3, doc)]
        #expect(LabOverview.sections(all, excluding: [.bodyComposition]).map(\.group) == [.thyroid])
        #expect(all[0].tags == [.estimate, .confirmed])
        #expect(all[1].tags == [.confirmed])
    }
}
