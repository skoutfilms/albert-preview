import Foundation

/// A vial the person mixed or opened, and what their own entries have drawn
/// from it. Conversion and arithmetic only, always from the strength the
/// person entered and reviewed: ALBERT never suggests a dose, a volume or
/// when to mix a new vial, and never reads a strength out of a note.
public enum VialMath {
    /// What is in the vial, as the person entered it.
    public struct Strength: Equatable, Sendable {
        /// The total amount in the vial, in `unit` (mg, mcg or IU).
        public let amount: Decimal
        public let unit: String
        /// The liquid it is in: water added to a powder, or a ready-made
        /// liquid's volume.
        public let volumeML: Decimal
        /// True when the person entered the strength per mL (a ready-made
        /// liquid) rather than mixing a powder.
        public let readyMade: Bool

        public init(amount: Decimal, unit: String, volumeML: Decimal, readyMade: Bool = false) {
            self.amount = amount; self.unit = unit; self.volumeML = volumeML; self.readyMade = readyMade
        }

        /// A ready-made liquid: "200 mg per mL, 10 mL".
        public static func perML(_ perML: Decimal, unit: String, volumeML: Decimal) -> Strength {
            Strength(amount: perML * volumeML, unit: unit, volumeML: volumeML, readyMade: true)
        }

        public var isUsable: Bool { amount > 0 && volumeML > 0 && VialMath.isVialUnit(unit) }
        public var perML: Decimal { volumeML > 0 ? amount / volumeML : 0 }
    }

    /// The units a vial's contents can be entered in.
    public static let vialUnits = ["mg", "mcg", "IU"]
    /// Marks on a U-100 insulin syringe per mL.
    public static let syringeUnitsPerML: Decimal = 100

    public static func isVialUnit(_ unit: String) -> Bool {
        vialUnits.contains(UnitText.display(unit))
    }

    /// mcg per one of `unit`, for mass units only.
    static func mcgPer(_ unit: String) -> Decimal? {
        switch UnitText.display(unit) {
        case "mcg": 1
        case "mg": 1000
        case "g": 1_000_000
        default: nil
        }
    }

    /// A dose as an amount of what's in the vial, in the vial's unit. Nil
    /// when the dose's unit can't be tied to the vial (pills, or IU against
    /// a vial entered in mg).
    public static func amountInVial(_ amount: Decimal, unit: String, _ s: Strength) -> Decimal? {
        guard s.isUsable else { return nil }
        let u = UnitText.display(unit)
        if u == "mL" { return amount * s.perML }
        if UnitText.isSyringeUnit(unit) { return amount / syringeUnitsPerML * s.perML }
        if u == UnitText.display(s.unit) { return amount }
        if let from = mcgPer(u), let to = mcgPer(s.unit) { return amount * from / to }
        return nil
    }

    /// The liquid a dose is, in mL. Nil when it can't be tied to the vial.
    public static func millilitres(_ amount: Decimal, unit: String, _ s: Strength) -> Decimal? {
        let u = UnitText.display(unit)
        if u == "mL" { return amount }
        if UnitText.isSyringeUnit(unit) { return amount / syringeUnitsPerML }
        guard let a = amountInVial(amount, unit: unit, s), s.perML > 0 else { return nil }
        return a / s.perML
    }

    // MARK: Counting down

    public struct Entry: Sendable {
        public let amount: Decimal?
        public let unit: String
        public let takenAt: Date
        public init(amount: Decimal?, unit: String, takenAt: Date) {
            self.amount = amount; self.unit = unit; self.takenAt = takenAt
        }
    }

    public struct Result: Equatable, Sendable {
        public let strength: Strength
        /// Drawn, in the vial's unit, added up from entries since it was mixed.
        public let used: Decimal
        public var left: Decimal { max(0, strength.amount - used) }
        public var leftML: Decimal { strength.perML > 0 ? left / strength.perML : 0 }
        public let counted: Int
        /// Entries since mixing that couldn't be tied to the vial.
        public let notCounted: Int
        /// The newest counted entry as logged ("250 mcg"), and in vial units.
        public let lastDoseText: String?
        public let lastDose: Decimal?
        /// Whole doses `left` holds at the last logged dose, or nil.
        public let dosesLeft: Int?
    }

    public static func count(_ s: Strength, mixedAt: Date, entries: [Entry], now: Date) -> Result {
        let since = entries.filter { $0.takenAt >= mixedAt && $0.takenAt <= now }
        var used: Decimal = 0
        var counted: [(Entry, Decimal)] = []
        for e in since {
            guard let a = e.amount, let inVial = amountInVial(a, unit: e.unit, s) else { continue }
            used += inVial
            counted.append((e, inVial))
        }
        let last = counted.max { $0.0.takenAt < $1.0.takenAt }
        let left = max(0, s.amount - used)
        var dosesLeft: Int?
        if let d = last?.1, d > 0 { dosesLeft = whole(left / d) }
        return Result(strength: s, used: used, counted: counted.count, notCounted: since.count - counted.count,
                      lastDoseText: last.map { "\(plain($0.0.amount ?? 0)) \(UnitText.display($0.0.unit))" },
                      lastDose: last?.1, dosesLeft: dosesLeft)
    }

    // MARK: Words

