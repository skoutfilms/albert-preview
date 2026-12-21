import AlbertCore
import Foundation
import SwiftData
import SwiftUI

/// The app's idea of "now". Tests and demos can pin it with the launch
/// argument `-albertNow 2026-09-18T09:00:00Z`.
@Observable
final class AppClock {
    var pinned: Date?
    var now: Date { pinned ?? Date() }

    init(pinned: Date? = nil) {
        self.pinned = pinned
    }

    /// Debug builds only. A release build always uses the real clock.
    static func fromLaunchArguments() -> AppClock {
        #if DEBUG
        let raw = UserDefaults.standard.string(forKey: "albertNow")
        return AppClock(pinned: raw.flatMap { ISO8601DateFormatter().date(from: $0) })
        #else
        return AppClock()
        #endif
    }
}

/// One colour per entry, so its rows, dots and week marks belong together.
/// Always beside a name or shape, never alone. Chosen so every pair stays
/// apart under protanopia, deuteranopia and tritanopia, and away from the
/// accent green and the "due" amber; no red, so no entry looks like a
/// warning. Each slot keeps the hue family of the system colour it
/// replaced, so existing entries look much the same.
enum Palette {
    static let colors: [Color] = [
        Theme.dynamic(light: 0x264FDC, dark: 0x89A0EE), // blue
        Theme.dynamic(light: 0x7E5E41, dark: 0xD5AC89), // clay (was orange)
        Theme.dynamic(light: 0x88932A, dark: 0xC0D885), // olive (was green)
        Theme.dynamic(light: 0xA144A7, dark: 0xBC65BB), // plum (was purple)
        Theme.dynamic(light: 0xD45EA1, dark: 0xE475B1), // pink
        Theme.dynamic(light: 0x398DD8, dark: 0x7DBFEB), // sky (was teal)
        Theme.dynamic(light: 0x302696, dark: 0x927CF4), // indigo
        Theme.dynamic(light: 0x425B6E, dark: 0xA8D8E6), // slate (was red)
    ]
    static func color(_ index: Int) -> Color {
        colors[((index % colors.count) + colors.count) % colors.count]
    }
}

extension LocalDay {
    /// A date in the user's own format, for display and VoiceOver.
    var display: String {
        (date(hour: 12, minute: 0, in: .current) ?? Date())
            .formatted(.dateTime.day().month(.abbreviated).year().locale(.current))
    }
}

extension Decimal {
    var plain: String { formatted(.number.grouping(.never)) }
}

extension Cadence {
    var summary: String {
        switch self {
        case .everyNDays(1): return "Every day"
        case .everyNDays(7): return "Weekly"
        case .everyNDays(let n): return "Every \(n) days"
        case .weekdays(let set):
            let symbols = Calendar(identifier: .gregorian).shortWeekdaySymbols
            return set.sorted().map { symbols[$0 - 1] }.joined(separator: " ")
        case .onOff(let on, let off): return "\(on) on / \(off) off"
        case .asNeeded: return "As needed"
        }
    }
}

extension PlanPosition {
    /// "Week 3 of 8 · day 3 of 5 on"
    var label: String {
        var parts: [String] = []
        if let totalWeeks {
            parts.append("Week \(weekOfPlan) of \(totalWeeks)")
        } else {
            parts.append("Week \(weekOfPlan)")
        }
        if let dayOfBlock, let blockLength, let isOnBlock {
            parts.append(isOnBlock ? "day \(dayOfBlock) of \(blockLength) on"
                                   : "off day \(dayOfBlock) of \(blockLength)")
        }
        return parts.joined(separator: " · ")
    }
}

/// Site history is always derived from confirmed logs across every compound.
/// Nothing is stored, so a corrected or deleted log changes it immediately.
enum SiteHistory {
    /// The latest confirmed entry at each site. Skips are not site use.
    static func latest(in logs: [LogEvent]) -> [UUID: LogEvent] {
        SiteLedger.latestBySite(logs.filter { !$0.isSkip },
                                site: { $0.site?.id }, time: { $0.eventTime })
    }

