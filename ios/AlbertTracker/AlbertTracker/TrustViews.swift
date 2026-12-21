import AlbertCore
import SwiftData
import SwiftUI

// Where a number came from, and what a record used to say. Every screen here
// reads the same saved records the rest of the app uses; nothing is estimated.

// MARK: Correction history

/// Every correction to one dose, newest first, each showing before → after,
/// and what the dose said when it was first recorded.
struct CorrectionHistoryView: View {
    let log: LogEvent
    @Query(sort: \LogRevision.changedAt) private var revisions: [LogRevision]

    var body: some View {
        let mine = revisions.filter { $0.logID == log.id }
        let priors = mine.map { (changedAt: $0.changedAt, values: Self.values($0)) }
        let steps = CorrectionChain.steps(current: Self.values(log), priors: priors)
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Now").eyebrow()
                    Text(Self.line(Self.values(log))).font(.body).monospacedDigit()
                }
            } footer: {
                Text("Recorded \(log.recordedAt.formatted(date: .abbreviated, time: .shortened)). Each correction keeps what this dose said just before it.")
            }

            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                Section {
                    ForEach(step.changed, id: \.self) { field in
                        LabeledContent {
                            Text("\(Self.field(field, step.before)) → \(Self.field(field, step.after))")
                                .multilineTextAlignment(.trailing).monospacedDigit()
                        } label: {
                            Text(field).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if step.changed.isEmpty {
                        Text("Saved again with the same values.").foregroundStyle(.secondary)
                    }
                } header: {
                    Text(index == steps.count - 1 && steps.count > 1 ? "First correction" : "Correction \(steps.count - index)")
                } footer: {
                    Text("Corrected \(step.changedAt.formatted(date: .abbreviated, time: .shortened))")
                }
            }

            if let original = CorrectionChain.original(priors: priors) {
                Section {
                    Text(Self.line(original)).monospacedDigit()
                } header: {
                    Text("As first recorded")
                }
            }
        }
        .albertList()
        .navigationTitle("Correction history")
        .navigationBarTitleDisplayMode(.inline)
    }

    static func values(_ r: LogRevision) -> CorrectionValues {
        CorrectionValues(amount: BackupCodec.formatAmount(r.amount), unit: r.unit, eventTime: r.eventTime, site: r.siteName)
    }

    static func values(_ l: LogEvent) -> CorrectionValues {
        CorrectionValues(amount: BackupCodec.formatAmount(l.amount), unit: l.unit, eventTime: l.eventTime, site: l.site?.name ?? "")
    }

    static func line(_ v: CorrectionValues) -> String {
        "\(v.amount) \(v.unit) · \(v.eventTime.formatted(date: .abbreviated, time: .shortened)) · \(v.site.isEmpty ? "Site not recorded" : v.site)"
    }

    static func field(_ name: String, _ v: CorrectionValues) -> String {
        switch name {
        case "Amount": "\(v.amount) \(v.unit)"
        case "Unit": v.unit
        case "When": v.eventTime.formatted(date: .abbreviated, time: .shortened)
        default: v.site.isEmpty ? "Site not recorded" : v.site
        }
    }
}

// MARK: Site history sources

/// How "Last logged 3 days ago" is worked out, with the doses behind it.
struct SiteSourcesView: View {
    @Environment(AppClock.self) private var clock
    @Query(sort: \Site.sortOrder) private var sites: [Site]
    @Query(sort: \LogEvent.eventTime, order: .reverse) private var logs: [LogEvent]

    var body: some View {
        let confirmed = logs.filter { !$0.isSkip && $0.site != nil }
        List {
            Section {
                Text("Each site shows the most recent confirmed dose recorded there, across every peptide you track. Skipped doses, doses with no site, and supplements are not counted. Days are counted on your calendar, not in 24-hour blocks.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(sites) { site in
                let here = confirmed.filter { $0.site?.id == site.id }
                Section {
                    if here.isEmpty {
                        Text("No confirmed doses recorded here.").foregroundStyle(.secondary)
                    }
                    ForEach(Array(here.prefix(5))) { log in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(log.compound?.name ?? "Entry")
                                Text("\(log.amount.plain) \(log.unit)").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(log.eventTime.formatted(date: .abbreviated, time: .shortened))
                                .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if here.count > 5 {
                        Text("and \(here.count - 5) earlier").font(.caption).foregroundStyle(.secondary)
                    }
                } header: {
                    Text(site.name)
                } footer: {
                    Text(SiteHistory.label(here.first, now: clock.now))
                }
            }
        }
        .albertList()
        .navigationTitle("How site history is counted")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Weight trend sources

/// The weigh-ins behind the 7-day average line on Home.
struct WeightSourcesView: View {
    let points: [(entry: WeightEntry, point: TrendPoint)]
    let unit: String
    @Environment(AppClock.self) private var clock

    var body: some View {
        let all = points.map(\.point)
        let windows = Trend.windows(all, now: clock.now, zone: .current)
        let summary = Trend.summary(all, now: clock.now, zone: .current)
        List {
            Section {
                Text("The 7-day average is the plain mean of your weigh-ins from the last 7 days, including today. It is compared with the 7 days before. Each average needs at least \(Trend.minimumEntries) weigh-ins. Every weigh-in counts equally; nothing is smoothed or estimated.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            window("Last 7 days", windows.recent, average: summary.recentAverage)
            window("The 7 days before", windows.previous, average: summary.previousAverage)
        }
        .albertList()
        .navigationTitle("How this is calculated")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func window(_ title: String, _ members: [TrendPoint], average: Double?) -> some View {
        Section {
            if members.isEmpty { Text("No weigh-ins in this window.").foregroundStyle(.secondary) }
            ForEach(members, id: \.self) { p in
                LabeledContent(p.date.formatted(date: .abbreviated, time: .shortened)) {
                    Text("\(p.value.formatted(.number.precision(.fractionLength(1)))) \(unit)").monospacedDigit()
                }
            }
        } header: {
            Text(title)
        } footer: {
            if let average {
                Text("Average \(average.formatted(.number.precision(.fractionLength(1)))) \(unit) from \(members.count) weigh-ins")
            } else {
                Text("Not enough weigh-ins for an average.")
            }
        }
    }
}

// MARK: Backup summary

extension BackupFile.Manifest {
    /// "81 doses · 3 corrections · 4 peptides · 12 weigh-ins …"
    var contents: String {
        var parts = ["\(doseCount) doses", "\(correctionCount) corrections", "\(entryCount) peptides", "\(weighInCount) weigh-ins"]
        if photoCount > 0 { parts.append("\(photoCount) photos") }
        if checkInCount > 0 { parts.append("\(checkInCount) check-ins") }
        if let n = attachmentCount, n > 0 { parts.append("\(n) attached files") }
        if let n = measurementCount, n > 0 { parts.append("\(n) body measurements") }
        let removed = (removalCount ?? 0) + (removedWeighInCount ?? 0) + (removedSupplementEntryCount ?? 0)
        if removed > 0 { parts.append("\(removed) removed entries") }
        if supplementItemCount > 0 { parts.append("\(supplementItemCount) supplements and medications, \(supplementEntryCount) entries") }
        return parts.joined(separator: " · ")
    }
}
