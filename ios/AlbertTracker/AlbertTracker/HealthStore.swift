import AlbertCore
import Foundation
import SwiftUI

/// Imported health records and the person's choices about importing.
///
/// Imports are a local cache, kept apart from the records the person entered:
/// a separate file that is excluded from device backups and never included in
/// ALBERT's own backup files. Clearing it cannot touch a manual weigh-in,
/// photo, dose or check-in, because none of them live here.
@MainActor
@Observable
final class HealthStore {
    static let shared = HealthStore()
    static let lookbackDays = 30

    private(set) var observations: [HealthRecord] = []
    private(set) var connected: Bool
    private(set) var enabled: Set<ObservationKind>
    private(set) var lastImport: Date?
    private(set) var lastResult: ImportResult?
    private(set) var problem: String?
    private(set) var isWorking = false

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let fileURL: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent("HealthImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        fileURL = dir.appendingPathComponent("observations.json")

        connected = defaults.bool(forKey: "health.connected")
        enabled = Set((defaults.stringArray(forKey: "health.enabled") ?? []).compactMap(ObservationKind.init))
        lastImport = defaults.object(forKey: "health.lastImport") as? Date
        // Connected before this date was kept: count from now, so the first
        // "What ALBERT reads" check comes 90 days on, never at once.
        if connected && defaults.object(forKey: SourceCheckPrefs.connectedSinceKey) == nil {
            defaults.set(Date().timeIntervalSince1970, forKey: SourceCheckPrefs.connectedSinceKey)
        }
        if let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode([HealthRecord].self, from: data) {
            observations = saved
        }
    }

    // MARK: Source

    /// True when a debug build is showing sample records in place of Apple Health.
    var usingFixture: Bool {
        #if DEBUG
        return defaults.bool(forKey: "health.fixture")
        #else
        return false
        #endif
    }

    func source(now: Date) -> HealthSource {
        #if DEBUG
        if usingFixture {
            return FixtureHealthSource(variant: defaults.string(forKey: "health.fixtureVariant") ?? "normal", now: now)
        }
        #endif
        return HealthKitSource()
    }

    var isAvailable: Bool { source(now: Date()).isAvailable }

    /// The first moment ALBERT reads from: the start of the day, 30 days back.
    func windowStart(now: Date) -> Date {
        let zone = TimeZone.current
        return LocalDay(now, in: zone).adding(days: -Self.lookbackDays).date(hour: 0, minute: 0, in: zone) ?? now
    }

    // MARK: Choices

    func connect() {
        if !connected { defaults.set(Date().timeIntervalSince1970, forKey: SourceCheckPrefs.connectedSinceKey) }
        connected = true
        savePrefs()
    }

    /// Turns a category on or off. Turning one on asks for access to that
    /// category only, then reads it. Turning one off removes its cached records.
    func setEnabled(_ kind: ObservationKind, _ on: Bool, now: Date) async {
        if on {
            do {
                try await source(now: now).requestAccess([kind])
            } catch {
                problem = error.localizedDescription
                return
            }
            enabled.insert(kind)
            savePrefs()
            await refresh(now: now)
        } else {
            enabled.remove(kind)
            observations.removeAll { $0.kind == kind }
            savePrefs()
            saveCache()
        }
    }

    /// Reads the enabled categories for the lookback window and reconciles
    /// the cache with what the source has now. If the read fails, the cache
    /// is left exactly as it was.
    func refresh(now: Date) async {
        guard connected, !enabled.isEmpty, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        let src = source(now: now)
        let from = windowStart(now: now)
        do {
            let samples = try await src.fetch(enabled, from: from, to: now)
            let incoming = HealthNormalize.observations(from: samples, zone: .current,
                                                        sourcePriority: src.sourcePriority)
            let outcome = ImportReconcile.apply(existing: observations, incoming: incoming,
                                                kinds: enabled, window: from...now)
            observations = outcome.observations
            lastResult = outcome.result
            lastImport = now
            problem = nil
            savePrefs()
            saveCache()
        } catch {
            problem = "ALBERT could not read from Apple Health just now. What was already imported is unchanged."
        }
    }

    /// Stops reading. What was already imported stays until it is cleared.
    func stopImporting() {
        connected = false
        enabled = []
        savePrefs()
    }

    /// Removes every imported record from this device. Manual records are
    /// stored elsewhere and are not affected.
    func clearImported() {
        observations = []
        lastResult = nil
        lastImport = nil
        try? FileManager.default.removeItem(at: fileURL)
        savePrefs()
    }

    private func savePrefs() {
        defaults.set(connected, forKey: "health.connected")
        defaults.set(enabled.map(\.rawValue).sorted(), forKey: "health.enabled")
        defaults.set(lastImport, forKey: "health.lastImport")
    }

    private func saveCache() {
        guard let data = try? JSONEncoder().encode(observations) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    // MARK: Reading

    func of(_ kind: ObservationKind) -> [HealthRecord] {
        observations.filter { $0.kind == kind }
    }

    func on(_ day: LocalDay) -> [HealthRecord] {
        observations.filter { $0.day == day }
    }

    /// Imported weights that are not a repeat of a manual weigh-in.
    func distinctWeights(manual: [WeightEntry]) -> [HealthRecord] {
        of(.weight).filter { imported in
            !manual.contains { entry in
                let value = Trend.convert(NSDecimalNumber(decimal: entry.value).doubleValue,
                                          from: entry.unit, to: imported.unit)
                return HealthNormalize.isSameReading(importedAt: imported.start, importedValue: imported.value,
                                                     manualAt: entry.takenAt, manualValueInSameUnit: value)
            }
        }
    }
}

extension ObservationKind: Identifiable {
    public var id: String { rawValue }

    var title: String {
        switch self {
        case .weight: return "Weight"
        case .bodyFat: return "Body fat %"
        case .leanMass: return "Lean body mass"
        case .steps: return "Daily steps"
        case .workout: return "Workouts"
        }
    }

    var icon: String {
        switch self {
        case .weight: return "scalemass"
        case .bodyFat: return "percent"
        case .leanMass: return "figure.strengthtraining.traditional"
        case .steps: return "figure.walk"
        case .workout: return "figure.run"
        }
    }

    /// Said when nothing can be read. Apple Health does not reveal whether
    /// that is because access was declined or because there is no data.
    var emptyMessage: String {
        switch self {
        case .weight: return "No weight data available to ALBERT."
        case .bodyFat: return "No body fat data available to ALBERT."
        case .leanMass: return "No lean body mass data available to ALBERT."
        case .steps: return "No step data available to ALBERT."
        case .workout: return "No workout data available to ALBERT."
        }
    }
}

extension HealthRecord {
    var valueText: String {
        switch kind {
        case .weight, .leanMass: return "\(value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"
        case .bodyFat: return "\(value.formatted(.number.precision(.fractionLength(0...1)))) %"
        case .steps: return "\(Int(value).formatted()) steps"
        case .workout: return "\(detail.isEmpty ? "Workout" : detail) · \(Int(value)) min"
        }
    }

    /// "Apple Health · Apple Watch"
    var sourceText: String {
        var s = "Apple Health · \(sourceName)"
        if !alsoRecordedBy.isEmpty { s += " (also recorded by \(alsoRecordedBy.joined(separator: ", ")))" }
        return s
    }
}