    /// "today", "yesterday", "4 days ago".
    static func ago(_ date: Date, now: Date) -> String {
        let zone = TimeZone.current
        switch LocalDay(now, in: zone).days(since: LocalDay(date, in: zone)) {
        case ..<0: return "on a later date"
        case 0: return "today"
        case 1: return "yesterday"
        case let d: return "\(d) days ago"
        }
    }

    /// "Last logged 4 days ago · Sample Peptide 2", or "No recorded history".
    static func label(_ last: LogEvent?, now: Date) -> String {
        guard let last else { return "No recorded history" }
        let zone = TimeZone.current
        let days = LocalDay(now, in: zone).days(since: LocalDay(last.eventTime, in: zone))
        let who = last.compound.map { " · \($0.name)" } ?? ""
        switch days {
        case ..<0: return "Last logged on a future date\(who)"
        case 0: return "Last logged today\(who)"
        case 1: return "Last logged yesterday\(who)"
        default: return "Last logged \(days) days ago\(who)"
        }
    }
}

#if DEBUG
/// Fictional records for demos and screenshots. Never real data.
///
/// Three entries, each with a job: one due today, one mid-cycle on a planned
/// day off, and one coming up. Names are placeholders; in real use the name
/// is whatever the user types for the entry.
@MainActor
enum DemoData {
    static func load(into context: ModelContext, now: Date) {
        let zone = TimeZone.current
        let today = LocalDay(now, in: zone)
        let sites = (try? context.fetch(FetchDescriptor<Site>(sortBy: [SortDescriptor(\.sortOrder)]))) ?? []
        func site(_ name: String) -> Site? { sites.first { $0.name == name } }

        UserDefaults.standard.set("Alex", forKey: Profile.nameKey)  // fictional
        // "twoDue": a second entry is also due today. "missed": yesterday's dose of one entry was never logged.
        let scenario = UserDefaults.standard.string(forKey: "albertDemoCase") ?? "default"
        // Sample records stand in for Apple Health in the demo. Nothing is
        // connected until the person connects it.
        UserDefaults.standard.set(true, forKey: "health.fixture")
        if scenario == "bodynotes" { seedBodyNotes(context, today: today, zone: zone, now: now) }

        var order = 0
        func add(_ name: String, _ amount: Decimal, _ unit: String, _ color: Int,
                 start: LocalDay, end: LocalDay?, _ cadence: Cadence,
                 reminder: ReminderTime? = nil) -> Compound {
            order += 1
            let c = Compound(name: name, unit: unit, usualAmount: amount, colorIndex: color,
                             createdAt: now.addingTimeInterval(Double(order)))
            context.insert(c)
            let plan = Plan(id: c.id, name: name, start: start, end: end,
                            cadence: cadence, timeZoneID: zone.identifier, reminder: reminder,
                            usualAmount: amount, unit: unit)
            // Effective from the plan's own start, as if it had been tracked all along.
            let v = PlanVersion(effectiveFrom: start.date(hour: 9, minute: 0, in: zone) ?? now, plan: plan)
            context.insert(v)
            v.compound = c
            return c
        }

        // "nicknames": the entries carry real compound names, for checking
        // "Did you mean…?" (still fictional records).
        let names = scenario == "nicknames" ? ["BPC-157", "TB-500", "Wolverine", "Retatrutide"]
            : ["Sample Peptide 1", "Sample Peptide 2", "Sample Peptide 3", "Sample Peptide 4"]
        // 1: weekly for a year, so there are 52 confirmed doses and #53 is due today.
        let first = add(names[0], 2, "mg", 0, start: today.adding(days: -364), end: nil,
                        .everyNDays(7), reminder: ReminderTime(hour: 8, minute: 0))

        // 2: 5 on / 2 off for eight weeks, started 19 days ago: week 3, first day off.
        let cycleStart = today.adding(days: -19)
        let second = add(names[1], 250, "mcg", 5, start: cycleStart,
                         end: Plan.endDay(start: cycleStart, weeks: 8), .onOff(on: 5, off: 2))

        // 3: every third day, last logged yesterday, so the next one is coming up.
        let third = add(names[2], 1, "mg", 3, start: today.adding(days: scenario == "twoDue" ? -9 : -10), end: nil, .everyNDays(3))

        // 4: a two-week daily plan that finished six days ago.
        let doneStart = today.adding(days: -19)
        let fourth = add(names[3], 500, "mcg", 4, start: doneStart,
                         end: Plan.endDay(start: doneStart, weeks: 2), .everyNDays(1))

        func log(_ c: Compound, plan: Plan?, daysAgo: Int, at name: String, hour: Int, enteredDaysLater: Int = 0) {
            let day = today.adding(days: -daysAgo)
            guard let plan, plan.status(on: day) == .scheduled else { return }
            let time = day.date(hour: hour, minute: 15, in: zone) ?? now
            let e = LogEvent(occurrenceID: plan.occurrenceID(on: day), amount: c.usualAmount,
                             unit: c.unit, eventTime: time, zoneID: zone.identifier,
                             recordedAt: time.addingTimeInterval(Double(enteredDaysLater) * 86_400))
            context.insert(e)
            e.compound = c
            e.site = site(name)
        }
        let firstPlan = first.currentPlan
        // "busy": two entries already logged today and one still due.
        if scenario == "busy" {
            for (c, hour, name) in [(second, 7, "Left thigh"), (fourth, 8, "Right glute")] {
                let time = min(today.date(hour: hour, minute: 30, in: zone) ?? now, now)
                let e = LogEvent(occurrenceID: nil, amount: c.usualAmount, unit: c.unit, eventTime: time,
                                 zoneID: zone.identifier, recordedAt: time)
                context.insert(e)
                e.compound = c
                e.site = site(name)
            }
        }
        for week in 1...52 {
            log(first, plan: firstPlan, daysAgo: week * 7,
                at: week % 2 == 1 ? "Left abdomen" : "Right abdomen", hour: 8)
        }
        let secondPlan = second.currentPlan
        let rotation = ["Left thigh", "Right thigh", "Left upper arm", "Right upper arm"]
        for (i, daysAgo) in [1, 2, 3, 4, 5, 8, 9, 10, 11, 12].enumerated() {
            log(second, plan: secondPlan, daysAgo: daysAgo, at: rotation[i % rotation.count], hour: 21)
        }
        let thirdPlan = third.currentPlan
        let thirdDays = scenario == "twoDue" ? [3, 6, 9] : (scenario == "missed" ? [4, 7, 10] : [1, 4, 7, 10])
        for (i, daysAgo) in thirdDays.enumerated() {
            // One of these was entered the day after it happened.
            log(third, plan: thirdPlan, daysAgo: daysAgo, at: i % 2 == 0 ? "Left glute" : "Right glute",
                hour: 12, enteredDaysLater: daysAgo == 4 ? 1 : 0)
        }
        let fourthPlan = fourth.currentPlan
        for daysAgo in 6...19 {
            log(fourth, plan: fourthPlan, daysAgo: daysAgo, at: daysAgo % 2 == 0 ? "Left glute" : "Right glute", hour: 22)
        }

        // A few fictional check-ins. Today is left open.
        let notes: [(Int, String, String, String, String)] = [
            (1, "Good", "Usual", "Low", ""),
            (2, "Great", "High", "", "Slept well"),
            (4, "Okay", "Low", "Low", "Long day"),
            (5, "Good", "", "", ""),
            (7, "Rough", "Low", "", "Headache in the afternoon"),
        ]
        for (daysAgo, feeling, energy, appetite, note) in notes {
            let day = today.adding(days: -daysAgo)
            let time = day.date(hour: 20, minute: 30, in: zone) ?? now
            context.insert(CheckIn(dayKey: day.description, feeling: feeling, energy: energy,
                                   appetite: appetite, note: note, recordedAt: time, updatedAt: time))
        }

        // Fictional Supplements & Medications: several morning items, one
        // twice a day, one on selected weekdays, one as needed. Saving them
        // records nothing; the past three days carry sample logs.
        let morning = SupplementSlot(id: "morning", label: "Morning")
        let evening = SupplementSlot(id: "evening", label: "Evening")
        let bedtime = SupplementSlot(id: "bedtime", label: "Bedtime")
        let supplementDefs: [(String, SupplementCategory?, String, String, SupplementSchedule)] = [
            ("Vitamin D3", .vitamin, "2000", "IU", .daily([morning])),
            ("Omega-3", .supplement, "1", "g", .daily([morning])),
            ("Probiotic", .supplement, "1", "capsule", .daily([morning])),
            ("Sample Medication A", .medication, "10", "mg", .daily([morning, evening])),
            ("Zinc", .mineral, "15", "mg", .weekdays([2, 4, 6], [morning])),
            ("Magnesium", .mineral, "200", "mg", .daily([bedtime])),
            ("Electrolytes", .other, "1", "packet", .asNeeded),
        ]
        var supplementItems: [SupplementItem] = []
        for (i, def) in supplementDefs.enumerated() {
            let item = SupplementItem(name: def.0, category: def.1, amountText: def.2, unit: def.3,
                                      schedule: def.4, createdAt: now.addingTimeInterval(-30 * 86_400), sortOrder: i)
            context.insert(item)
            supplementItems.append(item)
        }
        // "drift": Magnesium logged at 100 mg for three days against a saved
        // 200 mg, for the saved-amount question.
        let drifted = UserDefaults.standard.string(forKey: "albertDemoCase") == "drift"
        // "supply": ten days logged, a Probiotic bottle counting down and Zinc paused.
        let supplyCase = UserDefaults.standard.string(forKey: "albertDemoCase") == "supply"
        for daysAgo in 1...(supplyCase ? 10 : 3) {
            let day = today.adding(days: -daysAgo)
            for occ in SupplementPlanner.occurrences(items: supplementItems.map { ($0.id, $0.schedule) }, on: day) {
                guard let item = supplementItems.first(where: { $0.id == occ.itemID }) else { continue }
                let time = day.date(hour: occ.slot.sortKey / 60, minute: 10, in: zone) ?? now
                let amount = drifted && item.name == "Magnesium" ? "100" : item.amountText
                context.insert(SupplementLog(itemID: item.id, itemName: item.name, occurrenceID: occ.id,
                                             amountText: amount, unit: item.unit, takenAt: time,
                                             zoneID: zone.identifier, recordedAt: time))
            }
        }

        if supplyCase {
            if let probiotic = supplementItems.first(where: { $0.name == "Probiotic" }) {
                let opened = today.adding(days: -10).date(hour: 7, minute: 0, in: zone) ?? now
                context.insert(SupplementSupply(itemID: probiotic.id, held: "14", unit: "capsules", openedAt: opened, noticeAtDays: 7))
                context.insert(SupplementLink(itemID: probiotic.id, url: "https://www.example.com/sample-probiotic", updatedAt: now))
            }
            // A fictional vial: 5 mg mixed with 2 mL, sixteen days ago, with a
            // note on Home at 10 doses left.
            let mixed = today.adding(days: -16).date(hour: 7, minute: 0, in: zone) ?? now
            context.insert(Vial(compoundID: second.id, amount: "5", unit: "mg", volumeML: "2", readyMade: false,
                                mixedAt: mixed, lot: "DEMO-01", noticeAtDoses: 10, recordedAt: mixed))
            if let zinc = supplementItems.first(where: { $0.name == "Zinc" }) {
                context.insert(SupplementPause(itemID: zinc.id, fromDay: today.adding(days: -2).description, note: "Out of it", recordedAt: now))
                context.insert(SupplementLink(itemID: zinc.id, url: "https://example.com/sample-zinc", label: "Example Shop", updatedAt: now))
            }
        }

        // A fictional three weeks of weights: noisy readings, slow drift.
        // Four of them carry generated sample art in place of a photo.
        // "watching": four weeks holding level, for Worth watching.
        let weights: [(Int, Decimal)] = scenario == "watching" ? [
            (27, 201.4), (24, 202.0), (21, 201.2), (18, 201.8), (15, 201.0), (12, 201.6),
            (9, 200.8), (6, 201.4), (4, 201.0), (2, 201.8), (0, 201.2),
        ] : [
            (20, 201.8), (18, 202.4), (16, 201.2), (14, 201.6), (12, 200.4), (10, 201.0),
            (8, 199.8), (6, 200.2), (4, 199.0), (3, 199.6), (1, 198.4), (0, 199.2),
        ]
        let withArt = [20, 12, 4, 1]
        // "evening": nothing at all is recorded today, for the evening check-in.
        for (daysAgo, value) in weights where !(scenario == "evening" && daysAgo == 0) {
            let time = min(today.adding(days: -daysAgo).date(hour: 7, minute: 10, in: zone) ?? now, now)
            let entry = WeightEntry(value: value, unit: "lb", takenAt: time,
                                    zoneID: zone.identifier, recordedAt: time,
                                    note: daysAgo == 4 ? "after travel" : "")
            context.insert(entry)
            if let n = withArt.firstIndex(of: daysAgo) {
                let art = sampleArt(n)
                if let jpeg = art.jpegData(compressionQuality: 0.85) {
                    // One sample "photo" is dated the day before its weigh-in.
                    let taken = daysAgo == 12 ? time.addingTimeInterval(-86_400) : time
                    PhotoStore.shared.commit(PreparedPhoto(jpeg: jpeg, preview: art, takenAt: taken), for: entry.id)
                }
            }
        }
        if scenario == "documents" { sampleFiles(into: context, today: today, zone: zone) }
        if scenario == "body" { sampleBody(into: context, today: today, zone: zone, now: now) }
        if scenario == "labs" || scenario == "watching" { sampleLabs(into: context, today: today, zone: zone, now: now) }
        if scenario == "stack" || scenario == "routine" || scenario == "done" {
            // A hormone beside the peptides: weekly, five weeks in, logged each week.
            let test = add("Testosterone", 0.5, "mL", 2, start: today.adding(days: -35), end: nil, .everyNDays(7))
            context.insert(EntryKindTag(compoundID: test.id, kind: .hormone))
            for week in 1...5 {
                log(test, plan: test.currentPlan, daysAgo: week * 7, at: week % 2 == 1 ? "Left glute" : "Right glute", hour: 9)
            }
            sampleStack(into: context, today: today, zone: zone, now: now, coaFor: first)
            if scenario == "done" {
                // Everything scheduled today recorded, for the finished-day line.
                for c in [first, second, third, fourth, test] {
                    log(c, plan: c.currentPlan, daysAgo: 0, at: "Left abdomen", hour: 7)
                }
                for occ in SupplementPlanner.occurrences(items: supplementItems.map { ($0.id, $0.schedule) }, on: today) {
                    guard let item = supplementItems.first(where: { $0.id == occ.itemID }) else { continue }
                    let time = min(today.date(hour: 7, minute: 30, in: zone) ?? now, now)
                    context.insert(SupplementLog(itemID: item.id, itemName: item.name, occurrenceID: occ.id,
                                                 amountText: item.amountText, unit: item.unit, takenAt: time,
                                                 zoneID: zone.identifier, recordedAt: time))
                }
            }
            if scenario == "routine" {
                // Today's injection logged in Protocols, and the same name entered
                // earlier as a routine item: two separate entries.
                log(test, plan: test.currentPlan, daysAgo: 0, at: "Right glute", hour: min(9, max(0, Calendar.current.component(.hour, from: now) - 1)))
                let dup = SupplementItem(name: "Testosterone", category: .hormone, amountText: "0.5", unit: "ML",
                                         schedule: .daily([morning]), createdAt: now.addingTimeInterval(-20 * 86_400), sortOrder: 0)
                context.insert(dup)
                // Every other morning item recorded today; evening and bedtime still to come.
                for occ in SupplementPlanner.occurrences(items: supplementItems.map { ($0.id, $0.schedule) }, on: today)
                where occ.slot.id == "morning" {
                    guard let item = supplementItems.first(where: { $0.id == occ.itemID }) else { continue }
                    let time = min(today.date(hour: 8, minute: 5, in: zone) ?? now, now)
                    context.insert(SupplementLog(itemID: item.id, itemName: item.name, occurrenceID: occ.id,
                                                 amountText: item.amountText, unit: item.unit, takenAt: time,
                                                 zoneID: zone.identifier, recordedAt: time))
                }
            }
        }
    }

