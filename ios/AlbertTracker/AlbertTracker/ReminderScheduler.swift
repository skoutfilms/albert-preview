import AlbertCore
import Foundation
import SwiftData
import UIKit
import UserNotifications

/// Keeps the OS notification queue equal to what the saved plans and the
/// reminder settings call for. The calendar in the app never depends on this:
/// with permission denied the schedule is still shown, there are simply no
/// alerts.
///
/// Horizon and replenishment: reminders are queued up to `windowDays` ahead
/// and at most `limit` at a time (iOS keeps 64 pending per app; the rest is
/// headroom for snoozes and the test reminder). The queue is topped up on
/// every launch and return to the foreground, and after any change that
/// affects it, so a person who opens ALBERT at least every few weeks never
/// runs out. If ALBERT is not opened for longer, reminders stop at the end of
/// the queued window rather than guess.
@MainActor
@Observable
final class ReminderScheduler {
    static let shared = ReminderScheduler()

    static let windowDays = 60
    static let limit = 48
    static let category = "albert.dose"
    static let snoozeAction = "albert.snooze15"
    static let snoozeMinutes = 15

    private(set) var authorization: UNAuthorizationStatus = .notDetermined
    private(set) var timeSensitiveSetting: UNNotificationSetting = .notSupported
    private(set) var pendingCount = 0
    private(set) var queuedThrough: Date?

    private static let prefsKey = "albert.reminderPrefs"
    private static let snoozeKey = "albert.reminderSnoozes"

    /// Saved choices. `nil` until loaded once from the plans (migration).
    private(set) var prefs: ReminderPrefs = ReminderScheduler.loadPrefs() ?? ReminderPrefs()
    private var hasSavedPrefs: Bool { UserDefaults.standard.data(forKey: Self.prefsKey) != nil }

    private var center: UNUserNotificationCenter { .current() }

    // MARK: Preferences

    private static func loadPrefs() -> ReminderPrefs? {
        UserDefaults.standard.data(forKey: prefsKey).flatMap { try? JSONDecoder().decode(ReminderPrefs.self, from: $0) }
    }

    /// The first time, start from the plans' own reminder times so nothing
    /// changes for anyone who already had reminders on.
    func migrateIfNeeded(plans: [Plan]) {
        guard !hasSavedPrefs else { return }
        update(ReminderPrefs.migrated(from: plans))
    }

