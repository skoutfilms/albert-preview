import AlbertCore
import Charts
import SwiftData
import SwiftUI

enum HistoryRange: String, CaseIterable, Identifiable {
    case all = "All time"
    case week = "Last 7 days"
    case month = "Last 30 days"
    case quarter = "Last 90 days"
    case half = "Last 6 months"
    case year = "Last year"

    var id: String { rawValue }
    var days: Int? {
        switch self {
        case .all: return nil
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        case .half: return 182
        case .year: return 365
        }
    }
}

/// Weight over time: a summary that keeps the latest reading and the trend
/// apart, a chart, and the full weigh-in history with filters. It reports
/// what was recorded and does not connect a change to anything in the stack.
struct ProgressTab: View {
    @Environment(\.modelContext) private var context
    @Environment(AppClock.self) private var clock
    @Query(sort: \WeightEntry.takenAt, order: .reverse) private var entries: [WeightEntry]
    @Query private var weightSources: [WeightSource]

    @State private var target: WeightTarget?
    @State private var selected: WeightEntry?
    @State private var range: HistoryRange = .all
    @State private var photosOnly = false
    @State private var comparing = false
    @State private var showingKind: ObservationKind?
    @State private var notice: SavedNotice?
    private var health = HealthStore.shared
    private var photos = PhotoStore.shared

    /// Everything is shown in the unit of the most recent entry.
    private var unit: String { entries.first?.unit ?? imported.last?.unit ?? WeightEntry.units[0] }

    /// Imported weights that are not a repeat of a manual weigh-in.
    private var imported: [HealthRecord] {
        health.enabled.contains(.weight) ? health.distinctWeights(manual: entries) : []
    }

    private var manualPoints: [TrendPoint] {
        entries.map {
            TrendPoint(date: $0.takenAt,
                       value: Trend.convert(NSDecimalNumber(decimal: $0.value).doubleValue,
                                            from: $0.unit, to: unit))
        }
    }

    private var importedPoints: [TrendPoint] {
        imported.map { TrendPoint(date: $0.start, value: Trend.convert($0.value, from: $0.unit, to: unit)) }
    }

    /// Every distinct reading, yours and imported, for the summary and trend.
    private var points: [TrendPoint] { manualPoints + importedPoints }

    private var filtersActive: Bool { range != .all || photosOnly }

    private var filtered: [WeightEntry] {
        let cutoff = range.days.map { clock.now.addingTimeInterval(-Double($0) * 86_400) }
        return entries.filter { entry in
            if let cutoff, entry.takenAt < cutoff { return false }
            if photosOnly, !photos.has(entry.id) { return false }
            return true
        }
    }

