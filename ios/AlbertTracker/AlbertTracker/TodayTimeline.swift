import AlbertCore
import SwiftData
import SwiftUI

/// Where one entry stands today. Each state has its own word and its own
/// marker shape, so it reads without colour.
enum TodayState {
    case due
    /// Scheduled on a recent day and never logged or skipped.
    case notLogged(LocalDay)
    case logged(LogEvent)
    case skipped(LogEvent)
    case dayOff
}

struct TodayItem: Identifiable {
    let id: String
    let compound: Compound
    let plan: Plan
    let state: TodayState
    var occurrenceID: String? = nil

    var isActionable: Bool {
        switch state {
        case .due, .notLogged: return true
        default: return false
        }
    }
}

enum TodayBuilder {
    /// Today, in the order it should be read: what needs doing, then what is
    /// done, then planned days off. Built from the same engine as the Doses tab.
    static func items(compounds: [Compound], logs: [LogEvent], now: Date) -> [TodayItem] {
        let confirmed = Set(logs.compactMap(\.occurrenceID))
        var due: [TodayItem] = [], late: [TodayItem] = [], done: [TodayItem] = [], off: [TodayItem] = []

        for compound in compounds {
            guard let plan = compound.currentPlan else { continue }
            let today = LocalDay(now, in: plan.timeZone)
            let todayID = plan.occurrenceID(on: today)

            switch plan.status(on: today) {
            case .scheduled where !confirmed.contains(todayID):
                due.append(TodayItem(id: todayID, compound: compound, plan: plan, state: .due, occurrenceID: todayID))
            case .plannedOff:
                if case .onOff = plan.cadence {
                    off.append(TodayItem(id: "off|\(compound.id)", compound: compound, plan: plan, state: .dayOff))
                }
            default:
                break
            }

            for occurrence in Upcoming.unanswered(histories: compound.history.map { [$0] } ?? [], confirmed: confirmed, now: now,
                                                         trackedFrom: compound.trackedFrom.map { [plan.id: $0] } ?? [:]) {
                late.append(TodayItem(id: occurrence.id, compound: compound, plan: plan,
                                      state: .notLogged(occurrence.day), occurrenceID: occurrence.id))
            }

            // Everything recorded for today, by the time it actually happened.
            for log in logs where log.compound?.id == compound.id {
                let isToday = LocalDay(log.eventTime, in: plan.timeZone) == today
                if log.isSkip, log.occurrenceID == todayID {
                    done.append(TodayItem(id: log.id.uuidString, compound: compound, plan: plan, state: .skipped(log)))
                } else if !log.isSkip, isToday {
                    done.append(TodayItem(id: log.id.uuidString, compound: compound, plan: plan, state: .logged(log)))
                }
            }
        }
        return due + late + done + off
    }
}

/// The marker on the rail. Shape carries the state.
struct TodayMarker: View {
    let state: TodayState?
    var focal = false

    var body: some View {
        Group {
            switch state {
            case .due:
                // Outlined, like the week grid's "Due": the focal card is the
                // only filled thing on Home.
                Image(systemName: "syringe")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28, height: 28)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 1.5))
            case .notLogged:
                // The week grid's "No record" mark: a fact, not a question.
                Circle()
                    .strokeBorder(Theme.due, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                    .frame(width: 28, height: 28)
            case .logged:
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 28, height: 28)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.accent, lineWidth: 2))
            case .skipped:
                Image(systemName: "forward.end")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Theme.well, in: Circle())
            case .dayOff:
                Image(systemName: "moon")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(Theme.card, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.secondaryText.opacity(0.5),
                                                   style: StrokeStyle(lineWidth: 1.5, dash: [2, 3])))
            case nil:
                Circle().strokeBorder(Theme.secondaryText.opacity(0.6), lineWidth: 2)
                    .frame(width: 12, height: 12)
                    .frame(width: 28, height: 28)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One row on the rail: marker on the left, a line running down to the next.
struct RailRow<Content: View>: View {
    let state: TodayState?
    var isLast = false
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.leading, 42)
            .padding(.bottom, isLast ? 0 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                VStack(spacing: 4) {
                    TodayMarker(state: state)
                    if !isLast {
                        Capsule().fill(Theme.hairline).frame(width: 2)
                    }
                }
                .frame(width: 28)
            }
    }
}

/// The small word above each row.
struct StateWord: View {
    let text: String
    var strong = false

    var body: some View {
        Text(text)
            .font(.caption.weight(.bold))
            .tracking(0.9)
            .textCase(.uppercase)
            .foregroundStyle(strong ? Theme.due : Theme.secondaryText)
    }
}

/// An amount, set so digits line up and the unit reads as its partner.
struct AmountText: View {
    let amount: Decimal
    let unit: String
    var font: Font = .body

    var body: some View {
        (Text(amount.plain).font(font.weight(.semibold).monospacedDigit())
         + Text(" \(UnitText.display(unit))").font(font))
            .accessibilityLabel("\(amount.plain) \(UnitText.display(unit))")
    }
}
