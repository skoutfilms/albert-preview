import Foundation

// The Home greeting: an editorial library, the person's choice, and a pure
// resolver that turns both into one line for a given moment. No network, no
// generation; the same inputs always give the same line.

/// A family of greeting lines the person can pick from or rotate through.
public enum GreetingStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case hype, confident, supportive, calm, minimal, drill
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .hype: "Hype"
        case .confident: "Confident"
        case .supportive: "Supportive"
        case .calm: "Calm"
        case .minimal: "Minimal"
        case .drill: "Drill Sergeant"
        }
    }
}

/// One line in the library. `id` is stable forever, so fixing punctuation in
/// a later release never resets someone's choice.
public struct GreetingLine: Identifiable, Equatable, Sendable {
    public let id: String
    public let style: GreetingStyle
    public let template: String
    /// False for lines that can read as a dosing instruction, a timing
    /// judgment, streak pressure, or a verdict on the record ("Consistency
    /// looks good") that the record itself may not support. They stay pickable on purpose, but daily
    /// rotation never chooses them on the person's behalf.
    public let rotates: Bool
}

public enum GreetingLibrary {
    public static let lines: [GreetingLine] = [
        // Hype (opt-in)
        .init(id: "hype.lfg", style: .hype, template: "LFG, {name}!", rotates: true),
        .init(id: "hype.letsgo", style: .hype, template: "Let’s go, {name}!", rotates: true),
        .init(id: "hype.getafterit", style: .hype, template: "Time to get after it, {name}.", rotates: true),
        .init(id: "hype.lockedin", style: .hype, template: "Locked in, {name}.", rotates: true),
        .init(id: "hype.showup", style: .hype, template: "Show up today, {name}.", rotates: true),
        .init(id: "hype.makeitcount", style: .hype, template: "Make it count, {name}.", rotates: true),
        .init(id: "hype.nodaysoff", style: .hype, template: "No days off energy, {name}.", rotates: false),
        .init(id: "hype.builtdifferent", style: .hype, template: "Built different, {name}.", rotates: true),
        // Confident
        .init(id: "confident.hey", style: .confident, template: "Hey, {name}.", rotates: true),
        .init(id: "confident.whatsup", style: .confident, template: "What’s up, {name}?", rotates: true),
        .init(id: "confident.ready", style: .confident, template: "Ready when you are, {name}.", rotates: true),
        .init(id: "confident.backatit", style: .confident, template: "Back at it, {name}.", rotates: true),
        .init(id: "confident.goodtosee", style: .confident, template: "Good to see you, {name}.", rotates: true),
        .init(id: "confident.yourehere", style: .confident, template: "You’re here. Let’s go.", rotates: true),
        .init(id: "confident.anotherday", style: .confident, template: "Another day, another protocol, {name}.", rotates: false),
        // Supportive
        .init(id: "supportive.believe", style: .supportive, template: "I believe in you, {name}.", rotates: true),
        .init(id: "supportive.gotthis", style: .supportive, template: "You’ve got this, {name}.", rotates: true),
        .init(id: "supportive.yourday", style: .supportive, template: "Today is your day, {name}.", rotates: true),
        .init(id: "supportive.process", style: .supportive, template: "Trust the process, {name}.", rotates: true),
        .init(id: "supportive.onedose", style: .supportive, template: "One dose at a time, {name}.", rotates: false),
        // Calm
        .init(id: "calm.welcome", style: .calm, template: "Welcome back, {name}.", rotates: true),
        // Lines that passed a verdict on the record ("Progress looks good",
        // "Consistency looks good", "Right on time", "Steady as always", "Keep
        // stacking wins") or named a streak were removed on 23 November 2026
        // (docs/pil-guardrails.md). A person who had chosen one sees "Hey, {name}."
        .init(id: "calm.today", style: .calm, template: "Here’s today, {name}.", rotates: true),
        .init(id: "calm.stackwaiting", style: .calm, template: "Your stack is waiting, {name}.", rotates: false),
        // Minimal
        .init(id: "minimal.name", style: .minimal, template: "{name}.", rotates: true),
        .init(id: "minimal.ready", style: .minimal, template: "Ready, {name}?", rotates: true),
        // Drill Sergeant (opt-in). Energy, never shame.
        .init(id: "drill.eyesup", style: .drill, template: "Eyes up, {name}.", rotates: true),
        .init(id: "drill.soundoff", style: .drill, template: "Sound off, {name}!", rotates: true),
        .init(id: "drill.focus", style: .drill, template: "Bring the focus, {name}.", rotates: true),
        .init(id: "drill.onyourfeet", style: .drill, template: "On your feet, {name}!", rotates: true),
    ]