    /// "stack": sleep and noted details on the sample check-in days, tape
    /// measurements, and a sample certificate of analysis on one entry.
    /// Fictional values only.
    static func sampleStack(into context: ModelContext, today: LocalDay, zone: TimeZone, now: Date, coaFor entry: Compound) {
        for (daysAgo, hours, quality, noted) in [(1, "7.5", "Sound", ""), (2, "8", "Sound", ""), (4, "5.5", "Broken", "Nausea"),
                                                 (5, "7", "Usual", ""), (7, "6", "Broken", "Headache, Fatigue")] {
            context.insert(OutcomeDetail(dayKey: today.adding(days: -daysAgo).description, sleepHours: hours,
                                         sleepQuality: quality, noted: noted))
        }
        func at(_ daysAgo: Int) -> Date { min(today.adding(days: -daysAgo).date(hour: 7, minute: 20, in: zone) ?? now, now) }
        for (part, daysAgo, value) in [("Waist", 56, 38.5), ("Waist", 28, 37.75), ("Waist", 1, 37.0),
                                        ("Chest", 56, 42.0), ("Chest", 1, 42.5), ("Left arm", 1, 15.25)] as [(String, Int, Decimal)] {
            context.insert(GirthEntry(part: part, value: value, unit: "in", takenAt: at(daysAgo), recordedAt: at(daysAgo)))
        }
        let lines = ["Sample Testing Lab  Certificate of Analysis", "Sample: \(entry.name)", "Lot: SAMPLE-0042",
                     "Fictional document for demonstration only"]
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { ctx in
            ctx.beginPage()
            for (i, line) in lines.enumerated() {
                (line as NSString).draw(at: CGPoint(x: 54, y: 60 + i * 26), withAttributes: [.font: UIFont.systemFont(ofSize: 14)])
            }
        }
        let day = today.adding(days: -30)
        let a = RecordAttachment(title: "COA · \(entry.name)", originalName: "Sample COA.pdf", contentType: "com.adobe.pdf",
                                 addedAt: day.date(hour: 12, minute: 0, in: zone) ?? now, dayKey: day.description,
                                 compoundID: entry.id, byteCount: data.count)
        context.insert(a)
        try? AttachmentStore.write(data, for: a)
        context.insert(AttachmentTag(attachmentID: a.id, kind: .coa, lot: "SAMPLE-0042"))
    }

