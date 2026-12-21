import AlbertCore
import Charts
import SwiftData
import SwiftUI

// Progress › Body composition: weight, body fat, lean and skeletal muscle
// mass and visceral fat, side by side with where each number came from.
// Every source stays separate (a filter, never a merged number); everything
// but weight is labelled an estimate; Apple Health readings are shown as
// imported, not confirmed. Nothing here interprets a change.

extension BodyKind {
    var color: Color {
        switch self {
        case .weight: Theme.popBlue
        case .bodyFat, .visceralFat: Theme.popPurple
        case .leanMass, .muscle: Theme.popGold
        }
    }
    var icon: String {
        switch self {
        case .weight: "scalemass"
        case .bodyFat: "percent"
        case .leanMass: "figure.strengthtraining.traditional"
        case .muscle: "figure.arms.open"
        case .visceralFat: "circle.dotted.circle"
        }
    }
}

struct BodyCompositionView: View {
    @Environment(AppClock.self) private var clock
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var weights: [WeightEntry]
    @Query private var weightSources: [WeightSource]
    @Query private var measurements: [BodyMeasurement]
    @Query private var labValues: [LabValue]
    @Query private var attachments: [RecordAttachment]
    private var health = HealthStore.shared

    @State private var source: String?
    @State private var addKind: BodyKind?

    /// Mass in the unit of the latest weigh-in.
    private var massUnit: String { weights.first?.unit ?? "lb" }

