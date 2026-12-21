import Foundation
import Testing
@testable import AlbertCore

// Fictional plans only. A weekly entry stepping up 2.5 → 5 mg on Nov 15.

@Suite struct StepUpTests {
    let zone = TimeZone(identifier: "America/New_York")!
    func at(_ d: LocalDay, _ h: Int = 9) -> Date { d.date(hour: h, minute: 0, in: zone)! }

    func history() -> (PlanHistory, Plan, Plan) {
        let id = UUID()
        let before = Plan(id: id, name: "Fictional", start: LocalDay(2026, 10, 18), cadence: .everyNDays(7),
                          timeZoneID: zone.identifier, reminder: ReminderTime(hour: 9, minute: 0),
                          usualAmount: Decimal(string: "2.5"), unit: "mg")
        var after = before
        after.usualAmount = 5
        let h = PlanHistory(current: after, revisions: [.init(effectiveFrom: at(LocalDay(2026, 10, 18), 8), plan: before),
                                                        .init(effectiveFrom: at(LocalDay(2026, 11, 15), 8), plan: after)])
        return (h, before, after)
    }

    @Test func pastDaysKeepThePlannedAmountAndLaterDaysUseTheNewOne() {
        let (h, _, _) = history()
        #expect(h.plan(on: LocalDay(2026, 11, 8)).usualAmount == Decimal(string: "2.5"))
        #expect(h.plan(on: LocalDay(2026, 11, 15)).usualAmount == 5)
        #expect(h.plan(on: LocalDay(2026, 11, 29)).usualAmount == 5)
    }

    @Test func changingOnlyTheAmountLeavesTheScheduleAndRemindersAlone() {
        let (h, before, after) = history()
        #expect(h.scheduledDays(from: LocalDay(2026, 10, 18), through: LocalDay(2026, 11, 29)).count == 7)
        let now = at(LocalDay(2026, 11, 15), 10)
        #expect(ReminderQueue.desired(plans: [before], after: now).map(\.fireDate)
                == ReminderQueue.desired(plans: [after], after: now).map(\.fireDate))
    }

    @Test func plansSavedBeforeAmountsWereVersionedStillOpen() throws {
        var legacy = Plan(name: "Fictional", start: LocalDay(2026, 10, 18), cadence: .everyNDays(7), timeZoneID: zone.identifier)
        legacy.usualAmount = nil
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(legacy)) as! [String: Any]
        json.removeValue(forKey: "usualAmount"); json.removeValue(forKey: "unit")
        let decoded = try JSONDecoder().decode(Plan.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(decoded.usualAmount == nil && decoded.unit == nil && decoded.cadence == .everyNDays(7))
    }

    @Test func aVersionedAmountSurvivesEncoding() throws {
        let (_, before, _) = history()
        let back = try JSONDecoder().decode(Plan.self, from: JSONEncoder().encode(before))
        #expect(back.usualAmount == Decimal(string: "2.5") && back.unit == "mg")
    }
}
