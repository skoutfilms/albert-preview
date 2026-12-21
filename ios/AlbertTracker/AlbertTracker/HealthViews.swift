import AlbertCore
import Charts
import SwiftData
import SwiftUI

// MARK: Data → Connected Sources

struct ConnectedSourcesView: View {
    @Environment(AppClock.self) private var clock
    @State private var confirmClear = false
    private var health = HealthStore.shared

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "heart.text.square.fill").font(.title).foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Health").font(.headline)
                        Text(health.connected ? "Connected · read-only" : "Not connected")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                if health.usingFixture {
                    Label("Demo: sample records stand in for Apple Health in this build.", systemImage: "testtube.2")
                        .font(.caption).foregroundStyle(Theme.due)
                }
                if !health.isAvailable {
                    Text("Apple Health is not available on this device.").font(.subheadline)
                } else if !health.connected {
                    Button("Connect Apple Health") { health.connect() }
                }
            } footer: {
                Text("Optional. ALBERT only reads what you choose below and never writes to Apple Health. Everything else in ALBERT works without it.")
            }

            if health.connected {
                Section {
                    ForEach(ObservationKind.allCases) { kind in
                        VStack(alignment: .leading, spacing: 4) {
                            Toggle(isOn: Binding(
                                get: { health.enabled.contains(kind) },
                                set: { on in Task { await health.setEnabled(kind, on, now: clock.now) } }
                            )) {
                                Label(kind.title, systemImage: kind.icon)
                            }
                            if health.enabled.contains(kind) {
                                Text(status(kind)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    Text("What ALBERT reads")
                } footer: {
                    Text("ALBERT reads the last \(HealthStore.lookbackDays) days, from \(health.windowStart(now: clock.now).formatted(date: .abbreviated, time: .omitted)) to today. You are asked for access to a category when you turn it on.")
                }

                Section {
                    LabeledContent("Last read") {
                        Text(health.lastImport.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
                    }
                    if let r = health.lastResult {
                        LabeledContent("Last read changed") {
                            Text("\(r.added) added · \(r.updated) updated · \(r.removed) removed")
                        }
                    }
                    if let problem = health.problem {
                        Text(problem).font(.subheadline).foregroundStyle(Theme.due)
                    }
                    Button(health.isWorking ? "Reading…" : "Read again now") {
                        Task { await health.refresh(now: clock.now) }
                    }
                    .disabled(health.isWorking || health.enabled.isEmpty)
                } footer: {
                    Text("Reading again replaces what ALBERT holds for this period with what Apple Health has now. Records you deleted in Health are removed here too.")
                }

                Section {
                    Text("To change what ALBERT can read, open the Health app, tap your picture, then Privacy, then Apps, then ALBERT. Apple Health does not tell ALBERT whether you declined a category, so a category you have not allowed simply shows no data here.")
                        .font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("Managing access")
                }
            }

            if health.connected || !health.observations.isEmpty {
                Section {
                    if health.connected {
                        Button("Stop importing") { health.stopImporting() }
                    }
                    Button("Clear imported data", role: .destructive) { confirmClear = true }
                        .disabled(health.observations.isEmpty)
                } footer: {
                    Text("\(health.observations.count) imported records on this device. They are kept out of ALBERT backups and out of this phone's device backup. Your own weigh-ins, photos, doses and check-ins are stored separately.")
                }
            }

            Section {
                Text("Apple Watch, and other trackers and apps that share with Apple Health, appear here through Apple Health. Their own scores stay in their own apps.")
                    .font(.footnote).foregroundStyle(.secondary)
            } header: {
                Text("Other trackers")
            }
        }
        .albertList()
        .navigationTitle("Connected Sources")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Clear imported data?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear \(health.observations.count) imported records", role: .destructive) { health.clearImported() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes what ALBERT read from Apple Health. Nothing in Apple Health changes, and your own weigh-ins, photos, doses and check-ins are kept.")
        }
    }

    private func status(_ kind: ObservationKind) -> String {
        let list = health.of(kind)
        guard let first = list.first, let last = list.last else { return kind.emptyMessage }
        let sources = Set(list.flatMap { $0.sourceName.components(separatedBy: " + ") }).sorted().joined(separator: ", ")
        let span = first.day == last.day ? first.day.shortDisplay : "\(first.day.shortDisplay) to \(last.day.shortDisplay)"
        let noun = kind == .steps ? "days with data" : (kind == .weight ? "readings" : "sessions")
        var s = "\(list.count) \(noun) · \(span) · from \(sources)"
        let today = LocalDay(clock.now, in: .current)
        if let age = HealthInsights.daysSinceLatest(kind, in: list, today: today), age >= 3 {
            s += "\nNothing newer than \(last.day.shortDisplay) (\(age) days ago)."
        }
        return s
    }
}

// MARK: The records behind a number

struct ObservationListView: View {
    let kind: ObservationKind
    @Environment(AppClock.self) private var clock
    private var health = HealthStore.shared

    init(kind: ObservationKind) { self.kind = kind }

