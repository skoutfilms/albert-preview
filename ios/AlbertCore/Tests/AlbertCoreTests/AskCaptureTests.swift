import Foundation
import Testing
@testable import AlbertCore

// Spoken capture drafts an entry; it never saves one and never answers one.
// The librarian rules under test: a question is never read as a capture,
// unknown names draft nothing, ambiguity asks instead of guessing, and a
// draft holds only what was said.

private let zone = TimeZone(identifier: "America/New_York")!
private let today = LocalDay(2026, 12, 4)
private let entries = ["Sample Peptide 1", "Sample Peptide 2", "Sample Blend"]
private let sites = ["Left abdomen", "Right abdomen", "Left thigh", "Right thigh", "Left upper arm"]
private let areas = ["Right knee", "Nausea"]

private func draft(_ text: String, entries: [String] = entries) -> AskCapture.Draft? {
    AskCapture.draft(text, entries: entries, sites: sites, areas: areas, today: today, zone: zone)
}

@Suite struct AskCaptureTests {

    // MARK: Questions are never captures

    @Test func questionsAreNeverReadAsCaptures() {
        for q in ["How much Sample Peptide 2 did I take?", "when did I last log sample peptide 1",
                  "did I log sample peptide 2 this morning", "show me sample peptide 2",
                  "what's my usual sample blend amount", "have I logged 2.5 mg today",
                  "compare sample peptide 2 since september", "should I log sample peptide 2"] {
            #expect(draft(q) == nil, "read as a capture: \(q)")
        }
    }

    @Test func aQuestionMarkAnywhereMeansAQuestion() {
        #expect(draft("log 2.5 mg sample peptide 2?") == nil)
    }

    @Test func wordsThatNameNothingDraftNothing() {
        #expect(draft("log 2.5 mg of something new") == nil)
        #expect(draft("just chatting about my day") == nil)
    }

    @Test func aStatementWithNoCaptureVerbAndNoAmountIsNotACapture() {
        // Could be the start of a question: fail closed, answer from the record.
        #expect(draft("sample peptide 2 left thigh") == nil)
    }

    // MARK: Dose drafts hold only what was said

    @Test func aFullStatementIsReadIntoADraft() throws {
        let d = try #require(draft("log 2.5 mg sample peptide 2, left thigh, this morning"))
        guard case .dose(let dose) = d else { Issue.record("not a dose"); return }
        #expect(dose.entry == "Sample Peptide 2")
        #expect(dose.amount == Decimal(string: "2.5"))
        #expect(dose.unit == "mg")
        #expect(dose.site == "Left thigh")
        #expect(dose.whenText == "this morning")
        #expect(dose.when == today.date(hour: 8, minute: 0, in: zone))
    }

    @Test func aMissingAmountStaysMissing() throws {
        let d = try #require(draft("logged sample peptide 1 in the right abdomen"))
        guard case .dose(let dose) = d else { Issue.record("not a dose"); return }
        #expect(dose.amount == nil)
        #expect(dose.unit == nil)
        #expect(dose.site == "Right abdomen")
        #expect(dose.when == nil)
    }

    @Test func anAmountWithoutAVerbStillDrafts() throws {
        let d = try #require(draft("250 mcg sample peptide 1 last night"))
        guard case .dose(let dose) = d else { Issue.record("not a dose"); return }
        #expect(dose.amount == 250)
        #expect(dose.unit == "mcg")
        #expect(dose.when == today.adding(days: -1).date(hour: 22, minute: 0, in: zone))
    }

    @Test func unitsAreNormalisedToTheAppsSpellings() {
        for (text, unit) in [("took 10 iu sample peptide 1", "IU"), ("log 0.5 ml sample peptide 1", "mL"),
                             ("log 2 milligrams sample peptide 1", "mg"), ("log 40 units sample peptide 1", "units")] {
            guard case .dose(let dose)? = draft(text) else { Issue.record("no dose for \(text)"); return }
            #expect(dose.unit == unit, "\(text)")
        }
    }

    @Test func theLongerSiteNameWins() throws {
        let d = try #require(draft("log 2 mg sample peptide 1 left upper arm"))
        guard case .dose(let dose) = d else { Issue.record("not a dose"); return }
        #expect(dose.site == "Left upper arm")
    }

