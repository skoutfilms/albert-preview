import Foundation
import Testing
@testable import AlbertCore

// Every report here is invented: names, numbers, dates and layout. The
// layouts imitate how common US lab PDFs read as text; no real person's
// results are used.

@Suite struct LabExtractionTests {
    /// A fictional report as a PDF text layer gives it: one row per line.
    static let report = [
        "Patient Information  Sample, Alex  DOB: 01/02/1985",
        "Specimen Information  Collected: 07/16/2026 08:12 AM",
        "Received: 07/16/2026 11:40 AM  Reported: 07/18/2026",
        "Quest Diagnostics Incorporated",
        "Test Name In Range Out Of Range Reference Range Lab",
        "TESTOSTERONE, FREE (DIALYSIS) AND TOTAL (MS)",
        "TESTOSTERONE, TOTAL, MS 512 250-1100 ng/dL EZ",
        "TESTOSTERONE, FREE 85.2 46.0-224.0 pg/mL EZ",
        "ESTRADIOL 31 H < OR = 29 pg/mL EZ",
        "PSA, TOTAL <0.1 < OR = 4.0 ng/mL",
        "GLUCOSE 101 H 65-99 mg/dL",
        "HEMOGLOBIN A1c 5.4 <5.7 % of total Hgb",
        "LIPID PANEL",
        "CHOLESTEROL, TOTAL 188 <200 mg/dL",
        "HDL CHOLESTEROL 52 > OR = 40 mg/dL",
        "TRIGLYCERIDES 97 <150 mg/dL",
        "LDL-CHOLESTEROL 112 H mg/dL (calc)",
        "CHOL/HDLC RATIO 3.6 <5.0 (calc)",
        "NON HDL CHOLESTEROL 136 H <130 mg/dL (calc)",
        "HEMOGLOBIN 15.1 13.2-17.1 g/dL",
        "HEMATOCRIT 45.0 38.5-50.0 %",
        "VITAMIN D,25-OH,TOTAL,IA 38 30-100 ng/mL",
        "TSH 1.85 0.40-4.50 mIU/L",
        "EGFR 98 > OR = 60 mL/min/1.73m2",
    ]

    func value(_ r: LabReading, _ id: String) -> LabCandidate? { r.candidates.first { $0.marker.id == id } }

    @Test func readsAFictionalPanelRowByRow() {
        let r = LabExtractor.extract(lines: Self.report)
        #expect(value(r, "testosteroneTotal").map { ($0.value, $0.unit) } ?? ("", "") == ("512", "ng/dL"))
        #expect(value(r, "testosteroneFree").map { ($0.value, $0.unit) } ?? ("", "") == ("85.2", "pg/mL"))
        #expect(value(r, "estradiol")?.value == "31")
        #expect(value(r, "glucose").map { ($0.value, $0.unit) } ?? ("", "") == ("101", "mg/dL"))
        #expect(value(r, "hba1c").map { ($0.value, $0.unit) } ?? ("", "") == ("5.4", "%"))
        #expect(value(r, "cholesterolTotal")?.value == "188")
        #expect(value(r, "hdl")?.value == "52")
        #expect(value(r, "triglycerides")?.value == "97")
        #expect(value(r, "ldl")?.value == "112")
        #expect(value(r, "hemoglobin").map { ($0.value, $0.unit) } ?? ("", "") == ("15.1", "g/dL"))
        #expect(value(r, "hematocrit").map { ($0.value, $0.unit) } ?? ("", "") == ("45.0", "%"))
        #expect(value(r, "vitaminD").map { ($0.value, $0.unit) } ?? ("", "") == ("38", "ng/mL"))
        #expect(value(r, "tsh").map { ($0.value, $0.unit) } ?? ("", "") == ("1.85", "mIU/L"))
        #expect(value(r, "egfr").map { ($0.value, $0.unit) } ?? ("", "") == ("98", "mL/min/1.73m2"))
        // In the order they are printed, so review reads like the paper.
        #expect(r.candidates.first?.marker.id == "testosteroneTotal")
    }

    @Test func aLimitIsKeptAsALimit() {
        let psa = value(LabExtractor.extract(lines: Self.report), "psa")
        #expect(psa?.value == "0.1")
        #expect(psa?.comparator == "<")
        #expect(psa?.display == "<0.1 ng/mL")
    }

    @Test func rangesFlagsAndRatiosAreNeverRead() {
        let r = LabExtractor.extract(lines: Self.report)
        // The lab's own flag and range are never part of the proposal.
        #expect(value(r, "estradiol")?.display == "31 pg/mL")
        #expect(!r.candidates.contains { $0.value == "250" || $0.value == "1100" || $0.value == "29" })
        // Ratios and "non-HDL" are different tests, not total cholesterol or HDL.
        #expect(r.candidates.filter { $0.marker.id == "cholesterolTotal" }.count == 1)
        #expect(value(r, "cholesterolTotal")?.value == "188")
        #expect(value(r, "hdl")?.value == "52")
        // A panel heading that names two tests proposes neither.
        #expect(value(r, "testosteroneFree")?.sourceText == "TESTOSTERONE, FREE 85.2 46.0-224.0 pg/mL EZ")
    }

    @Test func theCollectionDateNotTheBirthOrReportDate() {
        let r = LabExtractor.extract(lines: Self.report)
        #expect(r.date == LocalDay(2026, 7, 16))
        #expect(r.dateSource?.contains("Collected") == true)
        #expect(r.provider == "Quest Diagnostics")
    }

