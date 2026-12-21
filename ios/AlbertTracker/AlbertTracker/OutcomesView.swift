import AlbertCore
import Charts
import SwiftData
import SwiftUI

// How the person said their days went, on the same calendar as their doses.
// Every mark is something they logged, placed on the scale of words they
// picked from. Nothing is scored, coloured as good or bad, averaged into a
// verdict or connected to a dose: the two are only shown side by side.

struct OutcomesView: View {
    @Environment(AppClock.self) private var clock
    @Query(sort: \CheckIn.dayKey) private var checkIns: [CheckIn]
    @Query(sort: \OutcomeDetail.dayKey) private var details: [OutcomeDetail]
    @Query(sort: \LogEvent.eventTime) private var logs: [LogEvent]
    @State private var days = 30
    @State private var editing: CheckInDay?

    private static let labelWidth: CGFloat = 108
    private var today: LocalDay { LocalDay(clock.now, in: .current) }
    private var first: LocalDay { today.adding(days: -(days - 1)) }
    private func date(_ day: LocalDay) -> Date { day.date(hour: 12, minute: 0, in: .current) ?? clock.now }
    private var domain: ClosedRange<Date> {
        (first.date(hour: 0, minute: 0, in: .current) ?? clock.now)...(today.date(hour: 23, minute: 59, in: .current) ?? clock.now)
    }

    private struct Mark: Identifiable {
        let day: LocalDay
        let label: String
        var id: String { "\(day)|\(label)" }
    }

    private var window: [CheckIn] { checkIns.filter { c in c.day.map { $0 >= first && $0 <= today } ?? false } }
    private var detailWindow: [OutcomeDetail] {
        details.filter { d in LocalDay(key: d.dayKey).map { $0 >= first && $0 <= today } ?? false }
    }

    private var doseMarks: [Mark] {
        logs.filter { !$0.isSkip }.compactMap { l in
            let day = LocalDay(l.eventTime, in: .current)
            guard day >= first, day <= today, let name = l.compound?.name else { return nil }
            return Mark(day: day, label: name)
        }
    }
    private var feelingMarks: [Mark] { window.compactMap { c in c.feeling.isEmpty ? nil : c.day.map { Mark(day: $0, label: c.feeling) } } }
    private var energyMarks: [Mark] { window.compactMap { c in c.energy.isEmpty ? nil : c.day.map { Mark(day: $0, label: c.energy) } } }
    private var sleepBars: [(day: LocalDay, hours: Double)] {
        detailWindow.compactMap { d in
            guard let day = LocalDay(key: d.dayKey), let h = Outcomes.hours(d.sleepHours) else { return nil }
            return (day, h)
        }
    }
    private var sleepWords: [Mark] {
        detailWindow.compactMap { d in d.sleepQuality.isEmpty ? nil : LocalDay(key: d.dayKey).map { Mark(day: $0, label: d.sleepQuality) } }
    }
    private var notedDays: [OutcomeDetail] { detailWindow.filter { !Outcomes.tags(in: $0.noted).isEmpty }.reversed() }

