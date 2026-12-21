import AlbertCore
import SwiftData
import SwiftUI
import UserNotifications

// The evening check-in on Home. It appears only in the evening, only when
// nothing at all has been recorded today, and never while tracking is paused.
// "Not tonight" puts it away until tomorrow; Data switches it off for good.
// For a day ALBERT is not opened, the same words can arrive as a
// notification at the same time; it is cleared the moment anything is
// recorded, and has its own off switch, in Data and on the notification.

enum EveningPrefs {
    static let enabledKey = "evening.enabled"
    /// The notification, on its own switch. On by default; it is only
    /// delivered once the person has allowed notifications.
    static let notifyKey = "evening.notify"
    static let startKey = "evening.startMinute"
    /// The local day "Not tonight" was last chosen ("2026-11-29"), or empty.
    static let dismissedKey = "evening.dismissedDay"
}

/// Everything recorded for a day, of any kind, or entered that day.
enum EveningRecords {
    static func count(on today: LocalDay, logs: [LogEvent], supplementLogs: [SupplementLog], checkIns: [CheckIn],
                      details: [OutcomeDetail], weights: [WeightEntry], body: [BodyMeasurement],
                      girths: [GirthEntry], labs: [LabValue], bodyNotes: [Date] = []) -> Int {
        func isToday(_ d: Date) -> Bool { LocalDay(d, in: .current) == today }
        let key = today.description
        return logs.filter { isToday($0.eventTime) || isToday($0.recordedAt) }.count
            + supplementLogs.filter { isToday($0.takenAt) || isToday($0.recordedAt) }.count
            + checkIns.filter { $0.dayKey == key || isToday($0.updatedAt) }.count
            + details.filter { !$0.isEmpty && ($0.dayKey == key || isToday($0.updatedAt)) }.count
            + weights.filter { isToday($0.takenAt) || isToday($0.recordedAt) }.count
            + body.filter { isToday($0.takenAt) || isToday($0.recordedAt) }.count
            + girths.filter { isToday($0.takenAt) || isToday($0.recordedAt) }.count
            + labs.filter { isToday($0.recordedAt) }.count
            + bodyNotes.filter(isToday).count
    }

    /// Something is set up or recorded, so this is not a first run.
    static func inUse(compounds: [Compound], items: [SupplementItem], logs: [LogEvent],
                      weights: [WeightEntry], checkIns: [CheckIn]) -> Bool {
        compounds.contains { $0.currentPlan != nil } || items.contains { $0.archivedAt == nil }
            || !logs.isEmpty || !weights.isEmpty || !checkIns.isEmpty
    }
}

struct EveningCheckInCard: View {
    /// Set when something scheduled is still open today.
    var onShowDue: (() -> Void)?
    var onCheckIn: () -> Void
    var onWeight: () -> Void
    var onReading: () -> Void

    @Environment(AppClock.self) private var clock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(EveningPrefs.enabledKey) private var enabled = true
    @AppStorage(EveningPrefs.startKey) private var startMinute = EveningCheckIn.defaultStartMinute
    @AppStorage(EveningPrefs.dismissedKey) private var dismissed = ""
    @AppStorage(QuietTracking.sinceKey) private var quietSince = ""

    @Query private var compounds: [Compound]
    @Query private var supplementItems: [SupplementItem]
    @Query private var logs: [LogEvent]
    @Query private var supplementLogs: [SupplementLog]
    @Query private var checkIns: [CheckIn]
    @Query private var details: [OutcomeDetail]
    @Query private var weights: [WeightEntry]
    @Query private var body_: [BodyMeasurement]
    @Query private var girths: [GirthEntry]
    @Query private var water: [WaterEntry]
    @Query private var bowel: [BowelEntry]
    @Query private var areaNotes: [BodyAreaNote]
    /// When each body note was entered, so a sip of water counts as something recorded.
    @Query private var supplementSkips: [SupplementSkip]
    /// When each body note or supplement skip was entered: either counts as something recorded.
    private var bodyNoteDates: [Date] {
        water.map(\.recordedAt) + bowel.map(\.recordedAt) + areaNotes.map(\.recordedAt) + supplementSkips.map(\.recordedAt)
    }
    @Query private var labs: [LabValue]