    @Test func aDateWithoutTheWordCollectedSkipsBirthAndReportLines() {
        let r = LabExtractor.extract(lines: ["DOB 03/04/2001", "Reported 09/02/2026", "Drawn 08/30/2026", "TSH 2.1 mIU/L"])
        #expect(r.date == LocalDay(2026, 8, 30))
    }

    @Test func aTableReadCellByCell() {
        // Photos and some PDFs give each cell its own line.
        let r = LabExtractor.extract(lines: ["Test", "Result", "Units", "Reference interval",
                                             "Testosterone, Serum", "640", "ng/dL", "264-916",
                                             "Free Testosterone(Direct)", "14.2", "pg/mL", "8.7-25.1",
                                             "Prostate Specific Ag", "0.6", "ng/mL", "0.0-4.0"])
        #expect(value(r, "testosteroneTotal").map { ($0.value, $0.unit) } ?? ("", "") == ("640", "ng/dL"))
        #expect(value(r, "testosteroneFree").map { ($0.value, $0.unit) } ?? ("", "") == ("14.2", "pg/mL"))
        #expect(value(r, "testosteroneTotal")?.sourceText == "Testosterone, Serum / 640")
        #expect(value(r, "testosteroneTotal")?.printedName == "Testosterone, Serum")
    }

    @Test func aResultIsNotTakenFromTheNextTest() {
        let r = LabExtractor.extract(lines: ["GLUCOSE", "INSULIN 8.1 uIU/mL"])
        #expect(value(r, "glucose") == nil)
        #expect(value(r, "insulin")?.value == "8.1")
    }

    @Test func noUnitPrintedLeavesItForThePerson() {
        let r = LabExtractor.extract(lines: ["IGF-1 180"])
        // "IGF-1" names the test; "1" is not the result.
        #expect(value(r, "igf1")?.value == "180")
        #expect(value(r, "igf1")?.unit == "")
    }

    @Test func wordsThatOnlyLookLikeTestNamesAreIgnored() {
        let r = LabExtractor.extract(lines: ["Alternate collection site 4", "Astoria lab 12", "Fasting: Yes",
                                             "Glucose tolerance comments follow"])
        #expect(r.candidates.isEmpty)
    }

    @Test func impossibleNumbersAreNoise() {
        let r = LabExtractor.extract(lines: ["Hematocrit 450", "RBC 4.9 Million/uL"])
        #expect(value(r, "hematocrit") == nil)
        #expect(value(r, "rbc")?.unit == "Million/uL")
    }

    @Test func eachTestIsProposedOnce() {
        let r = LabExtractor.extract(lines: ["TSH 1.85 mIU/L", "Comment: TSH 3.0 mIU/L repeated"])
        #expect(r.candidates.filter { $0.marker.id == "tsh" }.count == 1)
        #expect(value(r, "tsh")?.value == "1.85")
    }

    @Test func thousandsSeparators() {
        let r = LabExtractor.extract(lines: ["Testosterone, Total 1,050 ng/dL"])
        #expect(value(r, "testosteroneTotal")?.value == "1050")
    }

    @Test func confidenceIsTheWeakerOfNameAndNumber() {
        let r = LabExtractor.extract(recognized: [RecognizedLine("Ferritin", confidence: 0.9),
                                                  RecognizedLine("1l2 ng/mL", confidence: 0.3),
                                                  RecognizedLine("Ferritin 112 ng/mL", confidence: 0.95)])
        // "1l2" is not a number, so the clear line is not reached either: one name, one value.
        #expect(r.candidates.count <= 1)
        let merged = LabExtractor.merge(
            LabExtractor.extract(recognized: [RecognizedLine("TSH 1.8 mIU/L", confidence: 0.4)]),
            LabExtractor.extract(recognized: [RecognizedLine("TSH 1.85 mIU/L", confidence: 0.9)]))
        #expect(value(merged, "tsh")?.value == "1.85")
        #expect(value(merged, "tsh")?.needsCareCheck == false)
    }

    @Test func theCatalogHoldsNoRanges() {
        // Names and units only. If a field for ranges or targets is ever
        // added, this product rule needs a decision first.
        let fields = Mirror(reflecting: LabCatalog.markers[0]).children.compactMap(\.label)
        #expect(Set(fields) == ["id", "name", "group", "labels", "excluded", "units", "possible", "askedAs"])
        #expect(Set(LabCatalog.markers.map(\.id)).count == LabCatalog.markers.count)
    }
}

// MARK: Asking about lab values

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 11, 22)
private func on(_ m: Int, _ d: Int) -> Date { LocalDay(2026, m, d).date(hour: 12, minute: 0, in: zone)! }

private func lab(_ id: String, _ marker: String, _ m: Int, _ d: Int, _ value: Decimal, _ unit: String,
                 comparator: String = "", from doc: String = "Sample Quest panel") -> RecordItem {
    let mk = LabCatalog.marker(marker)!
    return RecordItem(id: id, kind: .lab, date: on(m, d), title: mk.name,
                      detail: LabValueText.display(value: "\(value)", comparator: comparator, unit: unit),
                      keywords: mk.labels + [doc, "Quest Diagnostics"], sources: [.fromDocument],
                      measure: RecordMeasure(key: mk.id, name: mk.name, value: value, unit: unit, comparator: comparator))
}

