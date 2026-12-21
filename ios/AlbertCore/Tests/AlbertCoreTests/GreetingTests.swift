import Foundation
import Testing
@testable import AlbertCore

// All names here are fictional.

private let zone = TimeZone(identifier: "America/New_York")!
private func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { LocalDay(2026, 11, d).date(hour: h, minute: m, in: zone)! }

@Suite struct GreetingTests {
    @Test func existingInstallsKeepTheirGreeting() {
        let prefs = GreetingPrefs()
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 9), zone: zone) == "Hey, Alex")
        #expect(Greeting.resolve(prefs, name: "", now: at(21, 9), zone: zone) == "Good morning")
    }

    @Test func justForTodayLastsTheDayThenTheEverydayChoiceReturns() {
        var prefs = GreetingPrefs(standing: .fixed("confident.hey"))
        prefs.justForToday(.fixed("hype.lfg"), day: LocalDay(2026, 11, 21))
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 8), zone: zone) == "LFG, Alex!")
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 23, 59), zone: zone) == "LFG, Alex!")
        // Changed my mind, twice, same day.
        prefs.justForToday(.fixed("supportive.believe"), day: LocalDay(2026, 11, 21))
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 12), zone: zone) == "I believe in you, Alex.")
        // Past local midnight.
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(22, 0, 1), zone: zone) == "Hey, Alex.")
    }

    @Test func keepingAGreetingReplacesTodaysOverride() {
        var prefs = GreetingPrefs()
        prefs.justForToday(.fixed("hype.lfg"), day: LocalDay(2026, 11, 21))
        prefs.keep(.fixed("calm.welcome"))
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 9), zone: zone) == "Welcome back, Alex.")
        #expect(prefs.today == nil)
    }

    @Test func hiddenShowsNothingButAJustForTodayLineStillShows() {
        var prefs = GreetingPrefs(standing: .hidden)
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 9), zone: zone) == nil)
        prefs.justForToday(.fixed("hype.lfg"), day: LocalDay(2026, 11, 21))
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(21, 9), zone: zone) == "LFG, Alex!")
        #expect(Greeting.resolve(prefs, name: "Alex", now: at(22, 9), zone: zone) == nil)
    }

    @Test func rotationIsStableWithinADayAndChangesTheNext() {
        let day = LocalDay(2026, 11, 21)
        let a = Greeting.rotationLine(.supportive, day: day)
        #expect(Greeting.rotationLine(.supportive, day: day) == a)
        #expect(Greeting.rotationLine(.supportive, day: day.adding(days: 1)) != a)
    }

    @Test func rotationUsesEveryLineBeforeRepeatingAndNeverRepeatsYesterday() {
        for style in GreetingStyle.allCases {
            let pool = GreetingLibrary.rotation(style)
            let start = LocalDay(2026, 1, 1)
            var previous: String?
            for offset in 0..<400 {
                let line = Greeting.rotationLine(style, day: start.adding(days: offset))!.id
                if pool.count > 1 && line == previous { Issue.record("\(style) n=\(pool.count) repeated on day \(offset)") }
                previous = line
            }
            // Within any aligned round every line appears exactly once.
            let n = pool.count
            let firstRound = Greeting.floorDiv(start.dayNumber, n) + 1
            let ids = (0..<n).map { Greeting.rotationLine(style, day: LocalDay(dayNumber: firstRound * n + $0))!.id }
            #expect(Set(ids).count == n)
        }
    }

    @Test func rotationNeverPicksInstructionTimingOrStreakLines() {
        let held = ["hype.nodaysoff", "confident.anotherday", "supportive.onedose", "calm.stackwaiting"]
        let rotating = Set(GreetingStyle.allCases.flatMap { GreetingLibrary.rotation($0).map(\.id) })
        #expect(rotating.isDisjoint(with: held))
        // Still pickable deliberately.
        for id in held { #expect(GreetingLibrary.line(id) != nil) }
    }

    @Test func noLinePassesAVerdictOrNamesAStreak() {
        // docs/pil-guardrails.md: a greeting never judges the record.
        let removed = ["supportive.progress", "supportive.stacking", "calm.steady", "calm.consistency", "calm.ontime", "calm.streak"]
        for id in removed { #expect(GreetingLibrary.line(id) == nil) }
        for line in GreetingLibrary.lines {
            let t = line.template.lowercased()
            for banned in ["streak", "looks good", "on time", "as always", "wins", "progress", "consistency", "on track"] {
                #expect(!t.contains(banned), "\(line.id): \(line.template)")
            }
        }
        // A greeting chosen before the removal falls back to the plain one.
        #expect(Greeting.text(for: .fixed("calm.streak"), name: "Alex", day: LocalDay(2026, 11, 23), hour: 9) == "Hey, Alex.")
    }

    @Test func libraryIDsAreUniqueAndComplete() {
        let ids = GreetingLibrary.lines.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(ids.count == 29)
    }

    @Test func customTextIsKeptExactlyApartFromTheName() {
        #expect(Greeting.fill("Today is your day, {name}!", name: "Alex") == "Today is your day, Alex!")
        #expect(Greeting.fill("gm {name} 🔥☕️", name: "Alex") == "gm Alex 🔥☕️")
        #expect(Greeting.fill("WE MOVE.", name: "Alex") == "WE MOVE.")
        #expect(Greeting.fill("Hi {name}, hi {name}", name: "Al") == "Hi Al, hi Al")
    }

    @Test func aMissingNameIsHandledGracefully() {
        #expect(Greeting.fill("Ready, {name}?", name: "") == "Ready?")
        #expect(Greeting.fill("{name}.", name: "  ") == "Hey.")
        #expect(Greeting.fill("{name}", name: "") == "Hey")
        #expect(Greeting.fill("Today is your day, {name}!", name: "") == "Today is your day!")
        #expect(Greeting.fill("{name}, you’ve got this", name: "") == "You’ve got this")
        #expect(Greeting.fill("Let’s go {name}!", name: "") == "Let’s go!")
        #expect(Greeting.text(for: .custom("   "), name: "", day: LocalDay(2026, 11, 21), hour: 9) == "Hey.")
    }

    @Test func timeOfDayFollowsLocalHours() {
        func t(_ h: Int) -> String? { Greeting.text(for: .timeOfDay, name: "Alex", day: LocalDay(2026, 11, 21), hour: h) }
        #expect(t(5) == "Good morning, Alex")
        #expect(t(11) == "Good morning, Alex")
        #expect(t(12) == "Hey, Alex")
        #expect(t(17) == "Hey, Alex")
        #expect(t(18) == "Evening, Alex")
        #expect(t(4) == "Evening, Alex")
    }

    @Test func preferencesSurviveEncoding() throws {
        var prefs = GreetingPrefs(standing: .rotate(.supportive))
        prefs.justForToday(.custom("LFG {name} 🚀"), day: LocalDay(2026, 11, 21))
        let back = try JSONDecoder().decode(GreetingPrefs.self, from: JSONEncoder().encode(prefs))
        #expect(back == prefs)
    }
}

@Suite struct AdaptiveGreetingTests {
    let prefs = GreetingPrefs(standing: .fixed("supportive.believe"), adapt: true)

    @Test func offByDefaultSoTheChosenLineAlwaysShows() {
        let off = GreetingPrefs(standing: .fixed("supportive.believe"))
        #expect(Greeting.resolve(off, name: "Alex", now: at(21, 9), zone: zone,
                                 context: GreetingContext(loggedRecently: true, remaining: 2)) == "I believe in you, Alex.")
    }

    @Test func recentLogThenDueThenTheChosenLine() {
        func r(_ c: GreetingContext) -> String? { Greeting.resolve(prefs, name: "Alex", now: at(21, 9), zone: zone, context: c) }
        #expect(r(GreetingContext(loggedRecently: true, remaining: 0)) == "All set for today, Alex.")
        #expect(r(GreetingContext(loggedRecently: true, remaining: 1)) == "One down, Alex.")
        #expect(r(GreetingContext(remaining: 1)) == "One on today’s plan, Alex.")
        #expect(r(GreetingContext(remaining: 3)) == "3 on today’s plan, Alex.")
        #expect(r(GreetingContext()) == "I believe in you, Alex.")
    }

    @Test func todaysExplicitChoiceAndHiddenWinOverContext() {
        var p = prefs
        p.justForToday(.fixed("hype.lfg"), day: LocalDay(2026, 11, 21))
        #expect(Greeting.resolve(p, name: "Alex", now: at(21, 9), zone: zone, context: GreetingContext(remaining: 2)) == "LFG, Alex!")
        var h = prefs; h.standing = .hidden
        #expect(Greeting.resolve(h, name: "Alex", now: at(21, 9), zone: zone, context: GreetingContext(remaining: 2)) == nil)
    }

    @Test func noNameStillReadsWell() {
        #expect(Greeting.resolve(prefs, name: "", now: at(21, 9), zone: zone, context: GreetingContext(remaining: 1)) == "One on today’s plan.")
    }

    @Test func preferencesSavedBeforeAdaptReadAsOff() throws {
        let old = #"{"standing":{"fixed":{"_0":"hype.lfg"}}}"#
        let p = try JSONDecoder().decode(GreetingPrefs.self, from: Data(old.utf8))
        #expect(p.adapt == false && p.standing == .fixed("hype.lfg"))
    }
}

