import Foundation
import Testing
@testable import AlbertCore

// Body composition from documents, hand entries and Apple Health, with
// fictional readings only.
@Suite struct BodyCompositionTests {
    let z = TimeZone(identifier: "America/New_York")!
    func at(_ m: Int, _ d: Int, _ h: Int = 7) -> Date { LocalDay(2026, m, d).date(hour: h, minute: 0, in: z)! }
    func r(_ id: String, _ k: BodyKind, _ v: Double, _ u: String, _ m: Int, _ d: Int, _ s: BodySource, h: Int = 7) -> BodyReading {
        BodyReading(id: id, kind: k, value: v, unit: u, date: at(m, d, h), source: s)
    }
    let pod = BodySource.hand(device: "Hume Body Pod")
    let doc = BodySource.document(title: "Sample InBody")
    let health = BodySource.appleHealth(name: "Hume Health")

    @Test func onlyWeightIsDirect() {
        #expect(!BodyKind.weight.isEstimate)
        for k in [BodyKind.bodyFat, .leanMass, .muscle, .visceralFat] { #expect(k.isEstimate) }
        #expect(BodyKind(markerID: "leanBodyMass") == .leanMass)
        #expect(BodyKind(extracted: .skeletalMuscleMass) == .muscle)
        #expect(BodyKind.estimateKeys.contains("visceralFatLevel") && !BodyKind.estimateKeys.contains("bmiPrinted"))
    }

    @Test func everyReadingCarriesMethodThenStatus() {
        #expect(r("a", .weight, 180, "lb", 11, 1, doc).tags == [.measured, .confirmed])
        #expect(r("b", .weight, 180, "lb", 11, 1, health).tags == [.measured, .imported])
        #expect(r("c", .bodyFat, 20, "%", 11, 1, pod).tags == [.estimate, .confirmed])
        #expect(r("d", .leanMass, 140, "lb", 11, 1, health).tags == [.estimate, .imported])
        // Labels describe how a number was obtained, never whether it is good.
        let words = BodyTag.allCases.map { "\($0.title) \($0.meaning)".lowercased() }.joined(separator: " ")
        for judgment in ["good", "bad", "optimal", "healthy", "normal", "high", "low", "risk"] {
            #expect(!words.split(separator: " ").contains(Substring(judgment)))
        }
    }

    @Test func provenanceIsKept() {
        #expect(pod.detail == "Entered by hand · Hume Body Pod")
        #expect(BodySource.handDevice(from: "Entered by hand · Hume Body Pod") == "Hume Body Pod")
        #expect(BodySource.handDevice(from: "Entered by hand") == "")
        #expect(doc.detail == "From “Sample InBody”")
        #expect(health.detail == "Apple Health · Hume Health")
        #expect(!health.isConfirmed && pod.isConfirmed && doc.isConfirmed)
    }

    @Test func sameSourceSameDayKeepsTheLatestOnly() {
        let all = [r("a", .bodyFat, 19.0, "%", 11, 20, health, h: 7),
                   r("b", .bodyFat, 18.8, "%", 11, 20, health, h: 8),
                   // Another source the same day is a separate reading, never merged.
                   r("c", .bodyFat, 21.0, "%", 11, 20, doc)]
        let kept = BodyComposition.deduplicated(all, zone: z)
        #expect(Set(kept.map(\.id)) == ["b", "c"])
    }

    @Test func latestAndFilter() {
        let all = [r("w1", .weight, 200, "lb", 11, 1, pod), r("w2", .weight, 91, "kg", 11, 20, health),
                   r("f1", .bodyFat, 20, "%", 11, 1, doc), r("v1", .visceralFat, 9, "level", 11, 1, doc)]
        let latest = BodyComposition.latest(all)
        #expect(latest[.weight]?.id == "w2")
        #expect(latest[.visceralFat]?.valueText == "Level 9")
        #expect(BodyComposition.sourceLabels(all) == ["Documents", "Hume Body Pod", "Hume Health"])
        #expect(BodyComposition.filter(all, source: "Documents").map(\.id) == ["f1", "v1"])
        #expect(BodyComposition.mixesSources(all.filter { $0.kind == .weight }))
    }

    @Test func seriesConvertsMassButNeverPercent() {
        let all = [r("w1", .weight, 100, "kg", 11, 1, pod), r("w2", .weight, 210, "lb", 11, 10, pod),
                   r("w0", .weight, 205, "lb", 6, 1, pod)]
        let s = BodyComposition.series(all, kind: .weight, since: at(9, 1), unit: "lb")
        #expect(s.map(\.id) == ["w1", "w2"])
        #expect(abs(s[0].value - 220.46) < 0.1)
    }

    @Test func comparingEstimatesFromDifferentSourcesSaysSo() {
        func item(_ id: String, _ m: Int, _ v: Decimal, _ source: String) -> RecordItem {
            RecordItem(id: id, kind: .measurement, date: at(m, 5), title: "Body fat", detail: "\(v) % · \(source)",
                       keywords: ["body composition"],
                       measure: RecordMeasure(key: "bodyFatPercent", name: "Body fat", value: v, unit: "%"))
        }
        let mixed = [item("a", 9, 24, "Sample InBody"), item("b", 11, 22, "entered by hand · Hume Body Pod")]
        let r = AskEngine.reply(to: "compare my body fat since September", after: nil, items: mixed, schedule: [],
                                today: LocalDay(2026, 11, 25), zone: z).1
        #expect(r.kind == .answer)
        #expect(r.lines.contains { $0.contains("device estimates from different sources") })
        let same = [item("a", 9, 24, "Sample InBody"), item("b", 11, 22, "Sample InBody")]
        let r2 = AskEngine.reply(to: "compare my body fat since September", after: nil, items: same, schedule: [],
                                 today: LocalDay(2026, 11, 25), zone: z).1
        #expect(!r2.lines.contains { $0.contains("device estimates") })
        for line in r.lines + r2.lines {
            for word in ["good", "bad", "healthy", "improved", "better", "worse"] { #expect(!line.lowercased().contains(word)) }
        }
    }
}
