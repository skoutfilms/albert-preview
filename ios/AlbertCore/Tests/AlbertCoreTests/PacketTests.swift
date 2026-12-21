import Foundation
import Testing
@testable import AlbertCore

// Fictional record: names, values and sources are invented.
@Suite struct PacketTests {
    let z = TimeZone(identifier: "America/New_York")!
    let today = LocalDay(2026, 11, 24)
    func at(_ m: Int, _ d: Int, _ h: Int = 9) -> Date { LocalDay(2026, m, d).date(hour: h, minute: 0, in: z)! }
    func dose(_ id: String, _ name: String, _ m: Int, _ d: Int, _ amt: String, _ site: String) -> RecordItem {
        RecordItem(id: id, kind: .dose, date: at(m, d), title: name, detail: "\(amt) · \(site)")
    }
    func lab(_ id: String, _ key: String, _ name: String, _ m: Int, _ d: Int, _ v: Decimal, _ u: String, _ src: String) -> RecordItem {
        RecordItem(id: id, kind: .lab, date: at(m, d), title: name, detail: "\(v) \(u) · \(src)",
                   measure: RecordMeasure(key: key, name: name, value: v, unit: u))
    }
    func vital(_ id: String, _ key: String, _ name: String, _ v: Decimal, _ u: String) -> RecordItem {
        RecordItem(id: id, kind: .vital, date: at(10, 3, 14), title: name, detail: "\(v) \(u) · Pharmacy screen",
                   measure: RecordMeasure(key: key, name: name, value: v, unit: u))
    }

    var record: [RecordItem] {
        [dose("d1", "Sample Peptide 2", 10, 1, "250 mcg", "Left abdomen"),
         dose("d2", "Sample Peptide 2", 10, 8, "250 mcg", "Right abdomen"),
         dose("d3", "Sample Peptide 2", 11, 20, "300 mcg", "Left abdomen"),
         RecordItem(id: "s1", kind: .skip, date: at(11, 21), title: "Sample Peptide 2", detail: "Skipped"),
         dose("d4", "Sample Peptide 3", 11, 2, "1 mg", "site not recorded"),
         dose("old", "Sample Peptide 2", 5, 1, "200 mcg", "Left thigh"),
         lab("t1", "testosteroneTotal", "Total testosterone", 10, 20, 640, "ng/dL", "Sample October labs"),
         lab("t2", "estradiol", "Estradiol", 10, 20, 28, "pg/mL", "Sample October labs"),
         lab("t3", "glucose", "Glucose", 9, 2, 92, "mg/dL", "entered by hand"),
         vital("bs", "bpSystolic", "Systolic blood pressure", 126, "mmHg"),
         vital("bd", "bpDiastolic", "Diastolic blood pressure", 78, "mmHg"),
         vital("bp", "pulse", "Pulse", 71, "bpm"),
         RecordItem(id: "w1", kind: .weight, date: at(11, 23), title: "Weight", detail: "184.6 lb",
                    measure: RecordMeasure(key: "weight", name: "Weight", value: 184.6, unit: "lb")),
         RecordItem(id: "doc", kind: .document, date: at(11, 20), title: "Blood pressure photo", detail: "JPEG image · 2.5 MB"),
         RecordItem(id: "c1", kind: .checkIn, date: at(11, 22, 20), title: "Check-in", detail: "Slept 7 h · note: travel day")]
    }

    func build(_ cats: Set<PacketCategory>, _ p: PacketPeriod = .days90) -> RecordPacket {
        PacketBuilder.build(record, period: p, categories: cats, today: today, zone: z)
    }
    func section(_ p: RecordPacket, _ c: PacketCategory) -> PacketSection? { p.sections.first { $0.category == c } }