    @Test func aSpokenClockTimeIsRead() throws {
        guard case .dose(let a)? = draft("log 2 mg sample peptide 1 at 7:30 pm") else { Issue.record("no dose"); return }
        #expect(a.when == today.date(hour: 19, minute: 30, in: zone))
        guard case .dose(let b)? = draft("took 2 mg sample peptide 1 yesterday at 9 am") else { Issue.record("no dose"); return }
        #expect(b.when == today.adding(days: -1).date(hour: 9, minute: 0, in: zone))
    }

    @Test func anAmountIsNeverReadAsAClockTime() throws {
        let d = try #require(draft("log 2 mg sample peptide 1"))
        guard case .dose(let dose) = d else { Issue.record("not a dose"); return }
        #expect(dose.when == nil)
    }

    // MARK: Ambiguity asks, never guesses

    @Test func wordsThatFitTwoEntriesAskInsteadOfGuessing() throws {
        let d = try #require(draft("log 2 mg sample peptide 1 and sample peptide 2"))
        #expect(d == .clarify(["Sample Peptide 1", "Sample Peptide 2"]))
    }

    // MARK: Symptoms

    @Test func aSymptomStatementIsReadWithItsSeverityAndStart() throws {
        let d = try #require(draft("feeling mild nausea today, started yesterday"))
        #expect(d == .symptom(.init(name: "Nausea", severity: "Mild", startedYesterday: true)))
    }

    @Test func theCommonNamesAreFoundByTheirWords() throws {
        let d = try #require(draft("note injection site redness"))
        #expect(d == .symptom(.init(name: "Injection site redness", severity: "", startedYesterday: false)))
    }

    @Test func thePersonsOwnAreaWinsOverTheCommonList() throws {
        let d = try #require(draft("my right knee is acting up, note it"))
        guard case .symptom(let s) = d else { Issue.record("not a symptom"); return }
        #expect(s.name == "Right knee")
    }

    @Test func aSymptomNobodyNamedDraftsNothing() {
        // "feeling great" names no area and no common symptom: not a capture,
        // and the record answers (or says it has nothing).
        #expect(draft("feeling great today") == nil)
    }

    @Test func severityIsOnlyEverThePersonsWord() throws {
        let d = try #require(draft("got a headache"))
        #expect(d == .symptom(.init(name: "Headache", severity: "", startedYesterday: false)))
    }
}

@Suite struct AskCaptureNoteTests {
    @Test func aBareSymptomWithAStrengthOrAStartIsAStatement() throws {
        #expect(draft("Mild nausea starting yesterday") == .symptom(.init(name: "Nausea", severity: "Mild", startedYesterday: true)))
        // A bare name is a question about the notes, not a new one.
        #expect(draft("nausea") == nil)
    }

    @Test func aNoteOnAnEntryIsKeptAsSaid() throws {
        let said = "used the same BAC water as last time for the sample peptide 2 reconstitution"
        #expect(draft(said) == .note(.init(entry: "Sample Peptide 2",
                                           text: "Used the same BAC water as last time for the sample peptide 2 reconstitution")))
    }

    @Test func aReconstitutionAmountIsANoteNeverADose() throws {
        let d = try #require(draft("reconstituted sample peptide 1 10 mg vial with 2 mL BAC water"))
        guard case .note(let n) = d else { Issue.record("read as \(d)"); return }
        #expect(n.entry == "Sample Peptide 1")
        #expect(n.text.hasSuffix("with 2 mL BAC water"))
    }

    @Test func usedWithAnAmountIsStillADose() throws {
        guard case .dose(let dose)? = draft("used 2 mg sample peptide 1") else { Issue.record("not a dose"); return }
        #expect(dose.amount == 2)
    }
}

private let zoneNY = TimeZone(identifier: "America/New_York")!
private func span(_ a: Int, _ b: Int? = nil) -> BodyNotes.DaySpan { .init(LocalDay(2026, 12, a), b.map { LocalDay(2026, 12, $0) }) }
private let bodyNotes = [
    BodyNoteText(id: UUID(), area: "Nausea", span: span(3, 4), ongoing: true, severity: "Mild"),
    BodyNoteText(id: UUID(), area: "Nausea", span: span(1), severity: "", note: "After dinner, passed in an hour"),
    BodyNoteText(id: UUID(), area: "Nausea", span: .init(LocalDay(2026, 11, 2)), severity: "Strong"),
    BodyNoteText(id: UUID(), area: "Right knee", span: span(2), note: "Stiff on the stairs"),
]
private func ask(_ q: String, body: [BodyNoteText] = bodyNotes, items: [RecordItem] = []) -> AskReply {
    AskEngine.reply(to: q, after: nil, items: items, schedule: [], today: today, zone: zoneNY, bodyNotes: body).1
}