private let record: [RecordItem] = [
    lab("t-jul", "testosteroneTotal", 7, 16, 512, "ng/dL"),
    lab("ft-jul", "testosteroneFree", 7, 16, 85.2, "pg/mL"),
    lab("d-jul", "vitaminD", 7, 16, 38, "ng/mL"),
    lab("t-oct", "testosteroneTotal", 10, 20, 640, "ng/dL", from: "Sample October labs"),
    lab("psa-jul", "psa", 7, 16, 0.1, "ng/mL", comparator: "<"),
    lab("psa-oct", "psa", 10, 20, 0.2, "ng/mL", from: "Sample October labs"),
    .init(id: "doc-jul", kind: .document, date: on(7, 16), title: "Sample Quest panel", detail: "PDF · 40 KB"),
    .init(id: "supp", kind: .supplement, date: on(11, 1), title: "Vitamin D3", detail: "5000 IU"),
    .init(id: "w1", kind: .weight, date: on(8, 1), title: "Weight", detail: "200 lb",
          measure: RecordMeasure(key: "weight", name: "Weight", value: 200, unit: "lb")),
    .init(id: "w2", kind: .weight, date: on(9, 1), title: "Weight", detail: "196.5 lb",
          measure: RecordMeasure(key: "weight", name: "Weight", value: 196.5, unit: "lb")),
    .init(id: "w3", kind: .weight, date: on(10, 1), title: "Weight", detail: "194 lb",
          measure: RecordMeasure(key: "weight", name: "Weight", value: 194, unit: "lb")),
]

@Suite struct LabQueryTests {
    func q(_ s: String) -> RecordQuery { RecordQuery.parse(s, today: today) }
    func ids(_ s: String) -> [String] { q(s).run(record, zone: zone).map(\.id) }

    @Test func aTestNameAndAMonth() {
        #expect(ids("What was my testosterone in July?") == ["t-jul", "ft-jul"])
        #expect(ids("free testosterone") == ["ft-jul"])
        #expect(ids("total testosterone in october") == ["t-oct"])
    }

    @Test func vitaminDIsATestNameNotTheSupplementsKind() {
        let query = q("vitamin d")
        #expect(query.kinds.isEmpty)
        // Both the lab value and the supplement entry answer it; ALBERT does not guess which was meant.
        #expect(Set(ids("vitamin d")) == ["d-jul", "supp"])
        #expect(ids("vitamin d lab values") == ["d-jul"])
    }

    @Test func labsMeansValuesAndReports() {
        #expect(Set(ids("labs in july")) == ["t-jul", "ft-jul", "d-jul", "psa-jul", "doc-jul"])
        #expect(Set(ids("all confirmed lab values from quest")) == ["t-jul", "ft-jul", "d-jul", "psa-jul", "t-oct", "psa-oct"])
        #expect(ids("bloodwork october") == ["t-oct", "psa-oct"])
    }

    @Test func theNewestFew() {
        let query = q("show my last three weigh-ins")
        #expect(query.limit == 3)
        #expect(ids("show my last three weigh-ins") == ["w3", "w2", "w1"])
        #expect(ids("last 2 weights") == ["w3", "w2"])
        // A period is still a period.
        #expect(q("last 30 days").limit == nil)
        #expect(q("last 30 days").from == today.adding(days: -29))
    }

    @Test func aRangeOfMonths() {
        let query = q("Difference in testosterone between July and October")
        #expect(query.intent == .compare)
        #expect(query.from == LocalDay(2026, 7, 1) && query.through == LocalDay(2026, 10, 31))
        #expect(query.periodLabel == "July–October 2026")
        // A range that crosses New Year reaches back.
        let winter = q("weight from november to february")
        #expect(winter.from == LocalDay(2025, 11, 1) && winter.through == LocalDay(2026, 2, 28))
    }

    @Test func comparingIsArithmeticOnConfirmedValues() {
        let query = q("Difference in total testosterone between July and October")
        let c = query.comparisons(query.run(record, zone: zone))
        #expect(c.count == 1)
        #expect(c[0].name == "Total testosterone")
        #expect(c[0].first.id == "t-jul" && c[0].last.id == "t-oct")
        #expect(c[0].differenceText == "+128 ng/dL")
        let w = q("compare weight between august and october")
        #expect(w.comparisons(w.run(record, zone: zone)).first?.differenceText == "−6 lb")
    }

    @Test func noDifferenceWhenItWouldNotBeArithmetic() {
        let psa = q("compare psa between july and october")
        let c = psa.comparisons(psa.run(record, zone: zone))
        #expect(c.first?.difference == nil)
        #expect(c.first?.noDifferenceReason?.contains("limit") == true)
        let one = q("compare free testosterone between july and october")
        #expect(one.comparisons(one.run(record, zone: zone)).first?.noDifferenceReason == "Only one value in this period.")
    }

    @Test func compareGivesEachTestItsOwnLine() {
        let query = q("compare testosterone between july and october")
        let names = query.comparisons(query.run(record, zone: zone)).map(\.name)
        #expect(names == ["Total testosterone", "Free testosterone"])
    }

    @Test func nothingIsInventedForATestNeverRecorded() {
        #expect(ids("tsh").isEmpty)
        #expect(ids("what was my glucose in july").isEmpty)
    }
}

// MARK: Backups