    /// "5 mg mixed with 2 mL · 2.5 mg per mL", or for a ready-made liquid
    /// "10 mL at 200 mg per mL".
    public static func strengthLine(_ s: Strength) -> String {
        let per = "\(plain(s.perML)) \(UnitText.display(s.unit)) per mL"
        if s.readyMade { return "\(plain(s.volumeML)) mL at \(per)" }
        return "\(plain(s.amount)) \(UnitText.display(s.unit)) mixed with \(plain(s.volumeML)) mL · \(per)"
    }

    /// The vial as the person entered it, for "by your vial entry of …".
    static func source(_ s: Strength) -> String {
        s.readyMade ? "\(plain(s.perML)) \(UnitText.display(s.unit)) per mL"
                    : "\(plain(s.amount)) \(UnitText.display(s.unit)) in \(plain(s.volumeML)) mL"
    }

    /// A dose shown the other ways: "250 mcg is 0.1 mL, 10 units on a U-100
    /// syringe, by your vial entry of 5 mg in 2 mL." Nil when it can't be tied.
    public static func drawLine(_ amount: Decimal, unit: String, _ s: Strength) -> String? {
        guard amount > 0, let ml = millilitres(amount, unit: unit, s),
              let inVial = amountInVial(amount, unit: unit, s) else { return nil }
        let units = ml * syringeUnitsPerML
        let mass = massText(inVial, s.unit)
        let mlText = "\(plain(ml, scale: 3)) mL"
        let unitsText = "\(plain(units, scale: 1)) \(units == 1 ? "unit" : "units") on a U-100 syringe"
        let typed: String
        let rest: String
        if UnitText.display(unit) == "mL" {
            typed = mlText; rest = "\(mass), \(unitsText)"
        } else if UnitText.isSyringeUnit(unit) {
            typed = "\(plain(amount, scale: 1)) \(amount == 1 ? "unit" : "units") on a U-100 syringe"; rest = "\(mlText), \(mass)"
        } else {
            typed = "\(plain(amount)) \(UnitText.display(unit))"; rest = "\(mlText), \(unitsText)"
        }
        return "\(typed) is \(rest), by your vial entry of \(source(s))."
    }

    /// "About 3.5 mg left (1.4 mL) by your entries since Dec 2, 2026."
    public static func leftLine(_ r: Result, mixedAt: Date, zone: TimeZone) -> String {
        let since = mixedAt.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone))
        if r.used > r.strength.amount {
            return "Your entries since \(since) add up to \(massText(r.used, r.strength.unit)), more than the \(massText(r.strength.amount, r.strength.unit)) in the vial."
        }
        if r.left == 0 { return "None left by your entries since \(since)." }
        return "About \(massText(r.left, r.strength.unit)) left (\(plain(r.leftML, scale: 2)) mL) by your entries since \(since)."
    }

    /// "At your last logged dose of 250 mcg, that's about 14 doses."
    public static func dosesLine(_ r: Result) -> String? {
        guard let d = r.dosesLeft, let text = r.lastDoseText, r.left > 0 else { return nil }
        return "At your last logged dose of \(text), that's about \(d) \(d == 1 ? "dose" : "doses")."
    }

    public static func notCountedLine(_ r: Result) -> String? {
        guard r.notCounted > 0 else { return nil }
        return "\(r.notCounted) \(r.notCounted == 1 ? "entry" : "entries") since then \(r.notCounted == 1 ? "isn't" : "aren't") counted: no amount, or a unit that can't be tied to \(UnitText.display(r.strength.unit))."
    }

    /// The note the person asked for on Home, once the doses left reach the
    /// number they chose. Nil when they chose none or it isn't reached.
    public static func notice(name: String, _ r: Result, noticeAtDoses: Int) -> String? {
        guard noticeAtDoses > 0, r.counted > 0 else { return nil }
        if r.left == 0 { return "\(name): none left in the vial by your entries." }
        guard let d = r.dosesLeft, d <= noticeAtDoses else { return nil }
        return "\(name): about \(d) \(d == 1 ? "dose" : "doses") left in the vial by your entries."
    }

    // MARK: Numbers

    /// mg under 1 reads in mcg, mcg of 1000 or more reads in mg.
    static func massText(_ amount: Decimal, _ unit: String) -> String {
        let u = UnitText.display(unit)
        if u == "mg", amount > 0, amount < 1 { return "\(plain(amount * 1000)) mcg" }
        if u == "mcg", amount >= 1000 { return "\(plain(amount / 1000)) mg" }
        return "\(plain(amount)) \(u)"
    }

    static func plain(_ d: Decimal, scale: Int16 = 2) -> String {
        NSDecimalNumber(decimal: d).rounding(accordingToBehavior:
            NSDecimalNumberHandler(roundingMode: .plain, scale: scale, raiseOnExactness: false, raiseOnOverflow: false,
                                   raiseOnUnderflow: false, raiseOnDivideByZero: false)).stringValue
    }

    static func whole(_ d: Decimal) -> Int {
        Int(truncating: NSDecimalNumber(decimal: d).rounding(accordingToBehavior:
            NSDecimalNumberHandler(roundingMode: .down, scale: 0, raiseOnExactness: false, raiseOnOverflow: false,
                                   raiseOnUnderflow: false, raiseOnDivideByZero: false)))
    }
}