    private func visible(at now: Date) -> Bool {
        let today = LocalDay(now, in: .current)
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let inUse = EveningRecords.inUse(compounds: compounds, items: supplementItems, logs: logs,
                                         weights: weights, checkIns: checkIns)
        let recorded = EveningRecords.count(on: today, logs: logs, supplementLogs: supplementLogs, checkIns: checkIns,
                                            details: details, weights: weights, body: body_, girths: girths, labs: labs, bodyNotes: bodyNoteDates)
        return EveningCheckIn.shows(enabled: enabled, paused: !quietSince.isEmpty, inUse: inUse,
                                    recordedToday: recorded,
                                    nowMinute: (c.hour ?? 0) * 60 + (c.minute ?? 0), startMinute: startMinute,
                                    dismissed: LocalDay(key: dismissed), today: today)
    }

    var body: some View {
        // Checked each minute, so it arrives on time and leaves at midnight.
        TimelineView(.everyMinute) { timeline in
            let now = clock.pinned ?? timeline.date
            if visible(at: now) {
                card(today: LocalDay(now, in: .current))
                    .transition(.opacity)
            }
        }
    }

    private func card(today: LocalDay) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(EveningCheckIn.eyebrow).eyebrow()
            } icon: {
                Image(systemName: "moon.stars").font(.subheadline).foregroundStyle(Theme.greetingPurple)
                    .accessibilityHidden(true)
            }
            Text(EveningCheckIn.title)
                .font(Theme.display(.title3))
                .foregroundStyle(Theme.primaryText)
                .fixedSize(horizontal: false, vertical: true)
            Text(EveningCheckIn.body)
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { actions(today) }
                VStack(alignment: .leading, spacing: 10) { actions(today) }
            }
            .padding(.top, 2)
        }
        .albertCard()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func actions(_ today: LocalDay) -> some View {
        Menu {
            if let onShowDue {
                Button { onShowDue() } label: { Label("Show what's on today", systemImage: "list.bullet") }
            }
            Button { onCheckIn() } label: { Label("Note how today went", systemImage: "square.and.pencil") }
            Button { onWeight() } label: { Label("Log weight", systemImage: "scalemass") }
            Button { onReading() } label: { Label("Add a reading", systemImage: "list.clipboard") }
        } label: {
            Text(EveningCheckIn.logLabel)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 10)
                .foregroundStyle(Theme.accent)
                .background(Theme.well, in: Capsule())
        }
        // The two choices carry the same weight: neither is the "right" one.
        Button(EveningCheckIn.dismissLabel) {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.3)) { dismissed = today.description }
        }
        .buttonStyle(QuietCapsule())
        .accessibilityHint("Puts this away until tomorrow")
    }
}

/// In Data: the switch, and when the evening starts.
struct EveningCheckInSection: View {
    @AppStorage(EveningPrefs.enabledKey) private var enabled = true
    @AppStorage(EveningPrefs.notifyKey) private var notify = true
    @AppStorage(EveningPrefs.startKey) private var startMinute = EveningCheckIn.defaultStartMinute
    private var reminders = ReminderScheduler.shared

    private var time: Binding<Date> {
        Binding(get: {
            let m = EveningCheckIn.clamped(startMinute)
            return Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        }, set: { d in
            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
            startMinute = EveningCheckIn.clamped((c.hour ?? 19) * 60 + (c.minute ?? 0))
        })
    }