@Suite struct LabBackupTests {
    static let at = Date(timeIntervalSince1970: 1_784_000_000)
    static func value(_ id: UUID = UUID(), _ v: String = "512") -> BackupFile.LabValue {
        .init(id: id, markerID: "testosteroneTotal", name: "Total testosterone", printedName: "TESTOSTERONE, TOTAL, MS",
              value: v, comparator: "", unit: "ng/dL", collectedAt: at, recordedAt: at, sourceAttachmentID: nil,
              sourceText: "TESTOSTERONE, TOTAL, MS 512 250-1100 ng/dL", provider: "Quest Diagnostics")
    }
    static func file(_ labs: [BackupFile.LabValue], removed: [BackupFile.RemovedLabValue] = []) -> BackupFile {
        var f = BackupFile(exportedAt: at, compounds: [], sites: [], plans: [], logs: [])
        f.labValues = labs; f.removedLabValues = removed
        return f
    }

    @Test func labValuesRoundTripWithTheirCounts() throws {
        let f = Self.file([Self.value(), Self.value(UUID(), "640")],
                          removed: [.init(id: UUID(), value: Self.value(UUID(), "1"), removedAt: Self.at)])
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(back.labValues == f.labValues)
        #expect(back.removedLabValues == f.removedLabValues)
        #expect(manifest?.labValueCount == 2)
        #expect(manifest?.removedLabValueCount == 1)
    }

    @Test func aRemovedValueCannotAlsoBeLive() throws {
        let v = Self.value()
        let f = Self.file([v], removed: [.init(id: UUID(), value: v, removedAt: Self.at)])
        #expect(throws: BackupError.self) { try BackupCodec.decodeVerified(try BackupCodec.encode(f)) }
        #expect(throws: BackupError.self) { try BackupCodec.decodeVerified(try BackupCodec.encode(Self.file([Self.value(UUID(), "abc")]))) }
    }

    @Test func mergeNeverResurrectsOrRemoves() {
        let live = Self.value(), removedHere = Self.value(), newOne = Self.value()
        var existing = ExistingRecords()
        existing.labValues = [live.id]
        existing.removedLabValues = [removedHere.id]
        let gone = BackupFile.RemovedLabValue(id: UUID(), value: live, removedAt: Self.at)
        let plan = BackupMerge.plan(Self.file([live, removedHere, newOne], removed: [gone]), existing: existing)
        #expect(plan.labValues.map(\.id) == [newOne.id])
        // The value is live on this device, so a removal from elsewhere does not apply.
        #expect(plan.removedLabValues.isEmpty)
        #expect(plan.alreadyPresent == 3)
    }

    @Test func olderBackupsHaveNoLabValues() throws {
        let f = BackupFile(exportedAt: Self.at, compounds: [], sites: [], plans: [], logs: [])
        let (back, manifest) = try BackupCodec.decodeVerified(try BackupCodec.encode(f))
        #expect(back.labValues == nil)
        #expect(manifest?.labValueCount == nil)
    }
}

@Suite struct LabJoinedTextTests {
    /// How a PDF text layer can come back: table rows joined into paragraphs.
    /// Fictional values; the shape is the point.
    static let joined = [
        "SAMPLE LABORATORY REPORT - FICTIONAL TEST DATA",
        "Patient: Sample, Alex DOB: 01/02/1985 Specimen ID: TEST-0000 Collected: 07/16/2026 08:12 AM Received: 07/16/2026 11:40 AM Reported: 07/18/2026 Performed by Quest Diagnostics (fictional sample)",
        "Test Name In Range Out Of Range Reference Range TESTOSTERONE, FREE (DIALYSIS) AND TOTAL (MS) TESTOSTERONE, TOTAL, MS 512 250-1100 ng/dL TESTOSTERONE, FREE 85.2 46.0-224.0 pg/mL ESTRADIOL 31 H < OR = 29 pg/mL PSA, TOTAL <0.1 < OR = 4.0 ng/mL GLUCOSE 101 H 65-99 mg/dL HEMOGLOBIN A1c 5.4 <5.7 % of total Hgb CHOLESTEROL, TOTAL 188 <200 mg/dL HDL CHOLESTEROL 52 > OR = 40 mg/dL TRIGLYCERIDES 97 <150 mg/dL LDL-CHOLESTEROL 112 H mg/dL (calc) CHOL/HDLC RATIO 3.6 <5.0 (calc)",
        "NON HDL CHOLESTEROL 136 H <130 mg/dL HEMOGLOBIN 15.1 13.2-17.1 g/dL HEMATOCRIT 45.0 38.5-50.0 %",
        "VITAMIN D,25-OH,TOTAL,IA 38 30-100 ng/mL TSH 1.85 0.40-4.50 mIU/L",
        "Comment: AST and ALT were not ordered. Free PSA 22 % is a separate test.",
    ]

    func v(_ r: LabReading, _ id: String) -> String? { r.candidates.first { $0.marker.id == id }?.display }

    @Test func rowsJoinedIntoParagraphsAreSplitAtTestNames() {
        let r = LabExtractor.extract(lines: Self.joined)
        #expect(v(r, "testosteroneTotal") == "512 ng/dL")
        #expect(v(r, "testosteroneFree") == "85.2 pg/mL")
        #expect(v(r, "estradiol") == "31 pg/mL")
        #expect(v(r, "psa") == "<0.1 ng/mL")
        #expect(v(r, "glucose") == "101 mg/dL")
        #expect(v(r, "hba1c") == "5.4 %")
        #expect(v(r, "cholesterolTotal") == "188 mg/dL")
        #expect(v(r, "hdl") == "52 mg/dL")
        #expect(v(r, "triglycerides") == "97 mg/dL")
        #expect(v(r, "ldl") == "112 mg/dL")
        #expect(v(r, "hemoglobin") == "15.1 g/dL")
        #expect(v(r, "hematocrit") == "45.0 %")
        #expect(v(r, "vitaminD") == "38 ng/mL")
        #expect(v(r, "tsh") == "1.85 mIU/L")
        #expect(r.candidates.count == 14)
        #expect(r.date == LocalDay(2026, 7, 16))
        #expect(r.provider == "Quest Diagnostics")
        // Each value's source is its own row, not the whole paragraph.
        #expect(r.candidates.first { $0.marker.id == "glucose" }?.sourceText == "GLUCOSE 101 H 65-99 mg/dL")
    }

