import AlbertCore
import SwiftData
import SwiftUI

/// Every reminder choice on one screen, in the order a person decides:
/// on or off, which entries, what the lock screen says, how it is delivered,
/// then a test. Each entry shows the actual next time it would remind.
struct ReminderSettingsView: View {
    @Environment(AppClock.self) private var clock
    @Environment(\.openURL) private var openURL
    @Query(sort: \Compound.createdAt) private var compounds: [Compound]
    @Query private var logs: [LogEvent]

    private var reminders = ReminderScheduler.shared
    @State private var explaining = false
    @State private var testResult: ReminderScheduler.TestResult?
    @State private var testing = false

    private var prefs: ReminderPrefs { reminders.prefs }

    /// Entries that can remind: a plan with a schedule, not finished.
    private var active: [(compound: Compound, plan: Plan)] {
        let today = LocalDay(clock.now, in: .current)
        return compounds.compactMap { c in
            guard let plan = c.currentPlan else { return nil }
            if case .asNeeded = plan.cadence { return nil }
            if let end = plan.end, end < today { return nil }
            return (c, plan)
        }
    }

    private var priorityName: String? {
        compounds.first { $0.id == prefs.priorityID }?.name
    }

    var body: some View {
        Form {
            Section {
                Toggle("Reminders", isOn: Binding(
                    get: { prefs.enabled },
                    set: { on in
                        if on && reminders.authorization == .notDetermined {
                            explaining = true
                        } else {
                            reminders.edit { $0.enabled = on }
                        }
                    }))
                if prefs.enabled || reminders.authorization == .denied {
                    LabeledContent("iPhone notifications", value: reminders.statusText)
                    if reminders.authorization == .denied {
                        Button("Open iOS Settings") { openSettings() }
                    }
                    if reminders.authorization == .notDetermined {
                        Button("Allow notifications") { explaining = true }
                    }
                }
            } footer: {
                if reminders.authorization == .denied && prefs.enabled {
                    Text("Notifications for ALBERT are turned off in iOS Settings, so no reminder can appear. Your schedule still shows in the app.")
                } else {
                    Text("One quiet reminder at each scheduled time. None on planned days off, while paused, or after a cycle's last day. Logging or skipping clears it.")
                }
            }

            if prefs.enabled {
                Section {
                    Picker("Remind me about", selection: Binding(get: { prefs.mode }, set: { m in reminders.edit { $0.mode = m } })) {
                        ForEach(ReminderMode.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Remind me about")
                } footer: {
                    switch prefs.mode {
                    case .priority:
                        Text(priorityName.map { "Only \($0), your priority peptide." }
                             ?? "Star the peptide that matters most from its screen in Protocols. Until then, no reminders are sent.")
                    case .all:
                        Text("Every active peptide, each on its own schedule.")
                    case .choose:
                        Text("Only the peptides switched on below.")
                    }
                }

                Section {
                    if active.isEmpty {
                        Text("No active peptides yet.").foregroundStyle(.secondary)
                    }
                    ForEach(active, id: \.compound.id) { row in
                        entryRow(row.compound, row.plan)
                    }
                    DatePicker("Time for peptides without a usual time",
                               selection: Binding(get: { date(prefs.defaultTime) },
                                                  set: { d in reminders.edit { $0.defaultTime = time(d) } }),
                               displayedComponents: .hourAndMinute)
                } header: {
                    Text("Peptides")
                } footer: {
                    Text("The star marks your priority peptide; the switch decides reminders. They are separate, so starring never turns anything else off. Set a usual time for a peptide from its plan.")
                }

                Section {
                    Picker("Lock screen", selection: Binding(get: { prefs.preview }, set: { v in reminders.edit { $0.preview = v } })) {
                        ForEach(ReminderPreview.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowSeparator(.hidden)
                    NotificationPreview(title: prefs.preview.title(for: sampleName),
                                        message: prefs.preview.body(for: sampleName))
                } header: {
                    Text("Lock screen")
                } footer: {
                    Text(prefs.preview == .private
                         ? "Exactly what appears. Nothing about what you track is shown until you open ALBERT."
                         : "Exactly what appears, with the peptide's name. Anyone who can see your lock screen can read it.")
                }

                Section {
                    Toggle("Time Sensitive", isOn: Binding(get: { prefs.timeSensitive }, set: { v in reminders.edit { $0.timeSensitive = v } }))
                } footer: {
                    Text("Off by default: reminders arrive as normal notifications and follow your Focus. Time Sensitive reminders can show during a Focus if you allow ALBERT in that Focus, and stay on the lock screen for an hour.")
                }

                Section {
                    Button {
                        Task {
                            testing = true
                            testResult = await reminders.sendTest(sampleName: sampleName)
                            testing = false
                        }
                    } label: {
                        Label(testing ? "Sending…" : "Send test reminder", systemImage: "bell.badge")
                    }
                    .disabled(testing)
                    if let testResult {
                        Text(resultText(testResult)).font(.footnote)
                            .foregroundStyle(testResult == .scheduled ? Theme.secondaryText : Theme.due)
                    }
                } footer: {
                    Text(queueText)
                }
            }
        }
        .albertList()
        .navigationTitle("Reminders")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reminders.refreshStatus() }
        .sheet(isPresented: $explaining) {
            PermissionExplainer {
                explaining = false
                Task {
                    await reminders.requestPermissionIfNeeded()
                    reminders.edit { $0.enabled = true }
                }
            } onCancel: { explaining = false }
            .presentationDetents([.fraction(0.62), .large])
        }
    }

    // MARK: Rows

    private func entryRow(_ compound: Compound, _ plan: Plan) -> some View {
        let isOn = prefs.isOn(compound.id)
        let next = ReminderPolicy.nextFire(plan, prefs: prefs, after: clock.now, windowDays: ReminderScheduler.windowDays)
        let starred = prefs.priorityID == compound.id
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(Palette.color(compound.colorIndex)).frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(compound.name).font(.body.weight(.medium))
                    if starred {
                        Image(systemName: "star.fill").font(.caption).foregroundStyle(Theme.due)
                            .accessibilityLabel("Priority peptide")
                    }
                }
                Text(detail(plan, next: next, on: isOn)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if prefs.mode == .choose {
                Toggle("Remind for \(compound.name)", isOn: Binding(
                    get: { prefs.chosen.contains(compound.id) },
                    set: { v in reminders.edit { if v { $0.chosen.insert(compound.id) } else { $0.chosen.remove(compound.id) } } }))
                    .labelsHidden()
            } else {
                Text(isOn ? "On" : "Off").font(.subheadline).foregroundStyle(isOn ? Theme.accent : .secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// "Next: Tue, Nov 24 at 7:30 AM", or why there is none.
    private func detail(_ plan: Plan, next: Date?, on: Bool) -> String {
        let usual = plan.reminder == nil ? " · default time" : ""
        guard let next else {
            let today = LocalDay(clock.now, in: plan.timeZone)
            if plan.status(on: today) == .paused { return "Paused · no reminders while paused" }
            return "Nothing scheduled in the next \(ReminderScheduler.windowDays) days"
        }
        let when = next.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
        return (on ? "Next: " : "Would remind ") + when + usual
    }

    private var sampleName: String { priorityName ?? active.first?.compound.name ?? "Your peptide" }

    private var queueText: String {
        guard reminders.canDeliver else { return "Arrives in about 5 seconds with the wording above." }
        let through = reminders.queuedThrough.map { " through \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? ""
        return "Arrives in about 5 seconds with the wording above. \(reminders.pendingCount) reminders queued\(through); ALBERT tops this up each time you open it."
    }

    private func resultText(_ r: ReminderScheduler.TestResult) -> String {
        switch r {
        case .scheduled: "Sent. It should appear in about 5 seconds, even with ALBERT open."
        case .notAllowed: "Not sent: notifications for ALBERT are off in iOS Settings."
        case .failed(let why): "Not sent: \(why)"
        }
    }

    private func openSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
    }

    private func date(_ t: ReminderTime) -> Date {
        Calendar.current.date(bySettingHour: t.hour, minute: t.minute, second: 0, of: clock.now) ?? clock.now
    }

    private func time(_ d: Date) -> ReminderTime {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return ReminderTime(hour: c.hour ?? 9, minute: c.minute ?? 0)
    }
}

/// The lock screen banner, drawn with the exact words that will be sent.
struct NotificationPreview: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.accent)
                .frame(width: 30, height: 30)
                .overlay(Text("A").font(Theme.display(.headline, weight: .bold)).foregroundStyle(Theme.onAccent))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("now").font(.caption).foregroundStyle(.secondary)
                }
                Text(message).font(.subheadline)
            }
        }
        .padding(12)
        .background(Theme.well, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview: \(title). \(message)")
    }
}

/// Says why before iOS asks, so the system prompt is never a surprise.
struct PermissionExplainer: View {
    var onContinue: () -> Void
    var onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(systemName: "bell").font(.title).foregroundStyle(Theme.accent)
            Text("Reminders at your scheduled times").font(Theme.display(.title2, weight: .bold))
            Text("ALBERT sends one reminder at each scheduled time, from this iPhone only. Nothing on planned days off, and logging clears it. By default the lock screen names nothing you track.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text("Next, iOS will ask to allow notifications.").font(.subheadline).foregroundStyle(.secondary)
            Spacer()
            Button(action: onContinue) {
                Text("Continue").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(Theme.onAccent).background(Theme.accent, in: Capsule())
            }
            .buttonStyle(.plain)
            Button("Not now", action: onCancel).frame(maxWidth: .infinity)
                .foregroundStyle(Theme.accent)
        }
        .padding(24)
    }
}

