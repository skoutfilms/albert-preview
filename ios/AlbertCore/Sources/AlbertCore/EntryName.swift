import Foundation

/// The name a person gives an entry is theirs, exactly as typed. This only
/// offers a tidier spelling when a long word was typed in capitals
/// ("RETATRUTIDE / Elora" → "Retatrutide / Elora"). Short capitals such as
/// BPC-157, TB-500, GHK-Cu or NAD+ are left alone.
public enum EntryName {
    /// The offered spelling, or nil when there's nothing to tidy.
    public static func tidied(_ name: String) -> String? {
        var out = ""
        var word = ""
        func flush() {
            let letters = word.filter(\.isLetter)
            if letters.count >= 5, letters == letters.uppercased(), !word.contains(where: \.isNumber) {
                out += word.prefix(1) + word.dropFirst().lowercased()
            } else {
                out += word
            }
            word = ""
        }
        for ch in name {
            if ch.isLetter || ch.isNumber { word.append(ch) } else { flush(); out.append(ch) }
        }
        flush()
        let trimmed = out.trimmingCharacters(in: .whitespaces)
        return trimmed == name.trimmingCharacters(in: .whitespaces) ? nil : trimmed
    }
}
