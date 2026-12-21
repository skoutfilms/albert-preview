import AlbertCore
import SwiftData
import SwiftUI

/// What the log sheet is for: a new entry, or a correction to a saved one.
struct LogTarget: Identifiable {
    let id = UUID()
    let compound: Compound
    /// The scheduled occurrence the user tapped, if any.
    var occurrenceID: String?
    var editing: LogEvent?
    /// When logging a dose scheduled on an earlier day, the time to open on.
    var defaultTime: Date? = nil
    /// Set when opened from a reminder: the day it was for, shown at the top.
    var scheduledDay: LocalDay? = nil
    /// Set when opened from a spoken draft (Ask ALBERT): what was heard,
    /// shown in the sheet for the person to check. Only what was said is
    /// prefilled; the rest starts from the entry's usual values.
    var prefillAmount: Decimal? = nil
    var prefillUnit: String? = nil
    var prefillSiteName: String? = nil
}

extension LogEvent {
    /// The values a correction can change, for Undo.
    var snapshot: LogSnapshot {
        LogSnapshot(amount: BackupCodec.formatAmount(amount), unit: unit, eventTime: eventTime,
                    siteID: site?.id, occurrenceID: occurrenceID, isSkip: isSkip)
    }
}

/// Confirm or correct one entry: amount, unit, the actual date and time, and
/// an optional site. The time can be any past moment; the entry then confirms
/// the day it actually happened. One save makes one record.
struct LogEntrySheet: View {
    let target: LogTarget
    /// Called only after the change is saved. `before` is the record as it
    /// was, or nil when the save created it.
    var onSaved: ((LogEvent, LogSnapshot?) -> Void)? = nil
    /// Offered only when logging a scheduled occurrence.
    var onSkip: (() -> Void)? = nil
    /// Given, removing happens at once and the screen shows a receipt with
    /// Put back, because removal is reversible. Without it, the sheet asks first.
    var onRemoved: ((SavedNotice) -> Void)? = nil

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query(sort: \Site.sortOrder) private var sites: [Site]
    @Query private var logs: [LogEvent]
    @Query private var vials: [Vial]

    @State private var amountText = ""
    @State private var unit = "mg"
    @State private var eventTime = Date()
    @State private var siteID: UUID?
    @State private var loaded = false
    /// Set on the first Save so a second tap cannot make a second record.
    @State private var finished = false
    @State private var saveFailed = false
    @State private var confirmRemove = false

    var body: some View {
        // While editing, show site history as it would be without this entry,
        // so the entry's own site does not report itself.
        let others = logs.filter { $0.id != target.editing?.id }
        let latest = SiteHistory.latest(in: others)

        NavigationStack {
            Form {
                Section { header.listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)) }
                Section {
                    HStack(spacing: 12) {
                        Text("Amount")
                        Spacer()
                        TextField("Amount", text: $amountText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.body.monospacedDigit())
                            .frame(maxWidth: 110)
                            .accessibilityLabel("Amount")
                        // The unit rarely changes, so it sits beside the number.
                        Menu {
                            Picker("Unit", selection: $unit) {
                                ForEach(Units.all, id: \.self) { Text($0) }
                            }
                        } label: {
                            HStack(spacing: 2) {
                                Text(unit)
                                Image(systemName: "chevron.up.chevron.down").font(.caption2)
                            }
                            .foregroundStyle(Theme.accent)
                        }
                        .accessibilityLabel("Unit, \(unit)")
                    }
                    DatePicker("When", selection: $eventTime, in: ...max(clock.now, eventTime))
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let vial = VialStatus.current(target.compound.id, vials), let amount = parsedAmount,
                           let line = VialMath.drawLine(amount, unit: unit, vial.strength) {
                            Label(line, systemImage: "testtube.2")
                                .labelStyle(.titleAndIcon)
                                .accessibilityLabel(line)
                        }
                        if Backdating.isBackdated(eventTime: eventTime, recordedAt: clock.now, zone: .current) {
                            Text("Saved for \(eventTime.formatted(date: .abbreviated, time: .shortened)), marked as entered later.")
                        }
                    }
                }

                let parts = target.editing?.components ?? target.compound.components
                if !parts.isEmpty {
                    Section {
                        ForEach(parts) { part in
                            LabeledContent(part.name, value: "\(part.amount) \(part.unit)")
                        }
                    } header: {
                        Text("Contains")
                    } footer: {
                        Text("Saved as one entry at one site.")
                    }
                }

