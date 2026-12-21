import AlbertCore
import Charts
import SwiftData
import SwiftUI

/// What was logged, when, for one entry over 7, 30 or 90 days, with weight on
/// the same dates underneath. Every mark is a record the person entered. This
/// is not an estimate of anything in the body.
struct DoseTimelineCard: View {
    var onOpen: (LogEvent) -> Void

    @Environment(AppClock.self) private var clock
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]
    @Query(sort: \LogEvent.eventTime) private var logs: [LogEvent]
    @Query(sort: \WeightEntry.takenAt) private var weights: [WeightEntry]

    @State private var compoundID: UUID?
    @State private var days = 30
    @State private var selectedID: UUID?

    private var compound: Compound? { compounds.first { $0.id == compoundID } ?? compounds.first }

    private var domain: ClosedRange<Date> {
        clock.now.addingTimeInterval(-Double(days) * 86_400)...clock.now
    }

    private var points: [LogEvent] {
        guard let compound else { return [] }
        return logs.filter { $0.compound?.id == compound.id && !$0.isSkip && domain.contains($0.eventTime) }
    }

    private func amount(_ log: LogEvent) -> Double { NSDecimalNumber(decimal: log.amount).doubleValue }

    var body: some View {
        let shown = points
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dose timeline").eyebrow()
                Spacer()
                Menu {
                    ForEach(compounds) { c in
                        Button(c.name) {
                            compoundID = c.id
                            selectedID = nil
                        }
                    }
                } label: {
                    Label(compound?.name ?? "Choose", systemImage: "chevron.up.chevron.down")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                .accessibilityLabel("Peptide, \(compound?.name ?? "none")")
            }

            Picker("Range", selection: $days) {
                Text("7 days").tag(7)
                Text("30 days").tag(30)
                Text("90 days").tag(90)
            }
            .pickerStyle(.segmented)
            .onChange(of: days) { selectedID = nil }

            if shown.isEmpty {
                Text("No doses logged in this range.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                Chart(shown) { log in
                    BarMark(x: .value("When", log.eventTime), y: .value("Amount", amount(log)), width: .fixed(3))
                        .foregroundStyle(Theme.accent.opacity(0.3))
                    PointMark(x: .value("When", log.eventTime), y: .value("Amount", amount(log)))
                        .symbolSize(log.id == selectedID ? 180 : 60)
                        .foregroundStyle(log.id == selectedID ? Theme.due : Theme.accent)
                }
                .chartXScale(domain: domain)
                .chartYAxisLabel("Amount logged (\(compound?.unit ?? ""))")
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(SpatialTapGesture().onEnded { value in
                                guard let frame = proxy.plotFrame else { return }
                                let x = value.location.x - geo[frame].origin.x
                                guard let date: Date = proxy.value(atX: x) else { return }
                                selectedID = shown.min {
                                    abs($0.eventTime.timeIntervalSince(date)) < abs($1.eventTime.timeIntervalSince(date))
                                }?.id
                            })
                    }
                }
                .frame(height: 150)
                .accessibilityLabel("\(shown.count) doses logged in the last \(days) days")
            }

            if let selected = shown.first(where: { $0.id == selectedID }) {
                VStack(alignment: .leading, spacing: 8) {
                    DoseRow(log: selected, showName: false)
                    Button("Open record") { onOpen(selected) }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else if !shown.isEmpty {
                Text("Tap a point to see the record.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            weightChart

            Text("Each mark is an amount you logged, on the day you logged it for. It is not an estimate of levels in your body.")
                .font(.caption2).foregroundStyle(.secondary)
        }
        .albertCard()
    }

    @ViewBuilder private var weightChart: some View {
        let unit = weights.last?.unit ?? WeightEntry.units[0]
        let inRange = weights.filter { domain.contains($0.takenAt) }
        if inRange.count >= 2 {
            Divider().overlay(Theme.hairline)
            Chart(inRange) { entry in
                let value = Trend.convert(NSDecimalNumber(decimal: entry.value).doubleValue, from: entry.unit, to: unit)
                LineMark(x: .value("When", entry.takenAt), y: .value("Weight", value))
                    .foregroundStyle(Theme.secondaryText.opacity(0.5))
                PointMark(x: .value("When", entry.takenAt), y: .value("Weight", value))
                    .symbolSize(24)
                    .foregroundStyle(Theme.secondaryText)
            }
            .chartXScale(domain: domain)
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel("Weight (\(unit)), same dates")
            .frame(height: 100)
            .accessibilityLabel("\(inRange.count) weigh-ins over the same \(days) days")
        }
    }
}