    /// "body": fictional body-composition readings from two sources, plus a
    /// sample smart scale in Apple Health, for the Body composition screen.
    static func sampleBody(into context: ModelContext, today: LocalDay, zone: TimeZone, now: Date) {
        func at(_ daysAgo: Int) -> Date { min(today.adding(days: -daysAgo).date(hour: 7, minute: 5, in: zone) ?? now, now) }
        let pod = "\(LabValue.enteredByHand) · Sample Body Pod"
        for (daysAgo, fat, muscle) in [(84, 26.4, 86.9), (56, 25.7, 87.4), (28, 25.1, 87.8), (2, 24.4, 88.3)] as [(Int, Decimal, Decimal)] {
            context.insert(BodyMeasurement(kind: .bodyFatPercent, value: fat, unit: "%", takenAt: at(daysAgo),
                                           recordedAt: at(daysAgo), sourceAttachmentID: nil, sourceText: pod))
            context.insert(BodyMeasurement(kind: .skeletalMuscleMass, value: muscle, unit: "lb", takenAt: at(daysAgo),
                                           recordedAt: at(daysAgo), sourceAttachmentID: nil, sourceText: pod))
        }
        for (daysAgo, lean, visceral) in [(84, 148.9, 11), (56, 149.6, 10), (28, 150.4, 10), (2, 150.9, 9)] as [(Int, Decimal, Decimal)] {
            context.insert(LabValue(markerID: "leanBodyMass", name: "Lean body mass", printedName: "Lean body mass", value: lean,
                                    comparator: "", unit: "lb", collectedAt: at(daysAgo), recordedAt: at(daysAgo),
                                    sourceAttachmentID: nil, sourceText: LabValue.enteredByHand, provider: "Sample Body Pod"))
            context.insert(LabValue(markerID: "visceralFatLevel", name: "Visceral fat level", printedName: "Visceral fat level",
                                    value: visceral, comparator: "", unit: "level", collectedAt: at(daysAgo), recordedAt: at(daysAgo),
                                    sourceAttachmentID: nil, sourceText: LabValue.enteredByHand, provider: "Sample Body Pod"))
        }
        let health = HealthStore.shared
        Task {
            health.connect()
            for kind in [ObservationKind.weight, .bodyFat, .leanMass] { await health.setEnabled(kind, true, now: now) }
        }
    }