    @Test func nonHDLIsNeverHDL() {
        let r = LabExtractor.extract(lines: ["NON HDL CHOLESTEROL 136 H <130 mg/dL HEMOGLOBIN 15.1 g/dL"])
        #expect(v(r, "hdl") == nil)
        #expect(v(r, "cholesterolTotal") == nil)
        #expect(v(r, "hemoglobin") == "15.1 g/dL")
    }

    @Test func proseIsNotSplit() {
        let r = LabExtractor.extract(lines: ["Comment: AST and ALT were not ordered; values 40 and 45 are examples."])
        #expect(r.candidates.isEmpty)
    }
}

// MARK: Body composition and vitals (fictional scans and readings)

@Suite struct ScanAndVitalsTests {
    func v(_ r: LabReading, _ id: String) -> String? { r.candidates.first { $0.marker.id == id }?.display }

    @Test func anInBodyStylePrintoutBeyondTheFirstThree() {
        let lines = ["InBody570 Body Composition Analysis (fictional)", "Test Date 03/14/2026",
                     "Weight 200.0 lbs (155.4~210.2)", "Skeletal Muscle Mass 90.5 lbs", "Body Fat Mass 44.8 lbs (17.6~35.2)",
                     "Total Body Water 114.2 lbs", "Percent Body Fat 22.4 %", "BMI 28.7 kg/m2 (18.5~25.0)",
                     "Visceral Fat Level 9", "Basal Metabolic Rate 1865 kcal"]
        let r = LabExtractor.extract(lines: lines)
        #expect(v(r, "bodyFatMass") == "44.8 lb")
        #expect(v(r, "totalBodyWater") == "114.2 lb")
        #expect(v(r, "bmiPrinted") == "28.7 kg/m²")
        #expect(v(r, "visceralFatLevel") == "9 level")
        #expect(v(r, "bmr") == "1865 kcal")
        #expect(r.provider == "InBody")
        // Weight, body fat % and muscle stay with the body-composition reader, never proposed twice.
        #expect(!r.candidates.contains { ["weight", "bodyFatPercent", "skeletalMuscleMass"].contains($0.marker.id) })
        #expect(r.candidates.allSatisfy { $0.marker.group == .bodyComposition })
        let body = DocumentExtractor.extract(lines: lines)
        #expect(body.candidates.map(\.kind) == [.weight, .bodyFatPercent, .skeletalMuscleMass])
    }

    @Test func aDXAStyleSummary() {
        let lines = ["DXA Body Composition (fictional)", "Total Body % Fat 24.1", "Android % Fat 30.2", "Gynoid % Fat 26.5",
                     "Total Fat Mass 47.9 lb", "Total Lean Mass 143.2 lb", "VAT Mass 1.42 lb", "Total Body BMD 1.214 g/cm2",
                     "Trunk Fat Mass 25.0 lb"]
        let r = LabExtractor.extract(lines: lines)
        #expect(v(r, "androidFat") == "30.2 %")
        #expect(v(r, "gynoidFat") == "26.5 %")
        #expect(v(r, "bodyFatMass") == "47.9 lb")
        #expect(v(r, "leanBodyMass") == "143.2 lb")
        #expect(v(r, "visceralFat") == "1.42 lb")
        #expect(v(r, "boneDensity") == "1.214 g/cm²")
        #expect(r.provider == "DXA")
        // Total body fat % goes to the existing body-fat reading; regions don't.
        let body = DocumentExtractor.extract(lines: lines)
        #expect(body.candidates.first { $0.kind == .bodyFatPercent }?.value == "24.1")
    }

    @Test func bloodPressureIsTwoValuesFromOneReading() {
        let r = LabExtractor.extract(lines: ["Blood pressure: 128/82 mmHg", "Pulse 64 bpm", "SpO2 98 %"])
        #expect(v(r, "bpSystolic") == "128 mmHg")
        #expect(v(r, "bpDiastolic") == "82 mmHg")
        #expect(v(r, "pulse") == "64 bpm")
        #expect(v(r, "spo2") == "98 %")
        #expect(r.candidates.first { $0.marker.id == "bpSystolic" }?.marker.group.recordKind == .vital)
        // A date is not a blood pressure.
        #expect(LabExtractor.bloodPressure(in: "BP taken 07/16") == nil)
        #expect(LabExtractor.bloodPressure(in: "Blood pressure 82/128") == nil)
    }
}

