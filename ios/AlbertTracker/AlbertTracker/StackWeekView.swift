import AlbertCore
import SwiftData
import SwiftUI

/// The whole stack across seven days, today in the middle: one row per
/// entry, one mark per day. Overlapping cadences become one picture instead
/// of arithmetic. Marks state what the record and the plan say, nothing more.
struct StackWeekStrip: View {
    var onOpen: (Compound) -> Void

    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]
    @Query private var logs: [LogEvent]

    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var days: [LocalDay] { StackWeek.days(around: today) }

    private var rows: [(compound: Compound, cells: [WeekCell])] {
        let byCompound = Dictionary(grouping: logs) { $0.compound?.id }
        return compounds.compactMap { c in
            guard let plan = c.currentPlan, !c.isArchived else { return nil }
            let mine = byCompound[c.id] ?? []
            var answered: [String: Bool] = [:]
            for log in mine { if let id = log.occurrenceID { answered[id] = log.isSkip } }
            let loggedDays = Set(mine.filter { !$0.isSkip }.map { LocalDay($0.eventTime, in: plan.timeZone) })
            let cells = StackWeek.cells(plan: plan, days: days, today: today, answered: answered, loggedDays: loggedDays,
                                            trackedFrom: c.trackedFrom, history: c.history)
            return cells.allSatisfy { $0 == .none } ? nil : (c, cells)
        }
    }

    private var cell: CGFloat { typeSize.isAccessibilitySize ? 36 : 27 }

    var body: some View {
        let list = rows
        if list.count > 0 {
            VStack(alignment: .leading, spacing: 10) {
                if typeSize.isAccessibilitySize {
                    // Stacked: the day labels sit over the marks, left-aligned like them.
                    Text("This week").eyebrow()
                    dayHeader
                } else {
                    HStack(alignment: .bottom, spacing: 0) {
                        Text("This week").eyebrow()
                        Spacer(minLength: 8)
                        dayHeader
                    }
                }
                ForEach(list, id: \.compound.id) { row in
                    Button { onOpen(row.compound) } label: { line(row.compound, row.cells) }
                        .buttonStyle(.plain)
                }
                legend
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var dayHeader: some View {
        HStack(spacing: 3) {
            ForEach(days, id: \.self) { day in
                let isToday = day == today
                VStack(spacing: 1) {
                    Text(date(day).formatted(.dateTime.weekday(.narrow)))
                        .font(.caption2.weight(.semibold))
                    Text("\(date(day).formatted(.dateTime.day()))")
                        .font(.caption2.weight(isToday ? .bold : .regular)).monospacedDigit()
                        .minimumScaleFactor(0.6)
                }
                // Today is marked by weight and a quiet well, so the one
                // filled colour on Home stays the Log action.
                .foregroundStyle(isToday ? Theme.primaryText : Theme.secondaryText)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .frame(width: cell, height: typeSize.isAccessibilitySize ? 44 : 32)
                .background(isToday ? Theme.well : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder private func line(_ compound: Compound, _ cells: [WeekCell]) -> some View {
        let name = HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.color(compound.colorIndex)).frame(width: 4, height: 18)
            // One line per protocol, so rows line up and the grid reads at a glance.
            // A long name shrinks a little, then truncates; the full name is one tap away.
            Text(compound.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).minimumScaleFactor(0.75).truncationMode(.tail)
                .layoutPriority(1)
        }
        let marks = HStack(spacing: 3) {
            ForEach(Array(cells.enumerated()), id: \.offset) { i, c in
                WeekMark(cell: c, isToday: days[i] == today).frame(width: cell, height: cell)
            }
        }
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) { name; marks }
            } else {
                HStack(spacing: 6) { name; Spacer(minLength: 2); marks }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(compound.name)
        .accessibilityValue(spoken(cells))
        .accessibilityHint("Opens \(compound.name)")
        .accessibilityAddTraits(.isButton)
    }

    private var legend: some View {
        // Only the marks that appear this week are explained.
        let shown = Set(rows.flatMap(\.cells))
        let order: [WeekCell] = [.done, .due, .upcoming, .rest, .noRecord, .skipped]
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { legendItems(order.filter(shown.contains)) }
            let items = order.filter(shown.contains)
            let half = (items.count + 1) / 2
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) { legendItems(Array(items.prefix(half))) }
                HStack(spacing: 12) { legendItems(Array(items.dropFirst(half))) }
            }
            // At the largest sizes, one per line, so the legend never widens Home.
            VStack(alignment: .leading, spacing: 6) { legendItems(items) }
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func legendItems(_ cells: [WeekCell]) -> some View {
        ForEach(cells, id: \.self) { c in
            HStack(spacing: 4) {
                WeekMark(cell: c, isToday: false).frame(width: 14, height: 14)
                Text(c.label).font(.caption2).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
        }
    }

    private func date(_ day: LocalDay) -> Date {
        day.date(hour: 12, minute: 0, in: .current) ?? clock.now
    }

    private func spoken(_ cells: [WeekCell]) -> String {
        zip(days, cells).filter { $0.1 != .none }.map { day, c in
            let name = day == today ? "Today" : date(day).formatted(.dateTime.weekday(.wide))
            return "\(name) \(c.label)"
        }.joined(separator: ", ")
    }
}

/// One day's mark. Shape carries the meaning as well as colour, so it reads
/// in greyscale and for colour-blind eyes.
struct WeekMark: View {
    let cell: WeekCell
    var isToday: Bool

    var body: some View {
        GeometryReader { g in
            let s = min(g.size.width, g.size.height)
            ZStack {
                switch cell {
                case .done:
                    Circle().fill(Theme.accent)
                    Image(systemName: "checkmark").font(.system(size: s * 0.42, weight: .bold)).foregroundStyle(Theme.onAccent)
                case .skipped:
                    Circle().strokeBorder(Theme.secondaryText.opacity(0.5), lineWidth: 1.5)
                    Rectangle().fill(Theme.secondaryText.opacity(0.7)).frame(width: s * 0.42, height: 1.5)
                case .due:
                    Circle().fill(Theme.dueFill)
                    Circle().strokeBorder(Theme.due, lineWidth: 2)
                case .noRecord:
                    Circle().strokeBorder(Theme.due.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [2.5, 2.5]))
                case .upcoming:
                    Circle().strokeBorder(Theme.accent.opacity(0.75), lineWidth: 1.5)
                case .rest:
                    Image(systemName: "moon.fill").font(.system(size: s * 0.38)).foregroundStyle(Theme.secondaryText.opacity(0.55))
                case .none:
                    Circle().fill(Theme.secondaryText.opacity(0.18)).frame(width: 3, height: 3)
                }
            }
            .frame(width: s, height: s)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
