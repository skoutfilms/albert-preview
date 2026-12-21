import AlbertCore
import Foundation
import HealthKit

/// Anything ALBERT can read health records from. Apple Health is the real
/// one; a fixture stands in for it in simulator demos. Read-only by design:
/// there is no way to write through this interface.
protocol HealthSource: Sendable {
    /// False where the source does not exist, such as Apple Health on a device without it.
    var isAvailable: Bool { get }
    /// Source names, most trusted first, used to settle overlapping records.
    var sourcePriority: [String] { get }
    /// Asks the person for read access to these kinds. Returning without an
    /// error does not mean access was granted: Apple Health does not say.
    func requestAccess(_ kinds: Set<ObservationKind>) async throws
    func fetch(_ kinds: Set<ObservationKind>, from: Date, to: Date) async throws -> [SourceSample]
}

enum HealthSourceError: LocalizedError {
    case unavailable

    var errorDescription: String? {
        "Apple Health is not available on this device."
    }
}

/// Apple Health, through HealthKit. Requests read access only.
struct HealthKitSource: HealthSource {
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// Steps come back from Apple Health already combined, so no ranking is
    /// needed for them. For duplicate workouts, prefer a watch recording.
    var sourcePriority: [String] { [] }

    private func types(_ kinds: Set<ObservationKind>) -> Set<HKObjectType> {
        var set = Set<HKObjectType>()
        if kinds.contains(.weight) { set.insert(HKQuantityType(.bodyMass)) }
        if kinds.contains(.steps) { set.insert(HKQuantityType(.stepCount)) }
        if kinds.contains(.workout) { set.insert(HKObjectType.workoutType()) }
        if kinds.contains(.bodyFat) { set.insert(HKQuantityType(.bodyFatPercentage)) }
        if kinds.contains(.leanMass) { set.insert(HKQuantityType(.leanBodyMass)) }
        return set
    }

    func requestAccess(_ kinds: Set<ObservationKind>) async throws {
        guard isAvailable else { throw HealthSourceError.unavailable }
        try await store.requestAuthorization(toShare: [], read: types(kinds))
    }