    var body: some View {
        Section {
            Toggle("Evening check-in", isOn: $enabled)
            if enabled {
                DatePicker("From", selection: time, in: range, displayedComponents: .hourAndMinute)
                Toggle("Also as a notification", isOn: Binding(get: { notify }, set: { on in
                    notify = on
                    // Asked only when the person turns it on, never on its own.
                    if on { Task { await reminders.requestPermissionIfNeeded() } }
                }))
                if notify && reminders.authorization == .notDetermined {
                    Button("Allow notifications") { Task { await reminders.requestPermissionIfNeeded() } }
                } else if notify && reminders.authorization == .denied {
                    Text("Notifications are turned off for ALBERT in iOS Settings, so only the card on Home shows.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text(enabled
                 ? "A quiet card on Home in the evening when nothing has been logged that day\(notify ? ", and the same words as a silent notification at that time, so it reaches you even when ALBERT isn't open. It's cleared the moment anything is logged, and the notification has its own off switch" : ""). Never while tracking is paused; \"Not tonight\" puts it away until tomorrow."
                 : "Off. No card and no notification.")
        }
        .task { await reminders.refreshStatus() }
    }

    private var range: ClosedRange<Date> {
        let cal = Calendar.current
        func at(_ m: Int) -> Date { cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date() }
        return at(EveningCheckIn.startRange.lowerBound)...at(EveningCheckIn.startRange.upperBound)
    }
}

// MARK: Notification

/// Keeps the evening notifications queued for the next few evenings, and
/// none for tonight once anything is recorded or "Not tonight" is chosen.
enum EveningNotifier {
    static let prefix = "albert.evening|"
    static let category = "albert.evening"
    static let turnOffAction = "albert.evening.off"

    @MainActor static func sync(recordedToday: Int, inUse: Bool, now: Date) async {
        let center = UNUserNotificationCenter.current()
        let d = UserDefaults.standard
        let on = (d.object(forKey: EveningPrefs.enabledKey) as? Bool ?? true)
            && (d.object(forKey: EveningPrefs.notifyKey) as? Bool ?? true)
        let start = EveningCheckIn.clamped(d.object(forKey: EveningPrefs.startKey) as? Int ?? EveningCheckIn.defaultStartMinute)
        let today = LocalDay(now, in: .current)
        let c = Calendar.current.dateComponents([.hour, .minute], from: now)
        let settings = await center.notificationSettings()
        let allowed = [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus)
        let days = allowed ? EveningCheckIn.evenings(
            enabled: on, paused: d.string(forKey: QuietTracking.sinceKey).map { !$0.isEmpty } ?? false,
            inUse: inUse, recordedToday: recordedToday, nowMinute: (c.hour ?? 0) * 60 + (c.minute ?? 0),
            startMinute: start, dismissed: d.string(forKey: EveningPrefs.dismissedKey).flatMap { LocalDay(key: $0) },
            today: today) : []
        // One identifier per evening and start time, so a new time replaces the old.
        let wanted = Dictionary(days.compactMap { day -> (String, Date)? in
            guard let fire = day.date(hour: start / 60, minute: start % 60, in: .current), fire > now else { return nil }
            return ("\(prefix)\(day)|\(start)", fire)
        }, uniquingKeysWith: { a, _ in a })

        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        let stale = pending.filter { wanted[$0] == nil }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        for (id, fire) in wanted where !pending.contains(id) {
            let content = UNMutableNotificationContent()
            content.title = EveningCheckIn.notificationTitle
            content.body = EveningCheckIn.notificationBody
            content.categoryIdentifier = category
            // Silent: it waits on the lock screen rather than calling out.
            content.sound = nil
            content.interruptionLevel = .active
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(fire.timeIntervalSince(now), 1), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        }
        // Once anything is recorded, tonight's check-in leaves the lock screen too.
        if recordedToday > 0 || !on {
            let shown = await center.deliveredNotifications().map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            if !shown.isEmpty { center.removeDeliveredNotifications(withIdentifiers: shown) }
        }
        #if DEBUG
        // -albertFireEvening <seconds>: one real evening check-in, soon, to
        // check the lock screen, the tap and the off action.
        let soon = d.integer(forKey: "albertFireEvening")
        if soon > 0, allowed {
            let content = UNMutableNotificationContent()
            content.title = EveningCheckIn.notificationTitle
            content.body = EveningCheckIn.notificationBody
            content.categoryIdentifier = category
            content.sound = nil
            try? await center.add(UNNotificationRequest(identifier: "albert.debug.evening", content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(soon), repeats: false)))
            d.removeObject(forKey: "albertFireEvening")
        }
        if d.bool(forKey: "albertReminderReport") {
            let list = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(prefix) }.map {
                "\($0.identifier) | in \(Int((($0.trigger as? UNTimeIntervalNotificationTrigger)?.timeInterval ?? 0) / 60)) min | \($0.content.title) | \($0.content.body)"
            }.sorted()
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? (["allowed=\(allowed) on=\(on) recordedToday=\(recordedToday)"] + list).joined(separator: "\n")
                .write(to: docs.appendingPathComponent("evening.txt"), atomically: true, encoding: .utf8)
        }
        #endif
    }