                Section {
                    SiteGrid(sites: sites, latest: latest, selection: $siteID, now: clock.now,
                             lastForThis: lastHere(in: others)?.site?.id)
                        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
                } header: {
                    Text("Site")
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        if let last = lastHere(in: others) {
                            Text("Last time for \(target.compound.name): \(last.site?.name ?? "") · \(SiteHistory.ago(last.eventTime, now: clock.now)).")
                        }
                        Text("Days since each site was last used, across everything you track; the dot is the peptide that used it, in its week-grid colour. Optional.")
                        NavigationLink("How is this counted?") { SiteSourcesView() }
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.accent)
                    }
                }

                if let editing = target.editing {
                    Section {
                        Button(onRemoved == nil ? "Remove from record…" : "Remove from record", role: .destructive) {
                            if let onRemoved {
                                if let n = Receipts.removed(editing, context: context, now: clock.now) {
                                    dismiss()
                                    onRemoved(n)
                                }
                            } else {
                                confirmRemove = true
                            }
                        }
                    } footer: {
                        Text("Recorded \(editing.recordedAt.formatted(date: .abbreviated, time: .shortened)). A removed dose is kept in Data › Removed entries and can be put back.")
                    }
                    .confirmationDialog("Remove this dose from your record?", isPresented: $confirmRemove, titleVisibility: .visible) {
                        Button("Remove from record", role: .destructive) {
                            if (try? RecordTrail.remove(editing, context: context, now: clock.now)) != nil { dismiss() }
                        }
                        Button("Keep it", role: .cancel) {}
                    } message: {
                        Text("It leaves your record and your counts, and is kept exactly as it is in Data › Removed entries, where you can put it back. Record activity notes when it was removed.")
                    }
                }
            }
            .albertList()
            .listSectionSpacing(14)
            .contentMargins(.top, 4, for: .scrollContent)
            .navigationTitle(target.editing == nil ? "Log" : "Edit entry")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            // One clear action, in reach of the thumb, above the keyboard.
            .safeAreaInset(edge: .bottom) { actionBar }
            .onAppear(perform: load)
            .alert("Not saved", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("ALBERT could not save this entry, so nothing was changed. Try again.")
            }
        }
    }

    /// Name and where this dose sits in the plan, so the sheet confirms the
    /// right thing before anything is saved.
    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(target.compound.name)
                .font(Theme.display(.title2, weight: .bold))
                .foregroundStyle(.primary)
            if let day = target.scheduledDay {
                Text("Scheduled \(day.shortDisplay) · \(day.relative(to: LocalDay(clock.now, in: .current)))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            // Where the scheduled day sat in the plan in force then; today's
            // position when logging today.
            if let current = target.compound.currentPlan {
                let day = target.scheduledDay ?? LocalDay(clock.now, in: current.timeZone)
                let plan = target.compound.history?.plan(on: day) ?? current
                Text([plan.cadence.summary, plan.position(on: day)?.label].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private var actionBar: some View {
        VStack(spacing: 6) {
            Button { save() } label: {
                Text(primaryTitle)
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .foregroundStyle(Theme.onLogBlue)
                    .background(Theme.logBlue.opacity(parsedAmount == nil ? 0.4 : 1), in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(parsedAmount == nil)
            if target.editing == nil, target.occurrenceID != nil, let onSkip {
                Button(target.defaultTime == nil && target.scheduledDay == nil ? "Skip today instead" : "Mark as skipped instead") {
                    onSkip()
                    dismiss()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(minHeight: 36)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
        .padding(.bottom, 6)
        .background(.bar)
    }

    /// "Log 2 mg now", "Log 2 mg at 8:00 AM", or "Save changes".
    private var primaryTitle: String {
        if target.editing != nil { return "Save changes" }
        let amount = parsedAmount.map { "\($0.plain) \(unit)" } ?? ""
        let when: String
        if abs(eventTime.timeIntervalSince(clock.now)) < 120 {
            when = "now"
        } else if Calendar.current.isDate(eventTime, inSameDayAs: clock.now) {
            when = "at \(eventTime.formatted(date: .omitted, time: .shortened))"
        } else {
            when = "for \(eventTime.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))"
        }
        return ["Log", amount, when].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// This entry's own most recent site, as a fact for choosing the next one.
    private func lastHere(in logs: [LogEvent]) -> LogEvent? {
        logs.filter { !$0.isSkip && $0.site != nil && $0.compound?.id == target.compound.id }
            .max { $0.eventTime < $1.eventTime }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let editing = target.editing {
            amountText = editing.amount.plain
            unit = editing.unit
            eventTime = editing.eventTime
            siteID = editing.site?.id
        } else {
            amountText = target.compound.usualAmount.plain
            unit = target.compound.unit
            eventTime = target.defaultTime ?? clock.now
            // A past scheduled dose starts from the amount planned for that
            // day, so a dose from before a step-up isn't prefilled with the
            // new amount. Plans saved before amounts were versioned fall
            // back to the current amount.
            if let day = target.scheduledDay ?? target.defaultTime.map({ LocalDay($0, in: .current) }),
               let planned = target.compound.history?.plan(on: day), let amount = planned.usualAmount {
                amountText = amount.plain
                unit = planned.unit ?? unit
            }
            // A spoken draft: what was heard overrides the usual values.
            if let a = target.prefillAmount { amountText = a.plain }
            if let u = target.prefillUnit { unit = u }
            if let s = target.prefillSiteName {
                siteID = sites.first { $0.name.caseInsensitiveCompare(s) == .orderedSame }?.id
            }
        }
    }

    private var parsedAmount: Decimal? {
        let d = try? Decimal(amountText, format: .number)
        return (d ?? 0) > 0 ? d : nil
    }

    /// Saves, and only then reports back. If the save fails, every pending
    /// change is rolled back and the sheet stays open.
    private func finish(_ event: LogEvent, before: LogSnapshot?) {
        do {
            try context.save()
        } catch {
            context.rollback()
            finished = false
            saveFailed = true
            return
        }
        onSaved?(event, before)
        dismiss()
    }

    /// Changes an existing record through the shared correction path.
    private func correct(_ event: LogEvent, amount: Decimal, site: Site?, occurrenceID: String?) {
        guard let before = Receipts.correct(event, amount: amount, unit: unit, eventTime: eventTime,
                                            site: site, occurrenceID: occurrenceID, context: context) else {
            // Nothing changed: no correction note, no receipt.
            dismiss()
            return
        }
        finish(event, before: before)
    }

    private func save() {
        guard !finished, let amount = parsedAmount else { return }
        finished = true
        let site = sites.first { $0.id == siteID }
        // The plan in force when the entry happened, not necessarily today's.
        // Started from a scheduled dose and taken a day late or early, it
        // still answers that dose (see PlanHistory.occurrenceID).
        let history = target.compound.history

        if let editing = target.editing {
            let taken = Set(logs.filter { $0.id != editing.id }.compactMap(\.occurrenceID))
            // A corrected time may belong to a different scheduled day.
            correct(editing, amount: amount, site: site,
                    occurrenceID: history?.occurrenceID(forEventAt: eventTime, intended: editing.occurrenceID, taken: taken))
            return
        }

        // Idempotent: confirming the tapped occurrence a second time updates
        // the existing record instead of adding one.
        let resolved = history?.occurrenceID(forEventAt: eventTime, intended: target.occurrenceID)
        if let resolved, resolved == target.occurrenceID,
           let existing = logs.first(where: { $0.occurrenceID == resolved }) {
            existing.components = target.compound.components
            correct(existing, amount: amount, site: site, occurrenceID: resolved)
            return
        }

        let taken = Set(logs.compactMap(\.occurrenceID))
        let event = LogEvent(occurrenceID: history?.occurrenceID(forEventAt: eventTime, intended: target.occurrenceID,
                                                                 taken: taken),
                             amount: amount, unit: unit, eventTime: eventTime,
                             zoneID: TimeZone.current.identifier, recordedAt: Date())
        context.insert(event)
        event.compound = target.compound
        event.site = site
        event.components = target.compound.components
        finish(event, before: nil)
    }
}

/// Every site at once, two columns, each with days since it was last used.
/// Ordered as the person set them up; ALBERT never picks one for them.
struct SiteGrid: View {
    let sites: [Site]
    let latest: [UUID: LogEvent]
    @Binding var selection: UUID?
    let now: Date
    /// The site this entry used last time, marked as a fact, not a suggestion.
    var lastForThis: UUID? = nil
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(sites) { site in
                chip(site.id, title: site.name,
                     detail: (latest[site.id].map { SiteHistory.ago($0.eventTime, now: now).capitalizedFirst } ?? "Not used yet")
                        + (site.id == lastForThis ? " · last time" : ""),
                     by: latest[site.id]?.compound)
            }
            chip(nil, title: "No site", detail: "Not recorded", by: nil)
        }
    }

    /// `by`: the entry that used this site last, shown as its colour, the
    /// same colour it has in the week grid, so stack-wide history is legible.
    private func chip(_ id: UUID?, title: String, detail: String, by: Compound?) -> some View {
        let on = selection == id && id != nil
        let quietOn = selection == nil && id == nil
        return Button { selection = id } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                    .foregroundStyle(on ? Theme.onAccent : .primary)
                    .lineLimit(1).minimumScaleFactor(0.85)
                HStack(spacing: 5) {
                    if let by {
                        Circle().fill(Palette.color(by.colorIndex)).frame(width: 7, height: 7)
                            .overlay(Circle().strokeBorder(on ? Theme.onAccent.opacity(0.8) : .clear, lineWidth: 1))
                    }
                    Text(detail).font(.caption).monospacedDigit()
                        .foregroundStyle(on ? Theme.onAccent.opacity(0.85) : .secondary)
                        .lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(on ? Theme.accent : Theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                // Choosing no site is allowed, never the loud default.
                if quietOn {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(detail + (by.map { ", \($0.name)" } ?? ""))
        .accessibilityAddTraits(on || quietOn ? .isSelected : [])
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