    func fetch(_ kinds: Set<ObservationKind>, from: Date, to: Date) async throws -> [SourceSample] {
        guard isAvailable else { throw HealthSourceError.unavailable }
        let range = HKQuery.predicateForSamples(withStart: from, end: to)
        var out: [SourceSample] = []

        if kinds.contains(.weight) {
            let type = HKQuantityType(.bodyMass)
            // Keep the unit the person uses in Health; fall back to kilograms.
            let preferred = (try? await store.preferredUnits(for: [type]))?[type]
            let usePounds = preferred == HKUnit.pound()
            let unit: HKUnit = usePounds ? .pound() : .gramUnit(with: .kilo)
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: range)],
                sortDescriptors: [SortDescriptor(\.startDate)])
            for s in try await query.result(for: store) {
                let value = (s.quantity.doubleValue(for: unit) * 10).rounded() / 10
                out.append(SourceSample(id: s.uuid.uuidString, kind: .weight, start: s.startDate, end: s.endDate,
                                        value: value, unit: usePounds ? "lb" : "kg",
                                        sourceName: s.sourceRevision.source.name))
            }
        }

        // Body fat % and lean body mass, as a scale (Hume, Withings, InBody…)
        // wrote them. Only these two standard types; a maker's own scores
        // don't exist in Apple Health and aren't read.
        if kinds.contains(.bodyFat) {
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: HKQuantityType(.bodyFatPercentage), predicate: range)],
                sortDescriptors: [SortDescriptor(\.startDate)])
            for s in try await query.result(for: store) {
                let value = (s.quantity.doubleValue(for: .percent()) * 1000).rounded() / 10
                out.append(SourceSample(id: s.uuid.uuidString, kind: .bodyFat, start: s.startDate, end: s.endDate,
                                        value: value, unit: "%", sourceName: s.sourceRevision.source.name))
            }
        }
        if kinds.contains(.leanMass) {
            let type = HKQuantityType(.leanBodyMass)
            let preferred = (try? await store.preferredUnits(for: [type]))?[type]
            let usePounds = preferred == HKUnit.pound()
            let unit: HKUnit = usePounds ? .pound() : .gramUnit(with: .kilo)
            let query = HKSampleQueryDescriptor(
                predicates: [.quantitySample(type: type, predicate: range)],
                sortDescriptors: [SortDescriptor(\.startDate)])
            for s in try await query.result(for: store) {
                let value = (s.quantity.doubleValue(for: unit) * 10).rounded() / 10
                out.append(SourceSample(id: s.uuid.uuidString, kind: .leanMass, start: s.startDate, end: s.endDate,
                                        value: value, unit: usePounds ? "lb" : "kg", sourceName: s.sourceRevision.source.name))
            }
        }

        if kinds.contains(.steps) {
            // A statistics query returns one total per day with overlapping
            // sources already reconciled by Apple Health.
            let calendar = Calendar.current
            let anchor = calendar.startOfDay(for: from)
            let query = HKStatisticsCollectionQueryDescriptor(
                predicate: .quantitySample(type: HKQuantityType(.stepCount), predicate: range),
                options: [.cumulativeSum, .separateBySource],
                anchorDate: anchor,
                intervalComponents: DateComponents(day: 1))
            let collection = try await query.result(for: store)
            collection.enumerateStatistics(from: anchor, to: to) { stat, _ in
                guard let sum = stat.sumQuantity()?.doubleValue(for: .count()), sum > 0 else { return }
                let names = (stat.sources ?? []).map(\.name).sorted().joined(separator: " + ")
                out.append(SourceSample(id: "hk-steps-\(Int(stat.startDate.timeIntervalSince1970))", kind: .steps,
                                        start: stat.startDate, end: stat.endDate, value: sum, unit: "steps",
                                        sourceName: names.isEmpty ? "Apple Health" : names))
            }
        }

        if kinds.contains(.workout) {
            let query = HKSampleQueryDescriptor(
                predicates: [.workout(range)],
                sortDescriptors: [SortDescriptor(\.startDate)])
            for w in try await query.result(for: store) {
                out.append(SourceSample(id: w.uuid.uuidString, kind: .workout, start: w.startDate, end: w.endDate,
                                        value: (w.duration / 60).rounded(), unit: "min",
                                        sourceName: w.sourceRevision.source.name,
                                        detail: Self.name(w.workoutActivityType)))
            }
        }
        return out
    }

    private static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .walking: return "Walk"
        case .running: return "Run"
        case .cycling: return "Cycle"
        case .hiking: return "Hike"
        case .swimming: return "Swim"
        case .yoga: return "Yoga"
        case .traditionalStrengthTraining, .functionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "HIIT"
        case .elliptical: return "Elliptical"
        case .rowing: return "Row"
        case .pilates: return "Pilates"
        case .dance, .cardioDance, .socialDance: return "Dance"
        default: return "Workout"
        }
    }
}

#if DEBUG
/// Fictional records standing in for Apple Health in the simulator. Built to
/// exercise the awkward cases: a phone and a watch counting the same walk, a
/// walk recorded as two workouts, days with no data, and a scale reading that
/// repeats a manual weigh-in. IDs are stable, so refreshing is repeatable.
struct FixtureHealthSource: HealthSource {
    /// "normal", "empty", "stale" (nothing for ten days) or "deleted" (two records gone).
    let variant: String
    let now: Date

    var isAvailable: Bool { true }
    var sourcePriority: [String] { ["Apple Watch", "iPhone", "Sample Scale", "Sample Run App"] }

    func requestAccess(_ kinds: Set<ObservationKind>) async throws {}