    /// "documents": fictional files with printed text, for checking document
    /// search. Sample names and made-up numbers only.
    @discardableResult
    static func sampleFiles(into context: ModelContext, today: LocalDay, zone: TimeZone) -> [String: UUID] {
        let files: [(String, Int, String, [String])] = [
            ("Sample hormone panel", -40, "", ["Sample Lab Co.  Patient: Sample Person", "Collected 10/14/2026",
              "Testosterone, Free   85.2 pg/mL", "Testosterone, Total   640 ng/dL", "Estradiol   24 pg/mL", "SHBG   38 nmol/L"]),
            ("Sample cholesterol panel", -130, "", ["Sample Lab Co.  Patient: Sample Person", "Collected 07/16/2026",
              "Lipid panel, fasting", "Cholesterol, Total   180 mg/dL", "HDL Cholesterol   55 mg/dL",
              "LDL Cholesterol   101 mg/dL", "Triglycerides   90 mg/dL"]),
            ("Sample body composition", -80, "Drank a lot of water before this one, felt puffy",
             ["Body Composition Analysis", "Weight   201.6 lb", "Total Body Water   98.4 lb",
              "Skeletal Muscle Mass   88.0 lb", "Body Fat Mass   41.2 lb", "Sample Gym · Test date 09/05/2026"]),
            ("Pharmacy order", -95, "", ["Sample Pharmacy  Order receipt", "Insulin syringes 0.5 mL, box of 100",
              "Alcohol prep pads, box of 200", "Sharps container 1 qt", "Paid · thank you"]),
        ]
        var ids: [String: UUID] = [:]
        for (title, offset, note, lines) in files {
            let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).pdfData { ctx in
                ctx.beginPage()
                let style: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 14)]
                for (i, line) in lines.enumerated() {
                    (line as NSString).draw(at: CGPoint(x: 54, y: 60 + i * 26), withAttributes: style)
                }
            }
            let day = today.adding(days: offset)
            let a = RecordAttachment(title: title, originalName: "\(title).pdf", contentType: "com.adobe.pdf",
                                     addedAt: day.date(hour: 12, minute: 0, in: zone) ?? Date(), dayKey: day.description,
                                     note: note, byteCount: data.count)
            context.insert(a)
            try? AttachmentStore.write(data, for: a)
            ids[title] = a.id
        }
        return ids
    }

    /// "labs": the sample files, their values confirmed, an earlier panel
    /// entered by hand from a sample lab, and home blood pressure readings.
    /// Fictional numbers only.
    static func sampleLabs(into context: ModelContext, today: LocalDay, zone: TimeZone, now: Date) {
        let files = sampleFiles(into: context, today: today, zone: zone)
        func at(_ daysAgo: Int, _ hour: Int = 8) -> Date { min(today.adding(days: -daysAgo).date(hour: hour, minute: 0, in: zone) ?? now, now) }
        func add(_ id: String, _ value: Decimal, _ unit: String, _ daysAgo: Int, file: String?, cmp: String = "", hour: Int = 8) {
            let name = LabCatalog.marker(id)?.name ?? id
            context.insert(LabValue(markerID: id, name: name, printedName: name, value: value, comparator: cmp, unit: unit,
                                    collectedAt: at(daysAgo, hour), recordedAt: at(daysAgo, hour),
                                    sourceAttachmentID: file.flatMap { files[$0] },
                                    sourceText: file == nil ? LabValue.enteredByHand : "\(name)   \(cmp)\(value) \(unit)",
                                    provider: "Sample Lab Co."))
        }
        let hormones = "Sample hormone panel", lipids = "Sample cholesterol panel"
        add("testosteroneTotal", 640, "ng/dL", 40, file: hormones)
        add("testosteroneFree", 85.2, "pg/mL", 40, file: hormones)
        add("estradiol", 24, "pg/mL", 40, file: hormones)
        add("shbg", 38, "nmol/L", 40, file: hormones)
        add("testosteroneTotal", 598, "ng/dL", 150, file: nil)
        add("estradiol", 27, "pg/mL", 150, file: nil)
        add("psa", 0.1, "ng/mL", 150, file: nil, cmp: "<")
        add("tsh", 1.8, "mIU/L", 150, file: nil)
        add("cholesterolTotal", 180, "mg/dL", 130, file: lipids)
        add("hdl", 55, "mg/dL", 130, file: lipids)
        add("ldl", 101, "mg/dL", 130, file: lipids)
        add("triglycerides", 90, "mg/dL", 130, file: lipids)
        add("hba1c", 5.3, "%", 150, file: nil)
        add("vitaminD", 42, "ng/mL", 150, file: nil)
        let pressures: [(Int, Decimal, Decimal)] = UserDefaults.standard.string(forKey: "albertDemoCase") == "watching"
            ? [(1, 134, 84), (8, 129, 81), (22, 124, 79)] : [(1, 124, 79), (8, 121, 77)]
        for (daysAgo, sys, dia) in pressures {
            context.insert(LabValue(markerID: "bpSystolic", name: "Systolic blood pressure", printedName: "Systolic", value: sys,
                                    comparator: "", unit: "mmHg", collectedAt: at(daysAgo, 7), recordedAt: at(daysAgo, 7),
                                    sourceAttachmentID: nil, sourceText: LabValue.enteredByHand, provider: ""))
            context.insert(LabValue(markerID: "bpDiastolic", name: "Diastolic blood pressure", printedName: "Diastolic", value: dia,
                                    comparator: "", unit: "mmHg", collectedAt: at(daysAgo, 7), recordedAt: at(daysAgo, 7),
                                    sourceAttachmentID: nil, sourceText: LabValue.enteredByHand, provider: ""))
        }
    }

    /// Fictional body notes: two named areas with single days and a stretch.
    static func seedBodyNotes(_ context: ModelContext, today: LocalDay, zone: TimeZone, now: Date) {
        func at(_ ago: Int, _ h: Int, _ m: Int = 0) -> Date { today.adding(days: -ago).date(hour: h, minute: m, in: zone) ?? now }
        let knee = BodyArea(name: "Right knee", createdAt: at(40, 9))
        let eye = BodyArea(name: "Left eye", createdAt: at(12, 9))
        context.insert(knee); context.insert(eye)
        for ago in [38, 37, 36, 35] {
            context.insert(BodyAreaNote(areaID: knee.id, start: today.adding(days: -ago), severity: ago == 37 ? "Moderate" : "Mild",
                                        note: ago == 38 ? "After the long walk" : "", recordedAt: at(ago, 20)))
        }
        context.insert(BodyAreaNote(areaID: knee.id, start: today.adding(days: -2), time: at(2, 18, 15), severity: "Mild",
                                    note: "Stairs", recordedAt: at(2, 18, 20)))
        context.insert(BodyAreaNote(areaID: eye.id, start: today.adding(days: -12), ongoing: true, severity: "Mild",
                                    note: "Dry and gritty in the evening", recordedAt: at(12, 21)))
    }

    /// Abstract placeholder art drawn in code. No real photo is ever bundled.
    static func sampleArt(_ index: Int) -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let hue: CGFloat = [0.44, 0.50, 0.40, 0.47][index % 4]
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let colors = [UIColor(hue: hue, saturation: 0.22, brightness: 0.93, alpha: 1).cgColor,
                          UIColor(hue: hue, saturation: 0.50, brightness: 0.50, alpha: 1).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            UIColor.white.withAlphaComponent(0.6).setFill()
            UIBezierPath(ovalIn: CGRect(x: 350, y: 210, width: 200, height: 200)).fill()
            let inset = CGFloat(index) * 14
            UIBezierPath(roundedRect: CGRect(x: 240 + inset, y: 450, width: 420 - inset * 2, height: 640),
                         cornerRadius: 130).fill()
            let attributes: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 34, weight: .semibold),
                .foregroundColor: UIColor.white.withAlphaComponent(0.9),
                .kern: 6,
            ]
            ("SAMPLE ART \(index + 1)" as NSString).draw(at: CGPoint(x: 60, y: 60), withAttributes: attributes)
        }
    }
}
#endif