private let qZone = TimeZone(identifier: "America/New_York")!
private let qToday = LocalDay(2026, 11, 22)
private func at(_ m: Int, _ d: Int, _ y: Int = 2026) -> Date { LocalDay(y, m, d).date(hour: 12, minute: 0, in: qZone)! }
private func reading(_ id: String, _ key: String, _ name: String, _ kind: RecordKind, _ date: Date, _ v: Decimal, _ unit: String,
                     keywords: [String] = []) -> RecordItem {
    RecordItem(id: id, kind: kind, date: date, title: name, detail: "\(v) \(unit)", keywords: keywords,
               measure: RecordMeasure(key: key, name: name, value: v, unit: unit))
}
private let scans: [RecordItem] = [
    reading("bf-mar", "bodyFatPercent", "Body fat", .measurement, at(3, 14), 24.1, "%", keywords: ["Sample March DXA"]),
    reading("bf-jun", "bodyFatPercent", "Body fat", .measurement, at(6, 2), 22.0, "%", keywords: ["Sample InBody June"]),
    reading("bf-oct", "bodyFatPercent", "Body fat", .measurement, at(10, 5), 20.3, "%", keywords: ["Sample InBody October"]),
    reading("fm-oct", "bodyFatMass", "Body fat mass", .measurement, at(10, 5), 40.6, "lb",
            keywords: LabCatalog.marker("bodyFatMass")!.searchPhrases + ["InBody"]),
    reading("smm-oct", "skeletalMuscleMass", "Skeletal muscle mass", .measurement, at(10, 5), 91.0, "lb"),
    reading("bf-2025", "bodyFatPercent", "Body fat", .measurement, at(11, 1, 2025), 26.0, "%"),
    reading("sys", "bpSystolic", "Systolic blood pressure", .vital, at(11, 20), 128, "mmHg",
            keywords: LabCatalog.marker("bpSystolic")!.searchPhrases),
    reading("dia", "bpDiastolic", "Diastolic blood pressure", .vital, at(11, 20), 82, "mmHg",
            keywords: LabCatalog.marker("bpDiastolic")!.searchPhrases),
]

@Suite struct LibrarianQueryTests {
    func q(_ s: String) -> RecordQuery { RecordQuery.parse(s, today: qToday) }
    func ids(_ s: String) -> [String] { q(s).run(scans, zone: qZone).map(\.id) }

    @Test func howHasBodyFatChangedSinceTheMarchDXA() {
        let query = q("How has my body fat changed since the March DXA?")
        #expect(query.intent == .compare)
        #expect(query.sources.isEmpty)          // "changed" is not "corrected" here
        #expect(query.from == LocalDay(2026, 3, 1) && query.through == qToday)
        #expect(query.periodLabel == "Since March 2026")
        let c = query.comparisons(query.run(scans, zone: qZone))
        let pct = c.first { $0.first.measure?.key == "bodyFatPercent" }
        // The DXA anchors the date; the later InBody scans still count.
        #expect(pct?.first.id == "bf-mar" && pct?.last.id == "bf-oct")
        #expect(pct?.differenceText == "−3.8 %")
        #expect(pct?.count == 3)
        // Muscle was not asked about.
        #expect(!c.contains { $0.first.measure?.key == "skeletalMuscleMass" })
    }

    @Test func sinceAYear() {
        #expect(q("body fat since 2025").from == LocalDay(2025, 1, 1))
        #expect(Set(ids("body fat since 2025")).contains("bf-2025"))
    }

    @Test func bloodPressureFindsBothNumbers() {
        #expect(Set(ids("blood pressure")) == ["sys", "dia"])
        #expect(Set(ids("vitals")) == ["sys", "dia"])
    }

    @Test func theNewestFewInBodyValues() {
        #expect(ids("show my last three inbody results") == ["bf-oct", "fm-oct", "bf-jun"]
                || ids("show my last three inbody results") == ["fm-oct", "bf-oct", "bf-jun"])
    }
}

@Suite struct LabWrappedCellTests {
    /// How a clinical-network printout of a lab report comes back from its
    /// text layer: long test names wrap inside their cell, so a name, its
    /// value and the end of its unit land on separate lines. Fictional
    /// values and names; the layout is the point.
    static let wrapped = [
        "Sample Clinic Result 07/18/2026",
        "PATIENT INFORMATION:",
        "Alex Sample",
        "DOB: 01/02/1985",
        "Collection Date: 07/16/2026 06:00 AM",
        "UTC",
        "Test In Range Out Of Range Reference Range Previous Result Date Lab",
        "COMPREHENSIVE METABOLIC PANEL UTC",
        "Collected: 07/16/2026 06:00 AM UTC Received: 07/16/2026 03:10 PM",
        "GLUCOSE 92 65-99 mg/dL 95.0 04/10/2026 XA",
        "UREA NITROGEN",
        "14 7-25 mg/dL 15.0 04/10/2026 XA",
        "(BUN)",
        "CREATININE 1.02 0.70-1.30 mg/dL 0.99 04/10/2026 XA",
        "EGFR 88 > OR = 60 mL/min",
        "90.0 04/10/2026 XA",
        "/1.73m2",
        "CALCIUM 9.9 H 8.6-10.3 mg/dL",
        "ALBUMIN/GLOBULIN",
        "1.6 1.0-2.5 (calc) 1.7 04/10/2026 XA",
        "RATIO",
        "ALKALINE",
        "BILIRUBIN, TOTAL 0.5 0.2-1.2 mg/dL 0.6 04/10/2026 XA",
        "41 35-144 U/L 40.0 04/10/2026 XA",
        "PHOSPHATASE",
        "AST 21 10-35 U/L 19.0 04/10/2026 XA",
        "CBC (INCLUDES DIFF/PLT) Collected: 07/16/2026 06:00 AM UTC Received: 07/16/2026 03:10 PM UTC",
        "WHITE BLOOD CELL",
        "COUNT",
        "5.6 3.8-10.8 Thousand",
        "/uL",
        "XA",
        "RED BLOOD CELL",
        "4.90 4.20-5.80 Million/uL XA",
        "COUNT",
        "HEMOGLOBIN 14.6 13.2-17.1 g/dL XA",
        "PLATELET COUNT 251 140-400 Thousand",
        "XA",
        "/uL",
        "ABSOLUTE",
        "3100 1500-7800 cells/uL XA",
        "NEUTROPHILS",
        "ABSOLUTE",
        "1900 850-3900 cells/uL XA",
        "LYMPHOCYTES",
        "SEX HORMONE BINDING GLOBULIN Collected: 07/16/2026 06:00 AM UTC Received: 07/16/2026 03:10 PM UTC",
        "SEX HORMONE",
        "BINDING GLOBULIN",
        "38 10-50 nmol/L 35.0 04/10/2026 XB",
        "TESTOSTERONE, TOTAL, MALES (ADULT), IA PM UTC",
        "Collected: 07/16/2026 06:00 AM UTC Received: 07/16/2026 03:10",
        "TESTOSTERONE,",
        "TOTAL, MALES",
        "(ADULT), IA",
        "602 250-827 ng/dL 410.0 04/10/2026 XA",
        "ESTRADIOL 28 < OR = 39 pg/mL 30.0 04/10/2026 XA",
        "Reference range established on a sample population.",
        "Performed by Quest Diagnostics (fictional sample)",
    ]

