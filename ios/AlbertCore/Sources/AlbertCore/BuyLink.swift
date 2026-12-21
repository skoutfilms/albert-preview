import Foundation

/// The person's own link to where they buy a supplement or medication, kept
/// in their record like a note. ALBERT never picks a store, never adds a
/// link of its own, never earns from one and never says when to buy: it
/// keeps the link and opens it when the person taps it.
public enum BuyLink {
    /// A web address as typed or pasted, as a link that opens in Safari.
    /// "example.com/…" gains https://. Nil for anything that isn't an
    /// ordinary web page (no host, spaces, or another scheme such as
    /// javascript: or file:).
    public static func normalize(_ text: String) -> URL? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !t.contains(where: \.isWhitespace) else { return nil }
        let lower = t.lowercased()
        let withScheme: String
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            withScheme = t
        } else if lower.contains("://") || lower.hasPrefix("javascript:") || lower.hasPrefix("data:")
                    || lower.hasPrefix("mailto:") || lower.hasPrefix("tel:") {
            return nil
        } else {
            withScheme = "https://" + t
        }
        guard let url = URL(string: withScheme), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".")
        else { return nil }
        return url
    }

    /// "example.com" for https://www.example.com/…
    public static func site(_ url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// What the button says: the person's own label, else the site.
    public static func title(label: String, url: URL) -> String {
        let l = label.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Buy again · " + (l.isEmpty ? site(url) : l)
    }
}
