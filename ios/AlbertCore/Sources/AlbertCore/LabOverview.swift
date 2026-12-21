import Foundation

// Lab values as an overview: one tile per test, grouped by family, each
// showing its latest confirmed value with its date and source. Values are
// shown exactly as recorded. There are no ranges, flags or "in range"
// colours, and readings are never averaged or merged across sources.

/// One confirmed lab value or reading, with where it came from.
public struct LabEntry: Sendable, Hashable, Identifiable {
    public var id: String
    public var markerID: String
    public var value: Decimal
    /// "<", ">", "≤", "≥" for a reported limit; otherwise "".
    public var comparator: String
    public var unit: String
    public var date: Date
    public var source: BodySource

    public init(id: String, markerID: String, value: Decimal, comparator: String, unit: String, date: Date, source: BodySource) {
        self.id = id; self.markerID = markerID; self.value = value; self.comparator = comparator
        self.unit = unit; self.date = date; self.source = source
    }

    /// "640 ng/dL", "<0.1 ng/mL", exactly as recorded.
    public var display: String {
        LabValueText.display(value: NSDecimalNumber(decimal: value).stringValue, comparator: comparator, unit: unit)
    }

    /// Body-composition values are device estimates; every value here is confirmed.
    public var tags: [BodyTag] {
        (BodyKind.estimateKeys.contains(markerID) ? [.estimate] : []) + [.confirmed]
    }
}

/// One test's tile: its latest value, and how many it has.
public struct LabTile: Sendable, Hashable, Identifiable {
    public var marker: LabMarker
    public var latest: LabEntry
    public var count: Int
    /// Distinct sources among its values; shown, never combined.
    public var sourceCount: Int
    public var id: String { marker.id }
}

public struct LabSection: Sendable, Hashable, Identifiable {
    public var group: LabGroup
    public var tiles: [LabTile]
    public var id: String { group.rawValue }
}

public enum LabOverview {
    /// Sections in catalog order, tests in catalog order within each.
    /// `excluding` leaves out groups shown elsewhere (body composition).
    public static func sections(_ entries: [LabEntry], excluding: Set<LabGroup> = []) -> [LabSection] {
        let order = Dictionary(LabCatalog.markers.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var tiles: [LabTile] = []
        for (id, values) in Dictionary(grouping: entries, by: \.markerID) {
            guard let marker = LabCatalog.marker(id), !excluding.contains(marker.group),
                  let latest = values.max(by: { ($0.date, $0.id) < ($1.date, $1.id) }) else { continue }
            tiles.append(LabTile(marker: marker, latest: latest, count: values.count,
                                 sourceCount: Set(values.map(\.source.label)).count))
        }
        return LabGroup.allCases.compactMap { group in
            let inGroup = tiles.filter { $0.marker.group == group }
                .sorted { (order[$0.marker.id] ?? .max) < (order[$1.marker.id] ?? .max) }
            return inGroup.isEmpty ? nil : LabSection(group: group, tiles: inGroup)
        }
    }

    /// Every value of one test, newest first, each with its own source.
    public static func history(_ entries: [LabEntry], markerID: String) -> [LabEntry] {
        entries.filter { $0.markerID == markerID }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    /// "1 value" / "4 values" / "4 values · 2 sources".
    public static func countText(_ tile: LabTile) -> String {
        let n = tile.count == 1 ? "1 value" : "\(tile.count) values"
        return tile.sourceCount > 1 ? "\(n) · \(tile.sourceCount) sources" : n
    }
}
