import Foundation

/// One ingredient of a blend, as the user entered it.
///
/// A blend is a single entry with a list of components. Logging it creates one
/// record at one site, never one record per component. The amount is kept as a
/// decimal string so it survives storage and backup exactly.
public struct BlendComponent: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var amount: String
    public var unit: String

    public init(id: UUID = UUID(), name: String, amount: String, unit: String) {
        self.id = id
        self.name = name
        self.amount = amount
        self.unit = unit
    }

    public var decimal: Decimal? { BackupCodec.parseAmount(amount) }

    /// "Fictional X 5 mg"
    public var summary: String { "\(name) \(amount) \(unit)" }
}

extension Array where Element == BlendComponent {
    /// "Fictional X 5 mg; Fictional Y 10 mg"
    public var summary: String { map(\.summary).joined(separator: "; ") }
}