    @Test func dosesAreSummarisedPerEntryWithinThePeriod() {
        let rows = section(build([.doses]), .doses)!.groups[0].rows
        #expect(rows.map(\.name) == ["Sample Peptide 2", "Sample Peptide 3"])
        // The May dose is outside the last 90 days.
        #expect(rows[0].value == "300 mcg most recently · 3 doses, Oct 1 – Nov 20, 2026 · 1 skip")
        #expect(rows[0].source == "Logged in ALBERT")
    }

    @Test func sitesAreCountedAndUnrecordedSitesLeftOut() {
        let rows = section(build([.sites]), .sites)!.groups[0].rows
        #expect(rows.count == 1)
        #expect(rows[0].value == "Left abdomen ×2, Right abdomen ×1")
    }

    @Test func labsAreGroupedByCollectionWithTheirSource() {
        let s = section(build([.labs]), .labs)!
        #expect(s.groups.map(\.heading) == ["Collected Oct 20, 2026 · Sample October labs", "Collected Sep 2, 2026 · Entered by hand"])
        #expect(s.groups[0].rows.map(\.value) == ["28 pg/mL", "640 ng/dL"])
        #expect(s.groups[1].rows[0].source == "Entered by hand")
    }

    @Test func bloodPressureIsOneReadingWithItsPulse() {
        let rows = section(build([.bloodPressure]), .bloodPressure)!.groups[0].rows
        #expect(rows.count == 1)
        #expect(rows[0].value == "126/78 mmHg · pulse 71 bpm")
        #expect(rows[0].source == "Pharmacy screen")
    }

    @Test func filesAreNeverInThePacket() {
        let p = build(Set(PacketCategory.allCases), .all)
        #expect(!p.sections.flatMap(\.groups).flatMap(\.rows).contains { $0.value.contains("JPEG") || $0.name.contains("photo") })
    }

    @Test func anEmptyCategorySaysSoInsteadOfDisappearing() {
        let p = PacketBuilder.build(record, period: .days30, categories: [.labs, .doses], today: today, zone: z)
        #expect(section(p, .labs)?.isEmpty == true)
        #expect(PacketBuilder.preview(record, period: .days30, today: today, zone: z)[.labs] == "Nothing confirmed in this period")
    }

    @Test func manyWeighInsKeepTheNewestAndSaySo() {
        var items: [RecordItem] = []
        for d in 0..<30 {
            items.append(RecordItem(id: "w\(d)", kind: .weight, date: at(11, 24).addingTimeInterval(Double(-d) * 86_400), title: "Weight",
                                    detail: "180 lb", measure: RecordMeasure(key: "weight", name: "Weight", value: 180, unit: "lb")))
        }
        let s = section(PacketBuilder.build(items, period: .days90, categories: [.body], today: today, zone: z), .body)!
        #expect(s.rowCount == PacketBuilder.weighInLimit)
        #expect(s.note == "Showing the 20 most recent of 30 weigh-ins in this period.")
    }

    @Test func customDatesInEitherOrder() {
        let p = PacketBuilder.build(record, period: .custom, custom: (LocalDay(2026, 10, 31), LocalDay(2026, 10, 1)),
                                    categories: [.labs], today: today, zone: z)
        #expect(section(p, .labs)!.rowCount == 2)
        #expect(p.periodText == "Oct 1, 2026 – Oct 31, 2026")
    }

    @Test func countsLine() {
        #expect(build(PacketCategory.defaults).counts == ["4 doses", "3 lab values", "1 weigh-in", "1 vital reading"])
    }

    @Test func thePacketJudgesNothing() {
        let text = (build(Set(PacketCategory.allCases), .all).sections.flatMap(\.groups).flatMap { $0.rows.map { "\($0.name) \($0.value) \($0.source)" } }
                    + [RecordPacket.footer]).joined(separator: " ").lowercased()
        for word in ["normal", "high", "low", "elevated", "healthy", "should", "recommend", "range", "improv", "worse", "better"] {
            // Whole words: "thigh" is a site, not "high".
            #expect(text.range(of: "\\b\(word)", options: .regularExpression) == nil, "packet text contains \(word)")
        }
    }
}
