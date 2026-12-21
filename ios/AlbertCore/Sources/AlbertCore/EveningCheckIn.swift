import Foundation

// A quiet evening check-in on Home: once it is evening and nothing has been
// recorded today, one card says so and offers a way to add something. It is
// a fact and an open door, never a count, a streak or a verdict. It can be
// set aside for the night, switched off for good, and never shows while
// tracking is paused. The same words can arrive as a notification for a day
// ALBERT is not opened; that can be switched off on its own.

public enum EveningCheckIn {
    /// 7:00 PM, as minutes into the local day.
    public static let defaultStartMinute = 19 * 60
    /// The earliest and latest the person can set it to start.
    public static let startRange = (17 * 60)...(22 * 60 + 30)

    public static let eyebrow = "Evening check-in"
    public static let title = "Nothing logged yet today, and that's fine."
    public static let body = "Just checking in while it's quiet. Add something if you'd like, or leave today as it is."
    public static let logLabel = "Log something"
    public static let dismissLabel = "Not tonight"

    /// Whether the card shows right now.
    /// - Parameters:
    ///   - enabled: the person's own switch.
    ///   - paused: tracking is paused; the card never shows.
    ///   - inUse: something is set up or recorded, so this is not first run.
    ///   - recordedToday: anything recorded for today or entered today.
    ///   - dismissed: the local day "Not tonight" was last chosen.
    public static func shows(enabled: Bool, paused: Bool, inUse: Bool, recordedToday: Int,
                             nowMinute: Int, startMinute: Int = defaultStartMinute,
                             dismissed: LocalDay?, today: LocalDay) -> Bool {
        guard enabled, !paused, inUse, recordedToday == 0 else { return false }
        guard nowMinute >= clamped(startMinute) else { return false }
        return dismissed != today
    }

    // MARK: Notification

    /// The same check-in on the lock screen, for a day the app is not opened.
    /// No compound names and no health details, so it is safe on any lock screen.
    public static let notificationTitle = "Evening check-in"
    public static let notificationBody = "Nothing logged yet today, and that's fine. Add something if you'd like."
    public static let turnOffLabel = "Turn off evening check-ins"
    /// Days queued ahead. If ALBERT is not opened for longer, it goes quiet
    /// on its own rather than keep asking.
    public static let notificationDays = 3

    /// The evenings to queue a notification for, earliest first. Today only
    /// while its time is still ahead, nothing is recorded and "Not tonight"
    /// was not chosen; the days after are queued now and cleared or kept each
    /// time ALBERT opens or anything is recorded.
    public static func evenings(enabled: Bool, paused: Bool, inUse: Bool, recordedToday: Int,
                                nowMinute: Int, startMinute: Int = defaultStartMinute,
                                dismissed: LocalDay?, today: LocalDay, days: Int = notificationDays) -> [LocalDay] {
        guard enabled, !paused, inUse, days > 0 else { return [] }
        var out: [LocalDay] = []
        if recordedToday == 0, dismissed != today, nowMinute < clamped(startMinute) { out.append(today) }
        for n in 1..<days { out.append(today.adding(days: n)) }
        return out
    }

    public static func clamped(_ minute: Int) -> Int {
        min(max(minute, startRange.lowerBound), startRange.upperBound)
    }
}