    public static func line(_ id: String) -> GreetingLine? { lines.first { $0.id == id } }
    public static func lines(_ style: GreetingStyle) -> [GreetingLine] { lines.filter { $0.style == style } }
    public static func rotation(_ style: GreetingStyle) -> [GreetingLine] { lines(style).filter(\.rotates) }
}

/// What the person chose for their greeting.
public enum GreetingMode: Codable, Equatable, Sendable {
    /// The greeting ALBERT had before this feature: "Hey, {name}", or a
    /// time-of-day line when no name is set. Existing installs keep it.
    case classic
    /// One library line, every time.
    case fixed(String)
    /// The person's own words, exactly as typed, with {name} filled in.
    case custom(String)
    /// One line from a style each local day.
    case rotate(GreetingStyle)
    /// Changes with the time of day; choosing it allows that.
    case timeOfDay
    case hidden
}

/// A choice that applies only to one local day, then lapses on its own.
public struct GreetingOverride: Codable, Equatable, Sendable {
    public var mode: GreetingMode
    public var day: LocalDay
    public init(mode: GreetingMode, day: LocalDay) { self.mode = mode; self.day = day }
}

/// Everything stored for this feature.
public struct GreetingPrefs: Codable, Equatable, Sendable {
    /// The everyday choice.
    public var standing: GreetingMode
    /// "Just for today", if any.
    public var today: GreetingOverride?
    /// "Adapt to my day": a recent log or something still on today's plan
    /// briefly takes over the headline. Off unless the person turns it on.
    public var adapt: Bool

    public init(standing: GreetingMode = .classic, today: GreetingOverride? = nil, adapt: Bool = false) {
        self.standing = standing; self.today = today; self.adapt = adapt
    }

    enum CodingKeys: String, CodingKey { case standing, today, adapt }

    /// Preferences saved before `adapt` existed read as off.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        standing = try c.decodeIfPresent(GreetingMode.self, forKey: .standing) ?? .classic
        today = try c.decodeIfPresent(GreetingOverride.self, forKey: .today)
        adapt = try c.decodeIfPresent(Bool.self, forKey: .adapt) ?? false
    }

    /// The choice in force on `day`: today's override if it is for that day,
    /// otherwise the everyday choice. An override from an earlier day is ignored.
    public func mode(on day: LocalDay) -> GreetingMode {
        if let today, today.day == day { return today.mode }
        return standing
    }

    /// Saved every day from now on. Clears any "just for today" so the new
    /// everyday choice shows at once.
    public mutating func keep(_ mode: GreetingMode) {
        standing = mode
        today = nil
    }

    /// Used until the end of `day`; the everyday choice is untouched.
    public mutating func justForToday(_ mode: GreetingMode, day: LocalDay) {
        today = GreetingOverride(mode: mode, day: day)
    }
}

/// What the day looks like, for "Adapt to my day". Counts come from the
/// schedule engine and saved records; nothing is inferred.
public struct GreetingContext: Equatable, Sendable {
    /// A dose actually happened in the last two hours (by when it happened).
    public var loggedRecently: Bool
    /// Scheduled entries still to log today, including recent unlogged days.
    public var remaining: Int
    public init(loggedRecently: Bool = false, remaining: Int = 0) {
        self.loggedRecently = loggedRecently; self.remaining = remaining
    }
}