    /// Every body reading, from every source, one per source and day.
    private var all: [BodyReading] {
        let titles = Dictionary(attachments.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let weightDocs = Dictionary(weightSources.map { ($0.weightID, $0.attachmentID) }, uniquingKeysWith: { a, _ in a })
        func dbl(_ d: Decimal) -> Double { NSDecimalNumber(decimal: d).doubleValue }
        func from(_ doc: UUID?, device: String) -> BodySource {
            if let doc { return .document(title: titles[doc] ?? "A removed file") }
            return .hand(device: device)
        }
        var out: [BodyReading] = []
        for w in weights {
            out.append(BodyReading(id: "weight|\(w.id)", kind: .weight, value: dbl(w.value), unit: w.unit, date: w.takenAt,
                                   source: from(weightDocs[w.id], device: "")))
        }
        for m in measurements {
            guard let kind = BodyKind(extracted: m.kind), kind != .weight else { continue }
            out.append(BodyReading(id: "measure|\(m.id)", kind: kind, value: dbl(m.value), unit: m.unit, date: m.takenAt,
                                   source: from(m.sourceAttachmentID, device: BodySource.handDevice(from: m.sourceText))))
        }
        for v in labValues {
            guard let kind = BodyKind(markerID: v.markerID) else { continue }
            out.append(BodyReading(id: "lab|\(v.id)", kind: kind, value: dbl(v.value), unit: v.unit, date: v.collectedAt,
                                   source: from(v.sourceAttachmentID, device: v.sourceAttachmentID == nil ? v.provider : "")))
        }
        if health.enabled.contains(.weight) {
            for r in health.distinctWeights(manual: weights) {
                out.append(BodyReading(id: "hk|\(r.id)", kind: .weight, value: r.value, unit: r.unit, date: r.start,
                                       source: .appleHealth(name: r.sourceName)))
            }
        }
        for (hk, kind) in [(ObservationKind.bodyFat, BodyKind.bodyFat), (.leanMass, .leanMass)] where health.enabled.contains(hk) {
            for r in health.of(hk) {
                out.append(BodyReading(id: "hk|\(r.id)", kind: kind, value: r.value, unit: r.unit, date: r.start,
                                       source: .appleHealth(name: r.sourceName)))
            }
        }
        return BodyComposition.deduplicated(out, zone: .current)
    }

    var body: some View {
        let readings = all
        let shown = BodyComposition.filter(readings, source: source)
        let latest = BodyComposition.latest(shown)
        List {
            Section {
                Text("Each number with where it came from. Everything but weight is a device's own estimate; sources are kept apart, never combined.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
            }

            let labels = BodyComposition.sourceLabels(readings)
            if labels.count > 1 {
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            chip("All", on: source == nil) { source = nil }
                            ForEach(labels, id: \.self) { l in chip(l, on: source == l) { source = l } }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                } header: { Text("Source") }
            }

            Section {
                BodyOverview(latest: latest, unit: massUnit, filtered: source != nil) { addKind = $0 }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
            } header: { Text("Latest") }

            Section {
                BodyTrendChart(kind: .weight, readings: shown, unit: massUnit, now: clock.now)
                BodyTrendChart(kind: .bodyFat, readings: shown, unit: "%", now: clock.now)
                BodyTrendChart(kind: .leanMass, readings: shown, unit: massUnit, now: clock.now)
            } header: {
                Text("Last 90 days")
            } footer: {
                Text("Solid line: measured. Dashed line: a device estimate. Each source has its own line and marker; nothing is averaged or joined across sources.")
            }

            Section {
                Button { addKind = .bodyFat } label: {
                    Label("Add a reading by hand", systemImage: "plus.circle.fill").font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(Theme.accent)
            } footer: {
                Text("Or attach a scan or report (Hume, InBody, DEXA) and choose Find values; nothing is added until you confirm it. Readings a scale writes to Apple Health appear here once Body fat % or Lean body mass is turned on in Data › Connected Sources.")
            }
        }
        .albertList()
        .navigationTitle("Body composition")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $addKind) { ReadingEntrySheet(initialChoice: $0.entryChoice ?? ExtractedKind.bodyFatPercent.rawValue) }
        .task { await health.refresh(now: clock.now) }
    }

    private func chip(_ title: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(on ? Theme.popBlue : Theme.card, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.clear : Theme.hairline))
                .foregroundStyle(on ? Theme.onPopBlue : Theme.primaryText)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

extension BodyKind {
    /// The reading the add-by-hand sheet opens on. Weight has its own sheet.
    var entryChoice: String? {
        switch self {
        case .weight: nil
        case .bodyFat: ExtractedKind.bodyFatPercent.rawValue
        case .muscle: ExtractedKind.skeletalMuscleMass.rawValue
        case .leanMass: "leanBodyMass"
        case .visceralFat: "visceralFatLevel"
        }
    }
}

/// The latest reading of each kind as tiles: weight, the one direct
/// measurement, across the top; the four estimates in a grid below. Every
/// tile carries its date, its source and its two provenance tags.
private struct BodyOverview: View {
    let latest: [BodyKind: BodyReading]
    let unit: String
    /// A source filter is on, so an empty tile means "none from this source".
    let filtered: Bool
    let add: (BodyKind) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let rest = BodyComposition.kinds.filter { $0 != .weight }
        VStack(spacing: 12) {
            tile(.weight, hero: true)
            if typeSize.isAccessibilitySize {
                ForEach(rest) { tile($0) }
            } else {
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(0..<(rest.count + 1) / 2, id: \.self) { row in
                        GridRow {
                            tile(rest[row * 2])
                            if row * 2 + 1 < rest.count { tile(rest[row * 2 + 1]) } else { Color.clear }
                        }
                    }
                }
            }
        }
    }

    private func tile(_ kind: BodyKind, hero: Bool = false) -> some View {
        BodyTile(kind: kind, reading: latest[kind], unit: unit, hero: hero, filtered: filtered,
                 add: kind.entryChoice == nil ? nil : { add(kind) })
    }
}