    private var nothingLogged: Bool {
        feelingMarks.isEmpty && energyMarks.isEmpty && sleepBars.isEmpty && sleepWords.isEmpty && notedDays.isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("What you logged about each day, on the same calendar as your doses. Shown side by side; ALBERT draws no line between them.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Picker("Period", selection: $days) {
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                }
                .pickerStyle(.segmented)

                if nothingLogged {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nothing noted in this period").font(Theme.display(.title3))
                        Text("Note how a day went whenever you like: a feeling, your energy, sleep, or anything you noticed. It's all optional.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Button("Note today") { editing = CheckInDay(key: today.description) }
                            .buttonStyle(QuietCapsule())
                    }
                    .albertCard()
                }

                if !doseMarks.isEmpty {
                    card("Doses logged", caption: "One dot per logged dose.") {
                        strip(doseMarks, order: Array(Set(doseMarks.map(\.label))).sorted(), symbol: .circle)
                    }
                }
                if !feelingMarks.isEmpty {
                    card("Feeling", caption: "Your word for the day.") {
                        strip(feelingMarks, order: CheckInOptions.feelings, symbol: .square)
                    }
                }
                if !energyMarks.isEmpty {
                    card("Energy", caption: "As you logged it.") {
                        strip(energyMarks, order: CheckInOptions.levels.reversed(), symbol: .diamond)
                    }
                }
                if !sleepBars.isEmpty {
                    card("Hours slept", caption: "As you entered them.") {
                        Chart(sleepBars, id: \.day) { bar in
                            BarMark(x: .value("Day", date(bar.day), unit: .day), y: .value("Hours", bar.hours))
                                .foregroundStyle(Theme.popPurple)
                                .accessibilityLabel(bar.day.display)
                                .accessibilityValue(Outcomes.hoursText(bar.hours))
                        }
                        .chartXScale(domain: domain)
                        .chartYAxis {
                            AxisMarks(preset: .extended, position: .leading) { value in
                                AxisGridLine()
                                AxisValueLabel {
                                    if let h = value.as(Double.self) {
                                        Text(Outcomes.hoursText(h)).frame(width: Self.labelWidth, alignment: .leading)
                                    }
                                }
                            }
                        }
                        .frame(height: 130)
                    }
                }
                if !sleepWords.isEmpty {
                    card("How the night was", caption: "Your word for it.") {
                        strip(sleepWords, order: Outcomes.sleepQualities.reversed(), symbol: .triangle)
                    }
                }
                if !notedDays.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Noticed").eyebrow()
                        ForEach(notedDays, id: \.dayKey) { d in
                            Button { editing = CheckInDay(key: d.dayKey) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(LocalDay(key: d.dayKey)?.display ?? d.dayKey).font(.subheadline.weight(.semibold))
                                    Text(d.noted).font(.subheadline).foregroundStyle(.secondary)
                                    let sameDay = doseMarks.filter { $0.day.description == d.dayKey }.map(\.label)
                                    if !sameDay.isEmpty {
                                        Text("Logged that day: \(sameDay.joined(separator: ", "))")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens that day's check-in")
                        }
                    }
                    .albertCard()
                }
            }
            .padding(16)
        }
        .background(Theme.canvas)
        .navigationTitle("How you felt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { editing = CheckInDay(key: today.description) } label: { Image(systemName: "plus") }
                .accessibilityLabel("Note how today went")
        }
        .sheet(item: $editing) { CheckInSheet(dayKey: $0.key) }
    }

    private func card<C: View>(_ title: String, caption: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).eyebrow()
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            content()
        }
        .albertCard()
    }

    /// One row per word, one mark per day it was logged. The rows are the
    /// person's own scale in its own order; position is not a score.
    private func strip(_ marks: [Mark], order: [String], symbol: BasicChartSymbolShape) -> some View {
        let rows = order.filter { o in marks.contains { $0.label == o } }
            + Array(Set(marks.map(\.label)).subtracting(order)).sorted()
        return Chart(marks) { m in
            PointMark(x: .value("Day", date(m.day), unit: .day), y: .value("Logged", m.label))
                .symbol(symbol)
                .symbolSize(70)
                .foregroundStyle(Theme.primaryText)
                .accessibilityLabel(m.day.display)
                .accessibilityValue(m.label)
        }
        .chartXScale(domain: domain)
        .chartYScale(domain: rows)
        .chartYAxis {
            // One label width on every chart, so the days line up down the page.
            AxisMarks(preset: .extended, position: .leading) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let word = value.as(String.self) {
                        Text(word).lineLimit(1).frame(width: Self.labelWidth, alignment: .leading)
                    }
                }
            }
        }
        .frame(height: CGFloat(rows.count) * 30 + 34)
    }
}
