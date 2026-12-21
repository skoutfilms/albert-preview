import Foundation
import Testing
@testable import AlbertCore

// The Personal Intelligence Layer guardrails (docs/pil-guardrails.md), as
// tests that fail if ALBERT starts to judge, advise or guess.

@Suite struct GuardrailTests {
    let today = LocalDay(2026, 11, 22)

    @Test func judgmentAndAdviceAreNotedAndRemovedNeverAnswered() {
        let cases: [(String, [String])] = [
            ("Is my testosterone normal?", ["testosterone"]),
            ("is my free testosterone too low", ["free testosterone"]),
            ("Should I raise my retatrutide dose?", []),
            ("what does my estradiol mean", []),
            ("what's the normal range for PSA", ["psa"]),
            ("has my body fat improved since march", ["body fat"]),
            ("how can I lower my glucose", []),
            ("do you recommend more BPC", []),
        ]
        for (question, _) in cases {
            let q = RecordQuery.parse(question, today: today)
            #expect(q.asksForJudgment, "\(question)")
            // Nothing in the query can carry a judgment word into the answer.
            let words = Set((q.terms + q.alternatives.flatMap(\.terms)).flatMap { $0.split(separator: " ").map(String.init) })
            #expect(words.isDisjoint(with: ["normal", "good", "bad", "should", "recommend", "mean", "improved", "range", "too", "raise", "lower"]),
                    "\(question) → \(words)")
        }
        // The subject stays, so ALBERT can show what the record holds instead.
        #expect(RecordQuery.parse("Is my testosterone normal?", today: today).terms == ["testosterone"])
        #expect(RecordQuery.parse("what's the normal range for PSA", today: today).terms == ["psa"])
        #expect(RecordQuery.parse("what does my estradiol mean", today: today).terms == ["estradiol"])
        let raise = RecordQuery.parse("Should I raise my retatrutide dose?", today: today)
        #expect(raise.kinds == [.dose] && raise.terms == ["retatrutide"])
        #expect(RecordQuery.parse("how can I lower my glucose", today: today).terms == ["glucose"])
        #expect(RecordQuery.parse("has my body fat improved since march", today: today).terms == ["body fat"])
    }

    @Test func plainQuestionsAreNotFlagged() {
        for q in ["testosterone in july", "appetite low", "energy high", "when did I last use my left thigh",
                  "difference in weight between july and october", "blood pressure since march"] {
            #expect(!RecordQuery.parse(q, today: today).asksForJudgment, "\(q)")
        }
        // A check-in's own words stay searchable.
        #expect(RecordQuery.parse("appetite low", today: today).terms == ["appetite", "low"])
    }

    @Test func comparisonsSpeakInArithmeticOnly() {
        let at = Date(timeIntervalSince1970: 1_790_000_000)
        func item(_ id: String, _ v: Decimal, _ unit: String, _ dt: Double, comparator: String = "") -> RecordItem {
            RecordItem(id: id, kind: .lab, date: at.addingTimeInterval(dt), title: "T", detail: "",
                       measure: RecordMeasure(key: "k", name: "T", value: v, unit: unit, comparator: comparator))
        }
        let texts = [
            RecordComparison(name: "T", first: item("a", 500, "ng/dL", 0), last: item("b", 640, "ng/dL", 1), count: 2),
            RecordComparison(name: "T", first: item("a", 640, "ng/dL", 0), last: item("b", 500, "ng/dL", 1), count: 2),
            RecordComparison(name: "T", first: item("a", 5, "nmol/L", 0), last: item("b", 500, "ng/dL", 1), count: 2),
            RecordComparison(name: "T", first: item("a", 0.1, "ng/mL", 0, comparator: "<"), last: item("b", 0.2, "ng/mL", 1), count: 2),
            RecordComparison(name: "T", first: item("a", 1, "%", 0), last: item("a", 1, "%", 0), count: 1),
        ].flatMap { [$0.differenceText, $0.noDifferenceReason].compactMap { $0 } }
        #expect(!texts.isEmpty)
        for t in texts {
            for banned in ["better", "worse", "improv", "normal", "high", "low", "good", "bad", "great", "concern"] {
                #expect(!t.lowercased().contains(banned), "\(t)")
            }
        }
    }

    @Test func noReadingIsEverWrittenWithoutAPerson() {
        // The reader only proposes: its output type has no way to save, and
        // every proposal names the line it came from.
        let r = LabExtractor.extract(lines: ["TSH 1.85 0.40-4.50 mIU/L", "GLUCOSE 101 H 65-99 mg/dL"])
        #expect(r.candidates.allSatisfy { !$0.sourceText.isEmpty })
        #expect(r.candidates.allSatisfy { !$0.value.contains("-") && !$0.display.contains("H") })
    }

    /// The app's own words, scanned for verdicts, advice and cheerleading.
    /// Negations ("doesn't say whether a value is high or low") are allowed;
    /// the Home greeting library is reviewed separately (see decisions.md).
    @Test func appTextNeverJudgesOrAdvises() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../AlbertTracker/AlbertTracker").standardized
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(files.count > 10)
        let banned = ["is normal", "abnormal", "in range", "out of range", "optimal", "improved", "improvement",
                      "you should", "we recommend", "recommended dose", "too high", "too low", "healthy",
                      "great job", "well done", "keep it up", "on track", "doing great", "nice work", "congrat",
                      "crushing it", "streak"]
        let negations = ["n't", " never ", " not ", " no ", "without"]
        var found: [String] = []
        for f in files {
            let text = try String(contentsOf: f, encoding: .utf8)
            let re = try NSRegularExpression(pattern: #""((?:[^"\\]|\\.){4,})""#)
            for m in re.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                guard let r = Range(m.range(at: 1), in: text) else { continue }
                let s = " " + text[r].lowercased() + " "
                if negations.contains(where: { s.contains($0) }) { continue }
                for b in banned where s.contains(b) { found.append("\(f.lastPathComponent): \(s.trimmingCharacters(in: .whitespaces))") }
            }
        }
        #expect(found.isEmpty, "\(found)")
    }
}
