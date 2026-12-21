import Foundation

// What people call their peptides: nicknames, short forms, brand names,
// spellings dictation produces, and named blends. Names only: no doses,
// claims or sources of supply. Compiled from community usage (AI-assisted research,
// 2026-11-24), checked by hand. A question that says "Reta" finds an entry
// named "Retatrutide"; "Wolverine" finds a Wolverine entry, or BPC-157 and
// TB-500; a name that could mean two things finds both and says so.
// The research behind the list: docs/peptide-names.md.

public struct PeptideName: Sendable {
    public let canonical: String
    /// Lowercase; the canonical name is included.
    public let aliases: [String]
    /// For a named blend, the canonical names of its parts.
    public let parts: [String]
    /// Aliases that also mean something else; matched, and said so.
    public let ambiguous: [String]
}

public enum PeptideNames {
    public static let all: [PeptideName] = [
        .init(canonical: "Retatrutide", aliases: ["retatrutide", "reta", "reta true tide", "reh tat tru tide", "rita", "glp-3", "glp3", "triple g", "reta-true-tide", "triple agonist"], parts: [], ambiguous: ["rita"]),
        .init(canonical: "Eloralintide", aliases: ["eloralintide", "elora", "eloral", "elo"], parts: [], ambiguous: ["elo"]),
        .init(canonical: "Tirzepatide", aliases: ["tirzepatide", "tirz", "terzepatide", "mounjaro", "zepbound", "tz"], parts: [], ambiguous: []),
        .init(canonical: "Semaglutide", aliases: ["semaglutide", "sema", "ozempic", "wegovy", "rybelsus"], parts: [], ambiguous: []),
        .init(canonical: "BPC-157", aliases: ["bpc-157", "bpc157", "bpc 157", "bpc", "body protection compound", "bpc one five seven"], parts: [], ambiguous: []),
        .init(canonical: "TB-500", aliases: ["tb-500", "tb500", "tb 500", "tb", "thymosin beta-4 fragment", "tb4 fragment", "thymosin beta 4"], parts: [], ambiguous: ["tb"]),
        .init(canonical: "Wolverine", aliases: ["wolverine", "wolverine stack", "wolverine blend", "bpc/tb", "bpc + tb"], parts: ["BPC-157", "TB-500"], ambiguous: []),
        .init(canonical: "GLOW", aliases: ["glow", "glow blend", "glow stack", "glow peptide"], parts: ["GHK-Cu", "BPC-157", "TB-500"], ambiguous: ["glow"]),
        .init(canonical: "KLOW", aliases: ["klow", "klow blend", "klow stack"], parts: ["GHK-Cu", "BPC-157", "TB-500", "KPV"], ambiguous: []),
        .init(canonical: "GHK-Cu", aliases: ["ghk-cu", "ghk cu", "ghkcu", "copper peptide", "ghk copper", "copper"], parts: [], ambiguous: ["copper"]),
        .init(canonical: "Tesamorelin", aliases: ["tesamorelin", "tesa", "egrifta"], parts: [], ambiguous: []),
        .init(canonical: "CJC-1295", aliases: ["cjc-1295", "cjc1295", "cjc 1295", "cjc", "cjc with dac", "cjc without dac", "mod grf"], parts: [], ambiguous: ["cjc"]),
        .init(canonical: "Ipamorelin", aliases: ["ipamorelin", "ipa", "ipam"], parts: [], ambiguous: []),
        .init(canonical: "CJC/Ipa", aliases: ["cjc/ipa", "cjc ipa", "cjc + ipa", "cjc-ipa"], parts: ["CJC-1295", "Ipamorelin"], ambiguous: []),
        .init(canonical: "MOTS-c", aliases: ["mots-c", "motsc", "mots c", "mots"], parts: [], ambiguous: []),
        .init(canonical: "KPV", aliases: ["kpv"], parts: [], ambiguous: []),
        .init(canonical: "PT-141", aliases: ["pt-141", "pt141", "pt 141", "bremelanotide", "vyleesi"], parts: [], ambiguous: []),
        .init(canonical: "Melanotan II", aliases: ["melanotan ii", "melanotan 2", "mt2", "mt-2", "melanotan"], parts: [], ambiguous: ["melanotan"]),
        .init(canonical: "Epitalon", aliases: ["epitalon", "epithalon", "epithalone"], parts: [], ambiguous: []),
        .init(canonical: "SS-31", aliases: ["ss-31", "ss31", "elamipretide", "bendavia"], parts: [], ambiguous: []),
        .init(canonical: "5-Amino-1MQ", aliases: ["5-amino-1mq", "5 amino 1mq", "5amino1mq", "1mq", "5-amino"], parts: [], ambiguous: []),
        .init(canonical: "AOD-9604", aliases: ["aod-9604", "aod9604", "aod 9604", "aod"], parts: [], ambiguous: []),
        .init(canonical: "Sermorelin", aliases: ["sermorelin", "serm"], parts: [], ambiguous: []),
        .init(canonical: "MK-677", aliases: ["mk-677", "mk677", "mk 677", "ibutamoren", "mk"], parts: [], ambiguous: ["mk"]),
        .init(canonical: "Selank", aliases: ["selank"], parts: [], ambiguous: []),
        .init(canonical: "Semax", aliases: ["semax"], parts: [], ambiguous: []),
        .init(canonical: "Thymosin Alpha-1", aliases: ["thymosin alpha-1", "thymosin alpha 1", "ta1", "tα1"], parts: [], ambiguous: []),
        .init(canonical: "Cagrilintide", aliases: ["cagrilintide", "cagri"], parts: [], ambiguous: []),
        .init(canonical: "CagriSema", aliases: ["cagrisema", "cagri sema", "cagri-sema"], parts: ["Cagrilintide", "Semaglutide"], ambiguous: []),
        .init(canonical: "NAD+", aliases: ["nad+", "nad", "nad plus", "nicotinamide adenine dinucleotide"], parts: [], ambiguous: []),
    ]

