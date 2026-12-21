import AlbertCore
import SwiftData
import SwiftUI

// Today's routine (supplements, vitamins, minerals, medications) as Home's
// summary counts it, and the review for an item that is also a protocol.

@MainActor
enum RoutineToday {
    /// One entry per scheduled occurrence today: logged when its occurrence
    /// has a record, pending once its time has come, otherwise later under its
    /// own label. As-needed items are never counted.
    static func entries(items: [SupplementItem], logs: [SupplementLog], skips: [SupplementSkip] = [],
                        pauses: [SupplementPause] = [], now: Date) -> [DayEntry] {
        let today = LocalDay(now, in: .current)
        let paused = SupplementPauses.paused(on: today, pauses)
        let active = items.filter { $0.archivedAt == nil && !paused.contains($0.id) }
        let logged = Set(logs.compactMap { l in LocalDay(l.takenAt, in: .current) == today ? l.occurrenceID : nil })
        let skipped = Set(skips.map(\.occurrenceID))
        let cal = Calendar.current
        let nowMinute = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        return SupplementPlanner.occurrences(items: active.map { ($0.id, $0.schedule) }, on: today).map { occ in
            if logged.contains(occ.id) { return DayEntry(.routineItem, .logged) }
            if skipped.contains(occ.id) { return DayEntry(.routineItem, .skipped) }
            // A label with no clock time and no usual part of day is due all day.
            let known = occ.slot.hour != nil || SupplementSlot.presets.map { $0.lowercased() }.contains(occ.slot.label.lowercased())
            guard known else { return DayEntry(.routineItem, .pending) }
            return DayEntry(.routineItem, DaySummary.timed(minuteOfDay: occ.slot.sortKey, label: occ.slot.label, nowMinute: nowMinute))
        }
    }
}

/// The routine on its own screen, for when it is hidden from Home.
struct RoutineTodayView: View {
    @Binding var notice: SavedNotice?
    @AppStorage(SupplementPrefs.expanded) private var expanded = false

    var body: some View {
        ScrollView {
            SupplementsSection(notice: $notice).padding(16)
        }
        .background(Theme.canvas)
        .navigationTitle("Today's routine")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { expanded = true }
    }
}

// MARK: Same name in two places

/// An active routine item with the same name as a protocol. It may be the
/// same thing entered twice, or a genuinely separate formulation: ALBERT
/// asks and never decides.
struct DuplicateMatch: Identifiable {
    let item: SupplementItem
    let compound: Compound
    var id: UUID { item.id }

    static let keptBothKey = "routine.keptBoth"

    @MainActor static func find(items: [SupplementItem], compounds: [Compound]) -> [DuplicateMatch] {
        let kept = Set(UserDefaults.standard.stringArray(forKey: keptBothKey) ?? [])
        return items.filter { $0.archivedAt == nil && !kept.contains($0.id.uuidString) }.compactMap { item in
            let name = EntryName.key(item.name)
            return compounds.first { $0.currentPlan != nil && !$0.isArchived && EntryName.key($0.name) == name }
                .map { DuplicateMatch(item: item, compound: $0) }
        }
    }
}

extension EntryName {
    /// Lowercased, single-spaced, for matching a name typed in two places.
    static func key(_ s: String) -> String {
        s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

/// On the routine card: a quiet note that a name appears twice, with a review.
struct DuplicateNotice: View {
    let match: DuplicateMatch
    @State private var reviewing = false

    var body: some View {
        Button { reviewing = true } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "square.on.square").foregroundStyle(Theme.due)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(match.item.name) is also in Protocols").font(.subheadline.weight(.semibold))
                    Text("Two separate entries with one name. Review them").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .padding(12)
            .background(Theme.dueFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $reviewing) { NavigationStack { DuplicateReview(match: match) } }
    }
}

/// Both entries side by side with their histories, and the person's choice.
struct DuplicateReview: View {
    let match: DuplicateMatch
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var logs: [LogEvent]
    @Query private var suppLogs: [SupplementLog]
    @State private var confirmArchive = false
    @State private var confirmDelete = false