public enum Greeting {
    /// The line for this moment, or nil when the greeting is hidden.
    ///
    /// Order: Hidden → today's explicit choice → (if Adapt is on) a recent
    /// log → something still on today's plan → the everyday choice, which may
    /// itself be Time of day or a daily rotation.
    public static func resolve(_ prefs: GreetingPrefs, name: String, now: Date, zone: TimeZone,
                               context: GreetingContext? = nil) -> String? {
        let day = LocalDay(now, in: zone)
        let mode = prefs.mode(on: day)
        if mode == .hidden { return nil }
        let isOverride = prefs.today?.day == day
        if prefs.adapt, !isOverride, let context, let template = adaptive(context) {
            return fill(template, name: name)
        }
        return text(for: mode, name: name, day: day, hour: hour(now, zone))
    }

    /// Short, factual and never an instruction: it reports what is recorded
    /// and what the plan says, not how anyone feels.
    public static func adaptive(_ c: GreetingContext) -> String? {
        if c.loggedRecently {
            return c.remaining == 0 ? "All set for today, {name}." : "One down, {name}."
        }
        switch c.remaining {
        case 0: return nil
        case 1: return "One on today’s plan, {name}."
        default: return "\(c.remaining) on today’s plan, {name}."
        }
    }

    /// The line a mode gives on a given day and hour. Used for previews too,
    /// so previewing never changes what Home shows.
    public static func text(for mode: GreetingMode, name: String, day: LocalDay, hour: Int) -> String? {
        switch mode {
        case .hidden:
            return nil
        case .classic:
            let trimmed = clean(name)
            if !trimmed.isEmpty { return "Hey, \(trimmed)" }
            return switch hour {
            case 5..<12: "Good morning"
            case 12..<17: "Good afternoon"
            default: "Good evening"
            }
        case .fixed(let id):
            // A line removed from a future library falls back gently.
            return fill(GreetingLibrary.line(id)?.template ?? "Hey, {name}.", name: name)
        case .custom(let template):
            // An empty custom line falls back rather than leaving a blank headline.
            guard !template.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return fill("Hey, {name}.", name: name)
            }
            return fill(template, name: name)
        case .rotate(let style):
            guard let line = rotationLine(style, day: day) else { return fill("Hey, {name}.", name: name) }
            return fill(line.template, name: name)
        case .timeOfDay:
            return fill(timeOfDayTemplate(hour: hour), name: name)
        }
    }

    /// Morning 5:00–11:59, afternoon 12:00–17:59, evening 18:00–4:59.
    public static func timeOfDayTemplate(hour: Int) -> String {
        switch hour {
        case 5..<12: "Good morning, {name}"
        case 12..<18: "Hey, {name}"
        default: "Evening, {name}"
        }
    }

    // MARK: Daily rotation

    /// The line for `day`. Lines are dealt in a shuffled order that uses every
    /// line once before any repeats, and a new round never starts with the
    /// line that ended the last one. Pure: stable across launches and screens.
    public static func rotationLine(_ style: GreetingStyle, day: LocalDay) -> GreetingLine? {
        let pool = GreetingLibrary.rotation(style)
        guard !pool.isEmpty else { return nil }
        let n = pool.count
        let index = day.dayNumber
        // Two lines simply alternate: every line before a repeat, never yesterday's.
        if n == 2 { return pool[Int(UInt64(bitPattern: Int64(index)) % 2)] }
        let round = floorDiv(index, n)
        let position = index - round * n
        return pool[order(style, round: round, count: n)[position]]
    }

    /// The order for one round, adjusted so it does not open with the line
    /// the previous round closed on.
    static func order(_ style: GreetingStyle, round: Int, count n: Int) -> [Int] {
        var current = shuffled(style, round: round, count: n)
        guard n > 1 else { return current }
        let previousLast = shuffled(style, round: round - 1, count: n).last
        if current.first == previousLast { current.swapAt(0, 1) }
        return current
    }

    static func shuffled(_ style: GreetingStyle, round: Int, count n: Int) -> [Int] {
        var rng = SplitMix(seed: stableHash(style.rawValue) &+ UInt64(bitPattern: Int64(round)) &* 0x9E37_79B9_7F4A_7C15)
        var a = Array(0..<n)
        if n > 1 {
            for i in stride(from: n - 1, to: 0, by: -1) {
                let j = Int(rng.next() % UInt64(i + 1))
                a.swapAt(i, j)
            }
        }
        return a
    }

    // MARK: Names

    /// Fills {name}. With no name, the token and the comma or space that
    /// joins it go, so "Ready, {name}?" reads "Ready?" and a line that was
    /// only the name becomes "Hey" with its own punctuation.
    public static func fill(_ template: String, name: String) -> String {
        let trimmed = clean(name)
        if !trimmed.isEmpty { return template.replacingOccurrences(of: "{name}", with: trimmed) }
        guard template.contains("{name}") else { return template }

        let startsWithToken = template.trimmingCharacters(in: .whitespaces).hasPrefix("{name}")
        var s = template
        for pattern in [", {name}", " ,{name}", " {name}", "{name}, ", "{name} ", "{name}"] {
            s = s.replacingOccurrences(of: pattern, with: "")
        }
        s = s.trimmingCharacters(in: .whitespaces)
        if s.isEmpty || s.allSatisfy({ $0.isPunctuation || $0.isWhitespace }) {
            return "Hey" + s
        }
        if startsWithToken, let first = s.first, first.isLowercase {
            s = first.uppercased() + s.dropFirst()
        }
        return s
    }

    static func clean(_ name: String) -> String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func hour(_ date: Date, _ zone: TimeZone) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar.component(.hour, from: date)
    }

    static func floorDiv(_ a: Int, _ b: Int) -> Int { a >= 0 ? a / b : -((-a + b - 1) / b) }

    /// FNV-1a, so seeds do not change between launches the way `hashValue` does.
    static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01B3 }
        return h
    }

    struct SplitMix {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}