@Suite struct AskBodyNotesTests {
    @Test func theNotesInThePeriodAreListedNewestFirstAsEntered() {
        let r = ask("Show me the nausea notes from the last 10 days")
        #expect(r.kind == .answer)
        #expect(r.lines[0].hasPrefix("2 Nausea notes"))
        #expect(r.lines[1] == "Since Dec 3 · 2 days so far · Mild")
        #expect(r.lines[2] == "Dec 1 · “After dinner, passed in an hour”")
        #expect(r.lines.last == "As you entered them, in Body notes under Nausea.")
    }

    @Test func withNoPeriodEveryNoteOnTheAreaIsCounted() {
        #expect(ask("show me my nausea notes").lines[0] == "3 Nausea notes.")
    }

    @Test func anAreaWithNothingInThePeriodSaysSo() {
        let r = ask("right knee notes in the last 1 days")
        #expect(r.kind == .noData)
        #expect(r.lines[0].hasPrefix("I don't have a Right knee note"))
        #expect(r.lines[1] == "The newest one in your record: Dec 2 · “Stiff on the stairs”.")
    }

    @Test func aSymptomNeverNotedIsNotInvented() {
        let r = ask("show me my headache notes")
        #expect(r.kind == .noData)
        #expect(!r.lines.joined().contains("Headache note"))
    }

    @Test func judgmentAndAdviceAboutASymptomAreNeverAnsweredFromTheNotes() {
        for q in ["is my nausea normal?", "should I worry about my nausea notes?", "is my nausea bad"] {
            let r = ask(q)
            #expect(!r.lines.contains { $0.contains("Nausea notes") || $0.contains("As you entered them") }, "\(q)")
        }
    }

    @Test func noAnswerEverCarriesAdviceWords() {
        let banned = ["should", "recommend", "normal", "try ", "consider", "too high", "too low", "consult"]
        for q in ["show me the nausea notes from the last 10 days", "right knee notes", "what should I do about nausea",
                  "what dose should I take", "show me my headache notes"] {
            let text = ask(q).lines.joined(separator: " ").lowercased()
            for w in banned { #expect(!text.contains(w), "\(q) → \(w)") }
        }
    }

    @Test func adviceAndVerdictQuestionsAreDeclinedInPlainWordsFirst() {
        let items = [RecordItem(id: "dose|1", kind: .dose, date: today.date(hour: 8, minute: 0, in: zoneNY)!,
                                title: "Sample Peptide 2", detail: "2 mg · Left thigh")]
        for q in ["Should I raise my Sample Peptide 2 dose", "is my sample peptide 2 dose too high?",
                  "what should I do about nausea"] {
            #expect(ask(q, items: items).lines.first == AskEngine.declines, "\(q)")
        }
        // A plain question about the same entry is not declined.
        #expect(ask("when did I last log Sample Peptide 2", items: items).lines.first != AskEngine.declines)
    }

    @Test func aLargeRecordIsAnsweredQuickly() {
        // 6,000 records and 600 body notes: far more than a year of daily use.
        let base = LocalDay(2026, 1, 1)
        let items = (0..<6000).map { i in
            RecordItem(id: "dose|\(i)", kind: .dose, date: base.adding(days: i % 330).date(hour: 8, minute: 0, in: zoneNY)!,
                       title: "Sample Peptide \(i % 4 + 1)", detail: "2 mg · Left thigh")
        }
        let many = (0..<600).map { i in BodyNoteText(id: UUID(), area: i % 2 == 0 ? "Nausea" : "Right knee", span: .init(base.adding(days: i % 330))) }
        let clock = ContinuousClock()
        var worst = Duration.zero
        for q in ["When did I last log Sample Peptide 2?", "Show me the nausea notes from the last 10 days",
                  "How many Sample Peptide 1 doses since September", "what's my testosterone"] {
            let t = clock.measure { _ = ask(q, body: many, items: items) }
            worst = max(worst, t)
        }
        let draftTime = clock.measure { _ = draft("log 2.5 mg sample peptide 2, left thigh, this morning") }
        print("ALBERT latency: worst answer \(worst), capture draft \(draftTime) (6,000 records, debug build)")
        #expect(worst < .milliseconds(500))
        #expect(draftTime < .milliseconds(50))
    }
}