    func c(_ r: LabReading, _ id: String) -> LabCandidate? { r.candidates.first { $0.marker.id == id } }

    @Test func wrappedNamesValuesAndUnitsAreRejoined() {
        let r = LabExtractor.extract(lines: Self.wrapped)
        #expect(c(r, "glucose")?.display == "92 mg/dL")
        #expect(c(r, "creatinine")?.display == "1.02 mg/dL")
        #expect(c(r, "egfr")?.display == "88 mL/min/1.73m2")
        #expect(c(r, "ast")?.display == "21 U/L")
        #expect(c(r, "wbc")?.display == "5.6 Thousand/uL")
        #expect(c(r, "rbc")?.display == "4.90 Million/uL")
        #expect(c(r, "hemoglobin")?.display == "14.6 g/dL")
        #expect(c(r, "platelets")?.display == "251 Thousand/uL")
        #expect(c(r, "shbg")?.display == "38 nmol/L")
        #expect(c(r, "testosteroneTotal")?.display == "602 ng/dL")
        #expect(c(r, "estradiol")?.display == "28 pg/mL")
        #expect(r.candidates.count == 11)
        #expect(r.date == LocalDay(2026, 7, 16))
        #expect(r.provider == "Quest Diagnostics")
    }

    @Test func rejoinedRowsReadCleanly() {
        let r = LabExtractor.extract(lines: Self.wrapped)
        #expect(c(r, "wbc")?.printedName == "WHITE BLOOD CELL COUNT")
        #expect(c(r, "rbc")?.printedName == "RED BLOOD CELL COUNT")
        #expect(c(r, "shbg")?.printedName == "SEX HORMONE BINDING GLOBULIN")
        #expect(c(r, "shbg")?.sourceText == "SEX HORMONE BINDING GLOBULIN 38 10-50 nmol/L 35.0 04/10/2026 XB")
        #expect(c(r, "testosteroneTotal")?.printedName == "TESTOSTERONE, TOTAL, MALES (ADULT), IA")
        #expect(c(r, "platelets")?.sourceText == "PLATELET COUNT 251 140-400 Thousand/uL")
    }

    @Test func piecesOnEitherSideOfAValueJoinTheRightRow() {
        let rows = LabRows.reassemble(Self.wrapped.map { RecognizedLine($0) }).map(\.text)
        #expect(rows.contains("UREA NITROGEN (BUN) 14 7-25 mg/dL 15.0 04/10/2026 XA"))
        #expect(rows.contains("ALBUMIN/GLOBULIN RATIO 1.6 1.0-2.5 (calc) 1.7 04/10/2026 XA"))
        #expect(rows.contains("ALKALINE PHOSPHATASE 41 35-144 U/L 40.0 04/10/2026 XA"))
        #expect(rows.contains("ABSOLUTE NEUTROPHILS 3100 1500-7800 cells/uL XA"))
        #expect(rows.contains("ABSOLUTE LYMPHOCYTES 1900 850-3900 cells/uL XA"))
        #expect(rows.contains("EGFR 88 > OR = 60 mL/min/1.73m2"))
    }

    @Test func aSectionHeadingLosesItsCollectionStamp() {
        // Some text layers drop the wrapped name and keep only the heading.
        let lines = ["SEX HORMONE BINDING GLOBULIN Collected: 07/16/2026 06:00 AM UTC Received: 07/16/2026 03:10 PM UTC",
                     "38 10-50 nmol/L 35.0 04/10/2026 XB"]
        let r = LabExtractor.extract(lines: lines)
        #expect(c(r, "shbg")?.display == "38 nmol/L")
        #expect(c(r, "shbg")?.sourceText == "SEX HORMONE BINDING GLOBULIN / 38 10-50 nmol/L 35.0 04/10/2026 XB")
        #expect(r.date == LocalDay(2026, 7, 16))
    }

    @Test func aPoundsUnitReadAsCapitalIStillCounts() {
        let r = LabExtractor.extract(lines: ["Body Fat Mass (Ib)", "38.9", "Lean Body Mass (Ibs) 145.7"])
        #expect(c(r, "bodyFatMass")?.display == "38.9 lb")
        #expect(c(r, "leanBodyMass")?.display == "145.7 lb")
    }