@Suite struct TodayStatusTests {
    @Test func oneLoggedOneStillScheduled() {
        #expect(TodayStatus.summary(due: 1, notLogged: 0, logged: 1, skipped: 0, dayOff: 0) == "1 logged · 1 to go")
        #expect(TodayStatus.summary(due: 2, notLogged: 0, logged: 0, skipped: 0, dayOff: 1) == "2 due · 1 day off")
    }

    @Test func onlyADoseThatActuallyHappenedRecentlyIsAcknowledged() {
        let now = at(21, 21, 40)
        #expect(TodayStatus.recently(happened: at(21, 21, 15), now: now) == "25 min ago")
        #expect(TodayStatus.recently(happened: at(21, 21, 40), now: now) == "just now")
        #expect(TodayStatus.recently(happened: at(21, 20, 20), now: now) == "1 hr 20 min ago")
        // Backdated to this morning but saved just now: not "just taken".
        #expect(TodayStatus.recently(happened: at(21, 8), now: now) == nil)
        // A time in the future is not acknowledged either.
        #expect(TodayStatus.recently(happened: at(21, 22), now: now) == nil)
    }
}

@Suite struct HomeHeadlineTests {
    @Test func theHeadlineSaysWhereTodayStands() {
        #expect(TodayStatus.headline(due: 1, logged: 0, skipped: 0) == "One due today.")
        #expect(TodayStatus.headline(due: 2, logged: 1, skipped: 0) == "Two left today.")
        #expect(TodayStatus.headline(due: 0, logged: 3, skipped: 0) == "All done for today.")
        #expect(TodayStatus.headline(due: 0, logged: 0, skipped: 1) == "All done for today.")
        #expect(TodayStatus.headline(due: 0, logged: 0, skipped: 0) == "Nothing due today.")
        #expect(TodayStatus.headline(due: 12, logged: 0, skipped: 0) == "12 due today.")
    }

    @Test func earlierDaysAreAFactUnderneathNeverTheHeadline() {
        // An unlogged earlier day does not turn a finished today into a warning.
        #expect(TodayStatus.headline(due: 0, logged: 2, skipped: 0) == "All done for today.")
        #expect(TodayStatus.detail(logged: 2, skipped: 0, dayOff: 1, earlierNotLogged: 1)
                == "2 logged · 1 on a day off · 1 earlier day not logged")
        #expect(TodayStatus.detail(logged: 0, skipped: 0, dayOff: 0, earlierNotLogged: 0).isEmpty)
    }
}