    var body: some View {
        let list = health.of(kind).reversed()
        let insight = kind == .steps ? HealthInsights.steps(health.of(.steps), today: LocalDay(clock.now, in: .current)) : nil
        List {
            if let insight {
                Section {
                    LabeledContent("7-day average", value: "\(insight.average.formatted()) steps/day")
                    LabeledContent("Days counted", value: "\(insight.daysWithData) of \(insight.daysInRange)")
                    LabeledContent("Period", value: "\(insight.from.shortDisplay) to \(insight.through.shortDisplay)")
                } footer: {
                    Text("Days marked “Counted” below make up this average. Today is left out because it is not finished. Days with no data are left out, not counted as zero.")
                }
            }
            Section {
                ForEach(Array(list)) { o in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(o.valueText).font(.body.weight(.semibold)).monospacedDigit()
                        Text(kind == .steps ? o.day.display
                             : o.start.formatted(date: .abbreviated, time: .shortened))
                            .font(.subheadline).foregroundStyle(.secondary)
                        Text(o.sourceText).font(.caption).foregroundStyle(.secondary)
                        if let insight, o.day >= insight.from, o.day <= insight.through {
                            Label("Counted in the 7-day average", systemImage: "checkmark")
                                .font(.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                        }
                    }
                }
            } footer: {
                Text(footer)
            }
        }
        .albertList()
        .overlay {
            if list.isEmpty {
                ContentUnavailableView(kind.emptyMessage, systemImage: kind.icon,
                                       description: Text("Check what ALBERT can read in Data, Connected Sources."))
            }
        }
        .navigationTitle(kind.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var footer: String {
        switch kind {
        case .steps: return "One total per day. Where two devices counted the same stretch of time, it is counted once. Days not listed have no data, which is not the same as zero steps."
        case .workout: return "A workout recorded by two devices at the same time is shown once."
        case .weight: return "Read from Apple Health. Your own weigh-ins are listed under All weigh-ins."
        case .bodyFat, .leanMass: return "Read from Apple Health, as the scale or app wrote it. A device's estimate, not a confirmed record. Body Composition in Progress shows it beside your own entries."
        }
    }
}

// MARK: Progress

/// Activity read from Apple Health, with the range and coverage behind every
/// number and a way through to the records.
struct HealthProgressSection: View {
    @Environment(AppClock.self) private var clock
    @Binding var showing: ObservationKind?
    private var health = HealthStore.shared

    init(showing: Binding<ObservationKind?>) { _showing = showing }

    var body: some View {
        let today = LocalDay(clock.now, in: .current)
        if health.connected && !health.enabled.isEmpty {
            Section {
                if health.enabled.contains(.steps) { steps(today) }
                if health.enabled.contains(.workout) { workouts(today) }
                if health.enabled.contains(.weight) {
                    row(.weight, health.of(.weight).isEmpty ? ObservationKind.weight.emptyMessage
                        : "\(health.of(.weight).count) weights read from Apple Health", nil)
                }
            } header: {
                Text(health.usingFixture ? "From Apple Health · sample data" : "From Apple Health")
            } footer: {
                Text("Read \(health.lastImport.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "not yet"). These are records from your devices, shown as recorded.")
            }
        }
    }

    @ViewBuilder private func steps(_ today: LocalDay) -> some View {
        let list = health.of(.steps)
        if let insight = HealthInsights.steps(list, today: today) {
            row(.steps, "Average daily steps were \(insight.average.formatted()) across \(insight.daysWithData) of \(insight.daysInRange) days with data",
                "\(insight.from.shortDisplay) to \(insight.through.shortDisplay) · \(sources(list))")
        } else {
            row(.steps, list.isEmpty ? ObservationKind.steps.emptyMessage : "No step data in the last 7 days",
                stale(.steps, today))
        }
        if !list.isEmpty {
            let from = today.adding(days: -HealthStore.lookbackDays).date(hour: 0, minute: 0, in: .current) ?? clock.now
            Chart(list) { o in
                BarMark(x: .value("Day", o.start, unit: .day), y: .value("Steps", o.value))
                    .foregroundStyle(Theme.accent.opacity(0.75))
            }
            .chartXScale(domain: from...clock.now)
            .frame(height: 120)
            .padding(.vertical, 4)
            .accessibilityLabel("Daily steps, \(list.count) days with data in the last \(HealthStore.lookbackDays)")
            Text("Blank days have no data. They are not counted as zero.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func workouts(_ today: LocalDay) -> some View {
        let all = health.of(.workout)
        let week = HealthInsights.workouts(all, today: today)
        if all.isEmpty {
            row(.workout, ObservationKind.workout.emptyMessage, nil)
        } else {
            row(.workout, "You logged \(week.count) workout\(week.count == 1 ? "" : "s") in the last 7 days",
                "\(today.adding(days: -6).shortDisplay) to \(today.shortDisplay) · \(sources(all))")
        }
    }

    private func sources(_ list: [HealthRecord]) -> String {
        Set(list.flatMap { $0.sourceName.components(separatedBy: " + ") }).sorted().joined(separator: ", ")
    }

    private func stale(_ kind: ObservationKind, _ today: LocalDay) -> String? {
        guard let age = HealthInsights.daysSinceLatest(kind, in: health.of(kind), today: today),
              let last = health.of(kind).last else { return nil }
        return "Latest is \(last.day.shortDisplay), \(age) days ago"
    }

    private func row(_ kind: ObservationKind, _ text: String, _ detail: String?) -> some View {
        Button { showing = kind } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: kind.icon).foregroundStyle(Theme.accent).frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    if let detail { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Show the records")
    }
}

// MARK: Home


// MARK: Full Journey

/// What Apple Health recorded on one day, shown beside that day's dose record.
struct HealthDayObservation: View {
    let day: LocalDay
    private var health = HealthStore.shared

    init(day: LocalDay) { self.day = day }

    var body: some View {
        let list = health.on(day)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Label("Apple Health recorded", systemImage: "heart.text.square")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(list) { o in
                    Text(o.valueText).font(.subheadline)
                    Text(o.sourceName + (o.kind == .steps ? "" : " · \(o.start.formatted(date: .omitted, time: .shortened))"))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