    @Test func ordinaryTextIsNeverMerged() {
        let lines = ["Patient: Alex Sample", "Weight", "180.2 lb", "Notes from the visit", "12 weeks in"]
        let rows = LabRows.reassemble(lines.map { RecognizedLine($0) }).map(\.text)
        #expect(rows == lines)
    }

    @Test func aTestNameAfterAValueStartsItsOwnRow() {
        // "HDL CHOLESTEROL" is a test of its own, never the end of the row above.
        let lines = ["TRIGLYCERIDES", "97 <150 mg/dL", "HDL CHOLESTEROL", "LDL CHOLESTEROL 110 mg/dL"]
        let r = LabExtractor.extract(lines: lines)
        #expect(c(r, "triglycerides")?.display == "97 mg/dL")
        #expect(c(r, "triglycerides")?.printedName == "TRIGLYCERIDES")
        #expect(c(r, "ldl")?.display == "110 mg/dL")
    }

    @Test func aReportMissingKeyTestsCanSaySo() {
        let r = LabExtractor.extract(lines: Self.wrapped)
        #expect(r.keyMarkersNotFound.map(\.id) == ["testosteroneFree", "hba1c", "cholesterolTotal", "hdl", "ldl", "triglycerides"])
        // A scan with no lab tests names nothing as missing.
        #expect(LabExtractor.extract(lines: ["Body Fat Mass 35.2 lb", "Visceral Fat Level 9"]).keyMarkersNotFound.isEmpty)
    }
}

@Suite struct ReadingDisplayTests {
    /// A pharmacy kiosk's results screen: the numbers first, the labels
    /// under them, then an explanation. Fictional values; the layout is the point.
    static let kiosk = [
        "Blood Pressure Results", "Home", "126/78", "71", "Systolic/Diastulic", "Elevated", "Pulse",
        "Based on your screening, your blood pressure is higher than the normal range (<120 / <80). Blood",
        "pressure between 130 - 139 (systolic) or 80 - 89 (diastolic) is considered Stage 1 Hypertension. We",
        "recommend seeing the pharmacist to confirm your reading.",
    ]
    func v(_ r: LabReading, _ id: String) -> String? { r.candidates.first { $0.marker.id == id }?.display }

    @Test func numbersAboveTheirLabelsAreOneReading() {
        let r = LabExtractor.extract(lines: Self.kiosk)
        #expect(v(r, "bpSystolic") == "126 mmHg")
        #expect(v(r, "bpDiastolic") == "78 mmHg")
        #expect(v(r, "pulse") == "71 bpm")
        #expect(r.candidates.count == 3)
        // The screen's own verdict is never copied.
        #expect(!r.candidates.contains { $0.sourceText.contains("Elevated") || $0.sourceText.contains("Hypertension") })
    }

    @Test func aNumberInAnExplanationIsNeverAResult() {
        // Without the reading above, "Pulse" must not take 130 from the sentence below it.
        let r = LabExtractor.extract(lines: ["Pulse", "Blood pressure between 130 - 139 (systolic) is considered stage one."])
        #expect(v(r, "pulse") == nil)
    }

    @Test func aPairWithoutASystolicLabelIsNotABloodPressure() {
        let r = LabExtractor.extract(lines: ["Dose 1/2", "120/80", "Notes"])
        #expect(v(r, "bpSystolic") == nil)
    }

    @Test func homeMonitorAbbreviations() {
        let r = LabExtractor.extract(lines: ["SYS 131 mmHg", "DIA 84 mmHg", "PUL 66 /min"])
        #expect(v(r, "bpSystolic") == "131 mmHg")
        #expect(v(r, "bpDiastolic") == "84 mmHg")
        #expect(v(r, "pulse") == "66 bpm")
    }
}

@Suite struct SpokenReadingTests {
    let z = TimeZone(identifier: "America/New_York")!
    var day: Date { LocalDay(2026, 10, 3).date(hour: 12, minute: 0, in: z)! }
    func r(_ id: String, _ key: String, _ name: String, _ v: Decimal, _ u: String) -> RecordItem {
        RecordItem(id: id, kind: .vital, date: day, title: name, detail: "\(v) \(u) · Pharmacy screen", keywords: [],
                   measure: RecordMeasure(key: key, name: name, value: v, unit: u))
    }

    @Test func aBloodPressureIsSpokenAsOneReadingWithItsPulse() {
        let items = [r("s", "bpSystolic", "Systolic blood pressure", 126, "mmHg"), r("d", "bpDiastolic", "Diastolic blood pressure", 78, "mmHg"),
                     r("p", "pulse", "Pulse", 71, "bpm")]
        #expect(SpokenAnswer.sentences(items, latest: true, zone: z) == [
            "Your most recent blood pressure is 126 over 78 millimeters of mercury, with a pulse of 71 beats per minute.",
            "Recorded on October 3, 2026, from Pharmacy screen.",
        ])
    }

    @Test func aFileIsNeverSpokenAsAValue() {
        let file = RecordItem(id: "f", kind: .document, date: day, title: "Blood pressure", detail: "JPEG image · 2.7 MB", keywords: [])
        let said = SpokenAnswer.sentences([file], latest: true, zone: z)
        #expect(said.first == "Nothing confirmed in your record answers that yet.")
        #expect(said.contains { $0.contains("“Blood pressure”, from October 3, 2026") })
        #expect(!said.joined().contains("JPEG"))
    }
}
