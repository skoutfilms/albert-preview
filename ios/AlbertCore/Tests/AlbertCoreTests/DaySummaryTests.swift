import Foundation
import Testing
@testable import AlbertCore

// Home's whole-day line, across protocols and the routine. Fictional only.
@Suite struct DaySummaryTests {
    let p = DayEntry.Kind.protocolEntry, r = DayEntry.Kind.routineItem

    @Test func oneProtocolLoggedAndSixRoutineItemsPendingIsNotDone() {
        let line = DaySummary.line([DayEntry(p, .logged)] + Array(repeating: DayEntry(r, .pending), count: 6))
        #expect(line.headline == "Six left today.")
        #expect(line.detail == "1 protocol logged")
        #expect(line.remaining == 6 && !line.complete)
    }

    @Test func fiveOfSixRoutineItemsLoggedLeavesOne() {
        let line = DaySummary.line([DayEntry(p, .logged)] + Array(repeating: DayEntry(r, .logged), count: 5) + [DayEntry(r, .pending)],
                                   nextDue: "Sun, Nov 29")
        #expect(line.headline == "One left today.")
        // No protocol is waiting today, so the next one is named.
        #expect(line.detail == "6 logged · next due Sun, Nov 29")
        let waiting = DaySummary.line([DayEntry(p, .pending), DayEntry(r, .logged)], nextDue: "Sun, Nov 29")
        #expect(!waiting.detail.contains("next due"))
    }

    @Test func morningRecordedWithAnEveningEntryStillToCome() {
        let line = DaySummary.line([DayEntry(r, .logged), DayEntry(r, .logged), DayEntry(r, .later(part: "Evening"))])
        #expect(line.headline == "Nothing due right now.")
        #expect(line.detail == "2 logged · 1 scheduled this evening")
        #expect(line.remaining == 1 && !line.complete)
    }

    @Test func laterAcrossPartsOfTheDayIsCountedTogether() {
        #expect(DaySummary.laterText(["Evening", "Bedtime"]) == "2 later today")
        #expect(DaySummary.laterText(["Evening", "evening"]) == "2 scheduled this evening")
        #expect(DaySummary.laterText(["With dinner"]) == "1 later today")
    }

    @Test func aPlannedDayOffBesidePendingItemsIsNeitherDoneNorAGap() {
        let line = DaySummary.line([DayEntry(p, .dayOff), DayEntry(r, .pending), DayEntry(r, .pending)])
        #expect(line.headline == "Two due today.")
        #expect(line.detail == "1 on a day off")
    }

    @Test func skippedIsSaidAndTwoOccurrencesOfOneItemCountTwice() {
        // Morning and evening of one item are two occurrences; as-needed items never become entries.
        let item = UUID()
        let occ = SupplementPlanner.occurrences(items: [(item, .daily([SupplementSlot(id: "am", label: "Morning"),
                                                                       SupplementSlot(id: "pm", label: "Evening")])),
                                                        (UUID(), .asNeeded)], on: LocalDay(2026, 11, 28))
        #expect(occ.count == 2 && Set(occ.map(\.id)).count == 2)
        let line = DaySummary.line([DayEntry(p, .skipped), DayEntry(r, .logged), DayEntry(r, .later(part: "Evening"))])
        #expect(line.headline == "Nothing due right now.")
        #expect(line.detail == "1 logged · 1 skipped · 1 scheduled this evening")
    }

    @Test func onlyAFullyRecordedDayIsComplete() {
        let done = DaySummary.line([DayEntry(p, .logged), DayEntry(r, .logged), DayEntry(p, .skipped)], nextDue: "Sun, Nov 29")
        #expect(done.headline == "Today's schedule recorded.")
        #expect(done.detail == "2 logged · 1 skipped · next due Sun, Nov 29")
        #expect(done.complete)
        let empty = DaySummary.line([DayEntry(p, .dayOff)])
        #expect(empty.headline == "Nothing due today." && !empty.complete)
        #expect(DaySummary.line([]).headline == "Nothing due today.")
    }

    @Test func undoingTheLastRecordReopensTheDay() {
        let before = DaySummary.line([DayEntry(p, .logged), DayEntry(r, .logged)])
        #expect(before.complete)
        let after = DaySummary.line([DayEntry(p, .logged), DayEntry(r, .pending)])
        #expect(after.headline == "One left today." && !after.complete)
    }

    @Test func anEarlierUnloggedDayNeverSetsTodaysHeadline() {
        let line = DaySummary.line([DayEntry(p, .logged)], earlierNotLogged: 1)
        #expect(line.headline == "Today's schedule recorded.")
        #expect(line.detail == "1 logged · 1 earlier day not logged")
    }

    @Test func aTimedOccurrenceTurnsPendingWhenItsTimeComes() {
        #expect(DaySummary.timed(minuteOfDay: 18 * 60, label: "Evening", nowMinute: 9 * 60) == .later(part: "Evening"))
        #expect(DaySummary.timed(minuteOfDay: 18 * 60, label: "Evening", nowMinute: 18 * 60) == .pending)
        #expect(DaySummary.partOfDay(hour: 8) == "Morning" && DaySummary.partOfDay(hour: 19) == "Evening")
    }

    @Test func theLineNeverScoresTheDay() {
        let lines = [DaySummary.line([DayEntry(p, .logged)]), DaySummary.line([DayEntry(r, .pending)]),
                     DaySummary.line([DayEntry(r, .later(part: "Evening"))])]
        let words = lines.map { "\($0.headline) \($0.detail)" }.joined(separator: " ").lowercased()
        for banned in ["great", "good", "well done", "nice", "streak", "missed", "behind", "%"] {
            #expect(!words.contains(banned), "\(banned)")
        }
    }

    // MARK: Units

    @Test func recognisedUnitsShowInOneSpellingAndOthersAsTyped() {
        #expect(UnitText.display("Mg") == "mg")
        #expect(UnitText.display("Units") == "units")
        #expect(UnitText.display("Pill") == "pill")
        #expect(UnitText.display("iu") == "IU")
        #expect(UnitText.display("ML") == "mL")
        #expect(UnitText.display("µg") == "mcg")
        #expect(UnitText.display("Scoop of powder") == "Scoop of powder")
        #expect(UnitText.display("") == "")
    }

    @Test func syringeUnitsAreNeverAMassUnit() {
        #expect(UnitText.isSyringeUnit("Units") && UnitText.isSyringeUnit("u"))
        #expect(!UnitText.isSyringeUnit("mg") && !UnitText.isSyringeUnit("IU"))
        #expect(UnitText.display("units") != UnitText.display("mg"))
    }
}