    var body: some View {
        let doses = logs.filter { $0.compound?.id == match.compound.id && !$0.isSkip }.sorted { $0.eventTime > $1.eventTime }
        let entries = suppLogs.filter { $0.itemID == match.item.id }.sorted { $0.takenAt > $1.takenAt }
        Form {
            Section {
                Text("These are two separate entries. Logging one never records the other, so today one can show as logged while the other still waits. If they are the same thing, keep the protocol and archive or delete the routine item. If they are different (another form or schedule), keep both.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Section("In Protocols") {
                LabeledContent("Entry", value: match.compound.name)
                LabeledContent("Usual amount", value: "\(match.compound.usualAmount.plain) \(UnitText.display(match.compound.unit))")
                LabeledContent("Schedule", value: match.compound.currentPlan?.cadence.summary ?? "None")
                LabeledContent("Doses logged", value: "\(doses.count)")
                if let last = doses.first {
                    LabeledContent("Last", value: "\(last.eventTime.formatted(date: .abbreviated, time: .shortened))\(last.site.map { " · \($0.name)" } ?? "")")
                }
            }
            Section("In Supplements & Medications") {
                LabeledContent("Item", value: match.item.name)
                LabeledContent("Usual amount", value: match.item.amountLine.isEmpty ? "Not set" : match.item.amountLine)
                LabeledContent("Schedule", value: match.item.schedule.summary)
                LabeledContent("Entries logged", value: "\(entries.count)")
                if let last = entries.first {
                    LabeledContent("Last", value: last.takenAt.formatted(date: .abbreviated, time: .shortened))
                }
            }
            Section {
                Button("Keep it in Protocols only: archive the other") { confirmArchive = true }
                Button("Keep it in Protocols only: delete the other", role: .destructive) { confirmDelete = true }
                Button("Keep both, they're different") {
                    var kept = UserDefaults.standard.stringArray(forKey: DuplicateMatch.keptBothKey) ?? []
                    kept.append(match.item.id.uuidString)
                    UserDefaults.standard.set(kept, forKey: DuplicateMatch.keptBothKey)
                    UserDefaults.standard.set(UserDefaults.standard.integer(forKey: DuplicateMatch.keptBothKey + ".rev") + 1,
                                              forKey: DuplicateMatch.keptBothKey + ".rev")
                    dismiss()
                }
            } footer: {
                Text("Archive takes the routine item off today's list and keeps it under Manage\(entries.isEmpty ? "" : " with its \(entries.count) logged \(entries.count == 1 ? "entry" : "entries")"). Delete erases it\(entries.isEmpty ? "; nothing was logged for it" : " and its \(entries.count) \(entries.count == 1 ? "entry" : "entries") for good"). Either way, \(match.compound.name) in Protocols is not changed.")
            }
        }
        .albertList()
        .navigationTitle("Same name, two entries")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } } }
        .confirmationDialog("Delete \(match.item.name) from Supplements & Medications?", isPresented: $confirmDelete,
                            titleVisibility: .visible) {
            Button(entries.isEmpty ? "Delete it" : "Delete it and \(entries.count) \(entries.count == 1 ? "entry" : "entries")", role: .destructive) {
                SupplementRecords.delete(match.item, context: context)
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(entries.isEmpty ? "Nothing was logged for it. This can't be undone. \(match.compound.name) in Protocols is not changed."
                 : "Its logged entries are erased too and can't be put back. \(match.compound.name) in Protocols is not changed.")
        }
        .confirmationDialog("Archive \(match.item.name) in Supplements & Medications?", isPresented: $confirmArchive,
                            titleVisibility: .visible) {
            Button("Archive it, keep its history") {
                match.item.archivedAt = clock.now
                try? context.save()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(match.compound.name) in Protocols is not changed.")
        }
    }
}