    func update(_ new: ReminderPrefs) {
        prefs = new
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: Self.prefsKey) }
    }

    func edit(_ change: (inout ReminderPrefs) -> Void) {
        var p = prefs
        change(&p)
        update(p)
    }

    var snoozes: [String: Date] {
        get {
            (UserDefaults.standard.dictionary(forKey: Self.snoozeKey) as? [String: Double] ?? [:])
                .mapValues { Date(timeIntervalSince1970: $0) }
        }
        set {
            UserDefaults.standard.set(newValue.mapValues(\.timeIntervalSince1970), forKey: Self.snoozeKey)
        }
    }

    // MARK: Permission

    var statusText: String {
        switch authorization {
        case .authorized, .provisional, .ephemeral: return "Allowed"
        case .denied: return "Turned off in iOS Settings"
        case .notDetermined: return "Not asked yet"
        @unknown default: return "Unknown"
        }
    }

    var canDeliver: Bool {
        authorization == .authorized || authorization == .provisional || authorization == .ephemeral
    }

    func refreshStatus() async {
        let settings = await center.notificationSettings()
        authorization = settings.authorizationStatus
        timeSensitiveSetting = settings.timeSensitiveSetting
    }

    /// Asked only when the person turns reminders on, after ALBERT has said why.
    func requestPermissionIfNeeded() async {
        await refreshStatus()
        guard authorization == .notDetermined else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        await refreshStatus()
    }

    static func registerCategories() {
        let snooze = UNNotificationAction(identifier: snoozeAction, title: "Remind me in 15 minutes", options: [])
        let category = UNNotificationCategory(identifier: Self.category, actions: [snooze], intentIdentifiers: [],
                                              hiddenPreviewsBodyPlaceholder: "ALBERT reminder", options: [])
        // The evening check-in: its own off switch, right on the notification.
        let off = UNNotificationAction(identifier: EveningNotifier.turnOffAction,
                                       title: EveningCheckIn.turnOffLabel, options: [])
        let evening = UNNotificationCategory(identifier: EveningNotifier.category, actions: [off], intentIdentifiers: [],
                                             hiddenPreviewsBodyPlaceholder: "ALBERT", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category, evening])
    }

    // MARK: Content

    func content(name: String, occurrenceID: String?, preview: ReminderPreview? = nil) -> UNMutableNotificationContent {
        let style = preview ?? prefs.preview
        let content = UNMutableNotificationContent()
        content.title = style.title(for: name)
        content.body = style.body(for: name)
        content.sound = .default
        content.categoryIdentifier = Self.category
        // Normal by default. Time Sensitive only when chosen; Focus decides
        // whether it may break through.
        content.interruptionLevel = prefs.timeSensitive ? .timeSensitive : .active
        if let occurrenceID { content.userInfo = ["occurrenceID": occurrenceID] }
        return content
    }

    // MARK: Reconcile

    /// Compares the desired queue with what is pending and fixes the
    /// difference. Safe to call often: after a plan edit, a pause, a log, a
    /// skip, an Undo, a deletion, a settings change, a time zone change, or
    /// when the app reopens. Identifiers are per occurrence, so calling it
    /// again never duplicates anything.
    func sync(plans: [Plan], names: [UUID: String], confirmed: Set<String>, now: Date) async {
        await refreshStatus()
        migrateIfNeeded(plans: plans)
        let live = ReminderQueue.liveSnoozes(snoozes, confirmed: confirmed, now: now)
        snoozes = live
        let pending = Set(await center.pendingNotificationRequests().map(\.identifier))
        let desired = canDeliver
            ? ReminderQueue.desired(plans: plans, prefs: prefs, confirmed: confirmed, snoozes: live,
                                    after: now, windowDays: Self.windowDays, limit: Self.limit)
            : []
        let diff = ReminderQueue.reconcile(desired: desired, pending: pending)

        if !diff.remove.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: diff.remove)
        }
        for request in diff.add {
            let c = content(name: names[request.planID] ?? "An entry", occurrenceID: request.occurrenceID)
            let interval = max(request.fireDate.timeIntervalSince(now), 1)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: request.id, content: c, trigger: trigger))
        }

        // A reminder already on screen for something now logged or skipped is
        // cleared, so Notification Center never shows a done job as to-do.
        let delivered = await center.deliveredNotifications()
        let stale = delivered.filter {
            guard let occ = $0.request.content.userInfo["occurrenceID"] as? String else { return false }
            return confirmed.contains(occ)
        }.map(\.request.identifier)
        if !stale.isEmpty { center.removeDeliveredNotifications(withIdentifiers: stale) }

        let mine = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix(ReminderQueue.prefix) }
        pendingCount = mine.count
        queuedThrough = desired.map(\.fireDate).max()
        #if DEBUG
        debugReport(mine, now: now)
        if UserDefaults.standard.bool(forKey: "albertReminderReport") {
            let left = await center.deliveredNotifications().map {
                "delivered: \($0.request.identifier) occ=\($0.request.content.userInfo["occurrenceID"] as? String ?? "-")"
            }
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? left.joined(separator: "\n").write(to: docs.appendingPathComponent("delivered.txt"), atomically: true, encoding: .utf8)
        }
        #endif
    }

    #if DEBUG
    /// -albertReminderReport 1: writes the real pending queue to
    /// Documents/reminders.txt after each reconcile, for verification.
    private func debugReport(_ pending: [UNNotificationRequest], now: Date) {
        guard UserDefaults.standard.bool(forKey: "albertReminderReport") else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let f = DateFormatter(); f.dateFormat = "EEE yyyy-MM-dd HH:mm"
        let lines = pending.map { r -> (Date, String) in
            let fire = (r.trigger as? UNTimeIntervalNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
            let occ = r.content.userInfo["occurrenceID"] as? String ?? "-"
            return (fire, "\(f.string(from: fire)) | \(r.content.title) | \(r.content.body) | level=\(r.content.interruptionLevel.rawValue) | occ=\(occ)")
        }.sorted { $0.0 < $1.0 }.map(\.1)
        let unique = Set(pending.compactMap { $0.content.userInfo["occurrenceID"] as? String }).count
        let header = "auth=\(statusText) enabled=\(prefs.enabled) mode=\(prefs.mode.rawValue) priority=\(prefs.priorityID?.uuidString.prefix(8) ?? "none") chosen=\(prefs.chosen.count) preview=\(prefs.preview.rawValue) pending=\(pending.count) uniqueOccurrences=\(unique)"
        try? ([header] + lines).joined(separator: "\n").write(to: docs.appendingPathComponent("reminders.txt"), atomically: true, encoding: .utf8)
    }

    /// -albertFireReminder <seconds>: queues one real reminder for the first
    /// reminding entry's next occurrence, due in a few seconds, to test the
    /// lock screen and the tap.
    func debugFireSoon(plans: [Plan], names: [UUID: String], confirmed: Set<String>, now: Date) async {
        let seconds = UserDefaults.standard.integer(forKey: "albertFireReminder")
        guard seconds > 0, canDeliver else { return }
        let on = ReminderPolicy.plans(plans, prefs: prefs)
        guard let plan = on.first,
              let occ = plan.occurrences(from: LocalDay(now, in: plan.timeZone), through: LocalDay(now, in: plan.timeZone).adding(days: 14))
                .first(where: { !confirmed.contains($0.id) }) else { return }
        let c = content(name: names[plan.id] ?? "An entry", occurrenceID: occ.id)
        try? await center.add(UNNotificationRequest(identifier: "albert.debug|\(occ.id)", content: c,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)))
        UserDefaults.standard.removeObject(forKey: "albertFireReminder")
    }
    #endif

    // MARK: Snooze and test

    /// "Remind me in 15 minutes": the new reminder carries the same
    /// occurrence, and the next reconcile drops it once that occurrence is
    /// logged or skipped.
    func snooze(occurrenceID: String, from content: UNNotificationContent) async {
        let fire = Date().addingTimeInterval(TimeInterval(Self.snoozeMinutes * 60))
        var all = snoozes
        all[occurrenceID] = fire
        snoozes = all
        let copy = (content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let id = ReminderQueue.snoozeID(occurrenceID: occurrenceID, fire: fire, variant: prefs.variant)
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(Self.snoozeMinutes * 60), repeats: false)
        try? await center.add(UNNotificationRequest(identifier: id, content: copy, trigger: trigger))
    }

    enum TestResult: Equatable {
        case scheduled
        case notAllowed
        case failed(String)
    }

    /// A reminder in five seconds with the current wording, so the person
    /// sees exactly what their lock screen will show.
    func sendTest(sampleName: String) async -> TestResult {
        await refreshStatus()
        guard canDeliver else { return .notAllowed }
        let c = content(name: sampleName, occurrenceID: nil)
        c.categoryIdentifier = ""
        let request = UNNotificationRequest(identifier: "albert.test",
                                            content: c,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))
        do {
            try await center.add(request)
            return .scheduled
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    func cancelAll() {
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        snoozes = [:]
    }
}

/// Where a tapped reminder should land. Home watches this.
@MainActor
@Observable
final class ReminderRouter {
    static let shared = ReminderRouter()
    var occurrenceID: String?
    /// A tapped evening check-in opens Home.
    var showHome = false
}

/// Shows reminders while ALBERT is open, routes a tap to its occurrence, and
/// handles "Remind me in 15 minutes".
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        if content.categoryIdentifier == EveningNotifier.category {
            switch response.actionIdentifier {
            case EveningNotifier.turnOffAction: await MainActor.run { EveningNotifier.turnOff() }
            case UNNotificationDefaultActionIdentifier: await MainActor.run { ReminderRouter.shared.showHome = true }
            default: break
            }
            return
        }
        guard let occ = content.userInfo["occurrenceID"] as? String else { return }
        switch response.actionIdentifier {
        case ReminderScheduler.snoozeAction:
            await ReminderScheduler.shared.snooze(occurrenceID: occ, from: content)
        case UNNotificationDefaultActionIdentifier:
            await MainActor.run { ReminderRouter.shared.occurrenceID = occ }
        default:
            break
        }
    }
}