/// What a tapped reminder found when it was opened, if not still to do.
struct Landing: Identifiable {
    let id = UUID()
    let state: ReminderLanding
    let day: LocalDay
    let compound: Compound?
    let log: LogEvent?
}

/// A reminder can be stale: the dose was logged in the meantime, skipped,
/// or the plan changed. This says which, plainly, and offers the one useful
/// next step instead of a log sheet for something already settled.
struct ReminderLandingSheet: View {
    let landing: Landing
    var onEdit: (LogEvent) -> Void
    var onOpen: (Compound) -> Void
    @Environment(\.dismiss) private var dismiss

    private var name: String { landing.compound?.name ?? "This peptide" }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("From a reminder for \(landing.day.shortDisplay)").eyebrow()
            Label(headline, systemImage: icon)
                .font(Theme.display(.title2, weight: .bold))
                .foregroundStyle(.primary)
            Text(detail).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if landing.state == .logged, let log = landing.log {
                Button { onEdit(log) } label: { wide("Review or edit this entry") }.buttonStyle(.plain)
            } else if let compound = landing.compound, landing.state != .entryRemoved {
                Button { onOpen(compound) } label: { wide("Open \(compound.name)") }.buttonStyle(.plain)
            }
            Button("Done") { dismiss() }.frame(maxWidth: .infinity).foregroundStyle(Theme.accent)
        }
        .padding(24)
    }

    private var headline: String {
        switch landing.state {
        case .open: "Still to do"
        case .logged: "Already logged"
        case .skipped: "Marked as skipped"
        case .noLongerScheduled: "No longer scheduled"
        case .entryRemoved: "Peptide deleted"
        }
    }

    private var icon: String {
        switch landing.state {
        case .logged: "checkmark.circle"
        case .skipped: "forward.end"
        case .noLongerScheduled: "calendar.badge.minus"
        case .entryRemoved: "trash"
        case .open: "bell"
        }
    }

    private var detail: String {
        switch landing.state {
        case .logged:
            guard let log = landing.log else { return "\(name) for \(landing.day.shortDisplay) is already in your record." }
            return "\(name): \(log.amount.plain) \(log.unit) · \(log.site?.name ?? "site not recorded") · \(log.eventTime.formatted(date: .abbreviated, time: .shortened)). Nothing else to do."
        case .skipped:
            return "\(name) for \(landing.day.shortDisplay) was marked as skipped. To log it after all, open the peptide."
        case .noLongerScheduled:
            return "The plan for \(name) changed after this reminder was sent, and \(landing.day.shortDisplay) is no longer a scheduled day. Nothing is due for it."
        case .entryRemoved:
            return "The peptide this reminder was for has been deleted from this iPhone. Nothing is due."
        case .open:
            return ""
        }
    }

    private func wide(_ title: String) -> some View {
        Text(title).font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(Theme.onAccent).background(Theme.accent, in: Capsule())
    }
}