/// One metric's most recent reading: the number first, then when, where
/// from, and how it was obtained. Empty, it says so plainly and offers to add one.
private struct BodyTile: View {
    let kind: BodyKind
    let reading: BodyReading?
    let unit: String
    var hero = false
    var filtered = false
    var add: (() -> Void)?

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.tileRadius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: hero ? 12 : 10) {
            HStack(spacing: 8) {
                Image(systemName: kind.icon)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(reading == nil ? Theme.secondaryText : kind.color)
                    .frame(width: 28, height: 28)
                    .background((reading == nil ? Theme.secondaryText : kind.color).opacity(0.13),
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)
                Text(kind.title).font(.footnote.weight(.semibold)).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            if let reading { filled(reading) } else { empty }
        }
        .padding(hero ? 18 : 14)
        .frame(maxWidth: .infinity, maxHeight: hero ? nil : .infinity, alignment: .topLeading)
        .background {
            if reading == nil {
                shape.fill(Theme.card.opacity(0.55))
            } else {
                shape.fill(Theme.card)
                // A breath of the series colour in one corner names the metric; it never changes with the value.
                shape.fill(LinearGradient(colors: [kind.color.opacity(hero ? 0.10 : 0.07), .clear],
                                          startPoint: .topLeading, endPoint: .center))
            }
        }
        .overlay {
            if reading == nil {
                shape.strokeBorder(Theme.hairline, style: StrokeStyle(lineWidth: 1.2, dash: [5, 4]))
            } else {
                shape.strokeBorder(Theme.hairline, lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func filled(_ r: BodyReading) -> some View {
        let p = parts(r)
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if !p.prefix.isEmpty { Text(p.prefix).font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
            Text(p.number)
                .font(Theme.display(hero ? .largeTitle : .title, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            if !p.unit.isEmpty { Text(p.unit).font(.subheadline.weight(.medium)).foregroundStyle(.secondary) }
        }
        Group {
            if hero {
                Text("\(r.date.formatted(date: .abbreviated, time: .omitted)) · \(r.source.detail)")
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.date.formatted(date: .abbreviated, time: .omitted))
                    Text(r.source.detail).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .font(hero ? .subheadline : .caption).foregroundStyle(.secondary)
        ViewThatFits(in: .horizontal) {
            HStack(spacing: hero ? 5 : 10) { ForEach(r.tags, id: \.self) { ProvenanceTag(tag: $0, compact: !hero) } }
            VStack(alignment: .leading, spacing: 4) { ForEach(r.tags, id: \.self) { ProvenanceTag(tag: $0, compact: !hero) } }
        }
    }

    @ViewBuilder private var empty: some View {
        Text(filtered ? "None from this source" : "No confirmed measurement yet")
            .font(.footnote).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if let add, !filtered {
            Button(action: add) {
                Label("Add", systemImage: "plus").font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Add \(kind.title.lowercased())")
        }
    }

    /// "Level" 9 · 23.6 "%" · 151.3 "lb", in the person's mass unit.
    private func parts(_ r: BodyReading) -> (prefix: String, number: String, unit: String) {
        func n(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0...1))) }
        switch r.unit {
        case "level", "": return ("Level", n(r.value), "")
        case let u where ["lb", "kg"].contains(u) && u != unit && ["lb", "kg"].contains(unit):
            return ("", n(Trend.convert(r.value, from: r.unit, to: unit)), unit)
        default: return ("", n(r.value), r.unit)
        }
    }
}

/// One metric over the last 90 days: points joined by a line, solid when
/// measured, dashed when estimated.
private struct BodyTrendChart: View {
    let kind: BodyKind
    let readings: [BodyReading]
    let unit: String
    let now: Date

    var body: some View {
        let since = now.addingTimeInterval(-90 * 86_400)
        let points = BodyComposition.series(readings, kind: kind, since: since, unit: unit)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Capsule().fill(kind.color).frame(width: 16, height: 4)
                Text(kind.title).font(.subheadline.weight(.semibold))
                Text(kind.isEstimate ? "· estimate" : "· measured").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Text(unit).font(.caption).foregroundStyle(.secondary)
            }
            if points.count >= 2 {
                // One line per source: readings from different devices are never joined.
                Chart(points) { p in
                    LineMark(x: .value("Date", p.date), y: .value(kind.title, p.value),
                             series: .value("Source", p.source.label))
                        // Imported lines are a lighter tint (still 3:1 on the card): shown, not confirmed.
                        .foregroundStyle(kind.color.opacity(p.source.isConfirmed ? 1 : 0.75))
                        .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round,
                                               dash: kind.isEstimate ? [6, 4] : []))
                        .interpolationMethod(.monotone)
                    PointMark(x: .value("Date", p.date), y: .value(kind.title, p.value))
                        .foregroundStyle(kind.color.opacity(p.source.isConfirmed ? 1 : 0.75))
                        .symbol(by: .value("Source", p.source.label))
                        .symbolSize(40)
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .chartLegend(BodyComposition.mixesSources(points) ? .visible : .hidden)
                .frame(height: BodyComposition.mixesSources(points) ? 150 : 120)
                .accessibilityLabel("\(kind.title), \(points.count) readings in the last 90 days")
            } else {
                Text(points.isEmpty ? "No readings in the last 90 days." : "One reading in the last 90 days; a line appears with two.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