    var body: some View {
        NavigationStack {
            List {
                BodyCompositionEntry()
                LabValuesEntry()
                MoreRecordsEntry()
                if !entries.isEmpty || !imported.isEmpty {
                    summarySection
                    chartSection
                }
                HealthProgressSection(showing: $showingKind)
                if !entries.isEmpty {
                    historySection
                }
            }
            .albertList()
            .overlay {
                if entries.isEmpty && health.observations.isEmpty && !health.connected {
                    ContentUnavailableView {
                        Label("No weigh-ins yet", systemImage: "chart.xyaxis.line")
                    } description: {
                        Text("Add a dated weight, with a photo or note if you like. A trend appears once there are a few entries.")
                    } actions: {
                        Button("Add weigh-in") { target = WeightTarget(editing: nil) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            .navigationTitle("Progress")
            .toolbar {
                Button { target = WeightTarget(editing: nil) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Add weigh-in")
            }
            .navigationDestination(item: $selected) { WeighInDetailView(entry: $0, onRemoved: { notice = $0 }) }
            .navigationDestination(isPresented: $comparing) { CompareView() }
            .navigationDestination(item: $showingKind) { ObservationListView(kind: $0) }
            .task { await health.refresh(now: clock.now) }
            .sheet(item: $target) { WeightSheet(target: $0, defaultUnit: unit) }
            .receiptBanner($notice)
        }
    }

    private var historySection: some View {
        let shown = filtered
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Menu {
                        Picker("Date range", selection: $range) {
                            ForEach(HistoryRange.allCases) { Text($0.rawValue).tag($0) }
                        }
                    } label: {
                        chip(range.rawValue, icon: "calendar", on: range != .all)
                    }
                    .accessibilityLabel("Date range, \(range.rawValue)")

                    Button { photosOnly.toggle() } label: {
                        chip("Has photo", icon: "photo", on: photosOnly)
                    }
                    .accessibilityAddTraits(photosOnly ? .isSelected : [])
                }
                HStack {
                    Text(filtersActive ? "\(shown.count) of \(entries.count) weigh-ins"
                                       : "\(entries.count) weigh-ins")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if filtersActive {
                        Button("Clear filters") {
                            range = .all
                            photosOnly = false
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
            .buttonStyle(.borderless)

            if entries.filter({ photos.has($0.id) }).count >= 2 {
                Button { comparing = true } label: {
                    Label("Compare two photos", systemImage: "rectangle.split.2x1")
                        .font(.subheadline.weight(.semibold))
                }
            }

            if shown.isEmpty {
                Text("No weigh-ins match these filters.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(shown) { entry in
                Button { selected = entry } label: {
                    WeighInRow(entry: entry, fromDocument: weightSources.contains { $0.weightID == entry.id })
                }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open weigh-in")
                    // Removing keeps it, photo included, in Data › Removed entries.
                    .swipeActions {
                        Button("Remove", role: .destructive) { notice = Receipts.removed(entry, context: context, now: clock.now) }
                    }
            }

        } header: {
            Text("All weigh-ins")
        }
    }

    private func chip(_ text: String, icon: String, on: Bool) -> some View {
        Label(text, systemImage: icon)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .foregroundStyle(on ? Theme.onAccent : Theme.accent)
            .background(on ? Theme.accent : Theme.well, in: Capsule())
    }

    private var summarySection: some View {
        let summary = Trend.summary(points, now: clock.now, zone: .current)
        return Section {
            if let latest = summary.latest {
                latestHero(latest)
            }
            LabeledContent("7-day average") {
                Text(summary.recentAverage.map { "\(format($0)) \(unit)" }
                     ?? "Needs \(Trend.minimumEntries) entries this week")
            }
            LabeledContent("Change from the 7 days before") {
                Text(summary.change.map { "\(signed($0)) \(unit)" } ?? "Not enough entries yet")
            }
            if !entries.isEmpty {
                NavigationLink("How is this calculated?") {
                    WeightSourcesView(points: entries.map { ($0, TrendPoint(date: $0.takenAt,
                        value: Trend.convert(NSDecimalNumber(decimal: $0.value).doubleValue, from: $0.unit, to: unit))) },
                                      unit: unit)
                }
                .foregroundStyle(Theme.accent)
            }
        } footer: {
            Text("Latest is one reading. The average smooths day-to-day swings. ALBERT shows what you recorded and does not link a change to anything you track.")
        }
    }

    private var chartSection: some View {
        let sorted = manualPoints.sorted { $0.date < $1.date }
        let fromHealth = importedPoints.sorted { $0.date < $1.date }
        let average = Trend.movingAverage(points, zone: .current)
        // The wash under the line starts just below the lowest value shown.
        let floor = ((sorted + fromHealth + average).map(\.value).min() ?? 0) - 1
        return Section {
            Chart {
                ForEach(sorted, id: \.self) { p in
                    PointMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                        .foregroundStyle(by: .value("Series", "Weigh-ins"))
                }
                ForEach(fromHealth, id: \.self) { p in
                    PointMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                        .symbol(.diamond)
                        .foregroundStyle(by: .value("Series", "Apple Health"))
                }
                // A soft wash of the accent under the average, so the line
                // carries on a dark screen. The same colour whichever way it
                // moves: it marks the line, never whether a change is good.
                ForEach(average, id: \.self) { p in
                    AreaMark(x: .value("Date", p.date), yStart: .value("Floor", floor), yEnd: .value("Weight", p.value))
                        .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.28), Theme.accent.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                }
                ForEach(average, id: \.self) { p in
                    LineMark(x: .value("Date", p.date), y: .value("Weight", p.value))
                        .foregroundStyle(by: .value("Series", "7-day average"))
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                }
            }
            .chartForegroundStyleScale(["Weigh-ins": Theme.secondaryText, "Apple Health": Theme.due,
                                        "7-day average": Theme.accent])
            .chartYScale(domain: .automatic(includesZero: false))
            .chartYAxisLabel(unit)
            .frame(height: 220)
            .padding(.vertical, 8)
            .accessibilityLabel("Weight chart, \(sorted.count) weigh-ins and \(fromHealth.count) from Apple Health, in \(unit)")
        }
    }

    /// The latest weigh-in, large: the number first, then when and where it came from.
    private func latestHero(_ latest: TrendPoint) -> some View {
        let health = imported.last.flatMap { $0.start == latest.date ? $0 : nil }
        let manual = entries.first { $0.takenAt == latest.date }
        let fromDoc = manual.map { m in weightSources.contains { $0.weightID == m.id } } ?? false
        let source = health.map { "Apple Health · \($0.sourceName)" } ?? (fromDoc ? "From a confirmed document" : "Your weigh-in")
        return VStack(alignment: .leading, spacing: 6) {
            Text("Latest").eyebrow()
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(format(latest.value)).font(Theme.display(.largeTitle)).monospacedDigit()
                Text(unit).font(.title3.weight(.medium)).foregroundStyle(.secondary)
            }
            Text("\(latest.date.formatted(date: .abbreviated, time: .omitted)) · \(source)")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 5) {
                ProvenanceTag(tag: .measured)
                ProvenanceTag(tag: health == nil ? .confirmed : .imported)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    private func format(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func signed(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false)))
    }
}


/// Progress's door to Body composition: the five metrics in their series
/// colours, named plainly. It shows no values here, so no number appears
/// without its source.
struct BodyCompositionEntry: View {
    var body: some View {
        Section {
            NavigationLink { BodyCompositionView() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach(BodyComposition.kinds) { k in
                            Image(systemName: k.icon)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(k.color)
                                .frame(width: 30, height: 30)
                                .background(k.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Body composition").font(Theme.display(.title3))
                        Text("Weight, body fat, lean and muscle mass, visceral fat. Every number with its source; sources kept apart.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .listRowBackground(
            ZStack {
                Theme.card
                // A soft wash of the three series colours: identity, not a reading.
                LinearGradient(colors: [Theme.popBlue.opacity(0.09), Theme.popPurple.opacity(0.06), Theme.popGold.opacity(0.05), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        )
    }
}

/// Progress's door to Lab values & readings: the test families in their
/// colours, named plainly, and how many tests there are. No values here.
struct LabValuesEntry: View {
    @Query private var values: [LabValue]

    var body: some View {
        let tests = Set(values.compactMap { v in LabCatalog.marker(v.markerID).flatMap { $0.group == .bodyComposition ? nil : $0.id } })
        Section {
            NavigationLink { LabValuesView() } label: {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach([LabGroup.hormones, .thyroid, .metabolic, .lipids, .vitamins], id: \.self) { g in
                            Image(systemName: g.icon)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(g.color)
                                .frame(width: 30, height: 30)
                                .background(g.color.opacity(0.13), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Lab values & readings").font(Theme.display(.title3))
                        Text(tests.isEmpty ? "Hormones, thyroid, lipids and more, as printed on your reports. Nothing yet."
                             : "\(tests.count) \(tests.count == 1 ? "test" : "tests"), each as printed, with its source. No ranges or flags.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 8)
            }
        }
        .listRowBackground(
            ZStack {
                Theme.card
                LinearGradient(colors: [Theme.popPurple.opacity(0.08), Theme.popBlue.opacity(0.06), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        )
    }
}