// MARK: Today status

/// Short, factual status for the Today card. It reports what is recorded;
/// it never guesses how someone feels or whether anything is working.
public enum TodayStatus {
    /// Home's one sentence: where the person stands today, in the fewest
    /// words. Earlier unlogged days never set the tone of today; they are
    /// mentioned in the line under it, as a fact.
    public static func headline(due: Int, logged: Int, skipped: Int) -> String {
        let handled = logged + skipped
        if due > 0 { return "\(spelled(due).capitalizedFirst) \(handled > 0 ? "left" : "due") today." }
        if handled > 0 { return "All done for today." }
        return "Nothing due today."
    }

    /// The facts under the headline, without repeating it: "2 logged ·
    /// 1 day off · 1 earlier day not logged". Empty when there is nothing to add.
    public static func detail(logged: Int, skipped: Int, dayOff: Int, earlierNotLogged: Int) -> String {
        var parts: [String] = []
        if logged > 0 { parts.append("\(logged) logged") }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if dayOff > 0 { parts.append("\(dayOff) on a day off") }
        if earlierNotLogged > 0 {
            parts.append("\(earlierNotLogged) earlier \(earlierNotLogged == 1 ? "day" : "days") not logged")
        }
        return parts.joined(separator: " · ")
    }

    static func spelled(_ n: Int) -> String {
        let words = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
        return n < words.count ? words[n] : "\(n)"
    }

    public static func summary(due: Int, notLogged: Int, logged: Int, skipped: Int, dayOff: Int) -> String {
        var parts: [String] = []
        // Handled first, then what is left, in one vocabulary: "due" until
        // something is handled, then "to go". Never a score.
        if logged > 0 { parts.append("\(logged) logged") }
        if due > 0 { parts.append(logged + skipped > 0 ? "\(due) to go" : "\(due) due") }
        if notLogged > 0 { parts.append("\(notLogged) not logged") }
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if dayOff > 0 { parts.append("\(dayOff) day off") }
        return parts.joined(separator: " · ")
    }

    /// "Just now" or "25 min ago" for a dose that actually happened in the
    /// last two hours, judged by when it happened, not when it was entered,
    /// so a backdated entry saved now never looks just taken.
    public static func recently(happened: Date, now: Date) -> String? {
        let seconds = now.timeIntervalSince(happened)
        guard seconds >= 0, seconds <= 2 * 3600 else { return nil }
        let minutes = Int(seconds / 60)
        if minutes < 1 { return "just now" }
        if minutes < 60 { return "\(minutes) min ago" }
        let rest = minutes % 60
        return rest == 0 ? "1 hr ago" : (minutes >= 120 ? "2 hr ago" : "1 hr \(rest) min ago")
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