    /// From the notification: switches the notification off, card untouched.
    @MainActor static func turnOff() {
        UserDefaults.standard.set(false, forKey: EveningPrefs.notifyKey)
        let center = UNUserNotificationCenter.current()
        Task {
            let ids = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }
}

/// Invisible: re-queues the evening notification whenever ALBERT opens, a
/// setting changes, or anything is recorded.
struct EveningNotificationSync: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppClock.self) private var clock
    @AppStorage(EveningPrefs.enabledKey) private var enabled = true
    @AppStorage(EveningPrefs.notifyKey) private var notify = true
    @AppStorage(EveningPrefs.startKey) private var startMinute = EveningCheckIn.defaultStartMinute
    @AppStorage(EveningPrefs.dismissedKey) private var dismissed = ""
    @AppStorage(QuietTracking.sinceKey) private var quietSince = ""
    private var reminders = ReminderScheduler.shared

    @Query private var compounds: [Compound]
    @Query private var supplementItems: [SupplementItem]
    @Query private var logs: [LogEvent]
    @Query private var supplementLogs: [SupplementLog]
    @Query private var checkIns: [CheckIn]
    @Query private var details: [OutcomeDetail]
    @Query private var weights: [WeightEntry]
    @Query private var body_: [BodyMeasurement]
    @Query private var girths: [GirthEntry]
    @Query private var water: [WaterEntry]
    @Query private var bowel: [BowelEntry]
    @Query private var areaNotes: [BodyAreaNote]
    /// When each body note was entered, so a sip of water counts as something recorded.
    @Query private var supplementSkips: [SupplementSkip]
    private var bodyNoteDates: [Date] {
        water.map(\.recordedAt) + bowel.map(\.recordedAt) + areaNotes.map(\.recordedAt) + supplementSkips.map(\.recordedAt)
    }
    @Query private var labs: [LabValue]

    private var recorded: Int {
        EveningRecords.count(on: LocalDay(clock.now, in: .current), logs: logs, supplementLogs: supplementLogs,
                             checkIns: checkIns, details: details, weights: weights, body: body_, girths: girths, labs: labs, bodyNotes: bodyNoteDates)
    }

    private var token: Int {
        var h = Hasher()
        h.combine(scenePhase); h.combine(enabled); h.combine(notify); h.combine(startMinute)
        h.combine(dismissed); h.combine(quietSince); h.combine(recorded); h.combine(reminders.authorization)
        h.combine(compounds.count); h.combine(supplementItems.count)
        return h.finalize()
    }

    var body: some View {
        Color.clear.task(id: token) {
            guard scenePhase == .active else { return }
            await EveningNotifier.sync(recordedToday: recorded,
                                       inUse: EveningRecords.inUse(compounds: compounds, items: supplementItems, logs: logs,
                                                                   weights: weights, checkIns: checkIns),
                                       now: clock.now)
        }
    }
}