    /// Letters and digits only: "BPC-157" → "bpc157", "GHK-Cu" → "ghkcu".
    public static func compact(_ s: String) -> String { String(s.lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// Each alias, as a question would hold it (lowercase, punctuation as spaces).
    static let byAlias: [String: PeptideName] = {
        var out: [String: PeptideName] = [:]
        for n in all {
            for a in n.aliases {
                let key = normalise(a)
                // A blend's own aliases ("bpc/tb") never replace a single compound's.
                if out[key] == nil || out[key]!.parts.count > n.parts.count { out[key] = n }
            }
        }
        return out
    }()

    static func normalise(_ s: String) -> String {
        String(s.lowercased().map { $0.isLetter || $0.isNumber || $0 == "+" ? $0 : " " })
            .split(separator: " ").joined(separator: " ")
    }

    /// Aliases of more than one word, longest first, to be read as one name.
    public static let phrases: [String] = Array(Set(byAlias.keys.filter { $0.contains(" ") })).sorted { $0.count > $1.count }

    public static func entry(for term: String) -> PeptideName? { byAlias[normalise(term)] }

    /// What a record's text must contain, any one of them, for `term` to match:
    /// the word itself, the full name, and for a blend each of its parts
    /// (people log a blend as one entry, or its parts separately).
    public static func needles(for term: String) -> [[String]] {
        let own = [[compact(term)]]
        guard let e = entry(for: term) else { return own }
        // Other names for it, except ones that also mean something else: asking
        // for "GHK-Cu" never brings in a supplement merely named "copper".
        let others = e.aliases.filter { $0.count >= 4 && !e.ambiguous.contains($0) }
        var out = own + [[compact(e.canonical)]] + others.map { [compact($0)] }
        out += e.parts.map { [compact($0)] }
        return out
    }

    /// Does this record text (from `RecordItem.searchText`) mention `term`?
    public static func matches(_ term: String, in text: String) -> Bool {
        if text.contains(term) { return true }
        let flat = compact(text)
        return needles(for: term).contains { group in group.allSatisfy { !$0.isEmpty && flat.contains($0) } }
    }

    /// How the term was read, for the "Read as" chip; nil when it is not a known name.
    public static func meaning(of term: String) -> String? {
        guard let e = entry(for: term), compact(term) != compact(e.canonical) || !e.parts.isEmpty else { return nil }
        let name = e.parts.isEmpty ? e.canonical : "\(e.canonical) (\(e.parts.joined(separator: " + ")))"
        return e.ambiguous.map(normalise).contains(normalise(term)) ? "\(name), or anything named “\(term)”" : name
    }
}