    func fetch(_ kinds: Set<ObservationKind>, from: Date, to: Date) async throws -> [SourceSample] {
        guard variant != "empty" else { return [] }
        let zone = TimeZone.current
        let shift = variant == "stale" ? 10 : 0
        let today = LocalDay(now, in: zone)
        func time(_ daysAgo: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            today.adding(days: -(daysAgo + shift)).date(hour: hour, minute: minute, in: zone) ?? now
        }
        func key(_ daysAgo: Int) -> Int { today.adding(days: -(daysAgo + shift)).dayNumber }
        var out: [SourceSample] = []

        // Weights from a scale. The one three days ago repeats a manual weigh-in.
        for (daysAgo, hour, minute, value) in [(9, 6, 50, 200.9), (6, 6, 45, 200.0), (3, 7, 12, 199.6), (0, 7, 45, 198.0)] {
            if variant == "deleted" && daysAgo == 9 { continue }
            let t = time(daysAgo, hour, minute)
            out.append(SourceSample(id: "fx-weight-\(key(daysAgo))", kind: .weight, start: t, end: t,
                                    value: value, unit: "lb", sourceName: "Sample Scale"))
        }

        // A smart scale's body fat % and lean mass with two of those weigh-ins (fictional).
        for (daysAgo, hour, minute, fat, lean) in [(6, 6, 45, 24.1, 151.8), (0, 7, 45, 23.6, 151.3)] {
            let t = time(daysAgo, hour, minute)
            out.append(SourceSample(id: "fx-fat-\(key(daysAgo))", kind: .bodyFat, start: t, end: t,
                                    value: fat, unit: "%", sourceName: "Sample Scale"))
            out.append(SourceSample(id: "fx-lean-\(key(daysAgo))", kind: .leanMass, start: t, end: t,
                                    value: lean, unit: "lb", sourceName: "Sample Scale"))
        }

        // Steps for twelve days, with two days missing entirely.
        for daysAgo in 0...12 where daysAgo != 4 && daysAgo != 5 {
            let base = Double(3200 + (key(daysAgo) % 7) * 310)
            func add(_ tag: String, _ source: String, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, _ n: Double) {
                out.append(SourceSample(id: "fx-steps-\(tag)-\(key(daysAgo))", kind: .steps,
                                        start: time(daysAgo, h1, m1), end: time(daysAgo, h2, m2),
                                        value: n, unit: "steps", sourceName: source))
            }
            add("w1", "Apple Watch", 8, 0, 9, 0, base)
            add("p1", "iPhone", 8, 0, 9, 0, (base * 0.92).rounded())   // the same walk, counted by the phone
            guard daysAgo > 0 else { continue }                           // today is only part-way through
            add("w2", "Apple Watch", 12, 0, 13, 0, 1800)
            add("p2", "iPhone", 15, 0, 15, 30, 900)                      // watch off the wrist
            add("w3", "Apple Watch", 18, 0, 19, 0, 2100)
        }

        // Workouts. The walk two days ago was recorded by both devices.
        func workout(_ tag: String, _ source: String, _ daysAgo: Int, _ h1: Int, _ m1: Int, _ h2: Int, _ m2: Int, _ name: String) {
            let s = time(daysAgo, h1, m1), e = time(daysAgo, h2, m2)
            out.append(SourceSample(id: "fx-workout-\(tag)-\(key(daysAgo))", kind: .workout, start: s, end: e,
                                    value: (e.timeIntervalSince(s) / 60).rounded(), unit: "min",
                                    sourceName: source, detail: name))
        }
        workout("a", "Apple Watch", 1, 18, 0, 18, 32, "Walk")
        workout("b", "Apple Watch", 2, 18, 0, 18, 35, "Walk")
        workout("c", "iPhone", 2, 18, 1, 18, 34, "Walk")
        workout("d", "Apple Watch", 4, 7, 0, 7, 40, "Strength")
        if variant != "deleted" { workout("e", "Sample Run App", 6, 7, 15, 7, 47, "Run") }
        workout("f", "Apple Watch", 10, 18, 0, 18, 30, "Walk")

        return out.filter { kinds.contains($0.kind) && $0.start >= from && $0.start <= to }
    }
}
#endif
