import Foundation

// Simple, explainable checks on a photo's pixels, so that when reading goes
// badly ALBERT can say why in plain words and suggest a better photo. These
// never block anything and never judge the document's content.

public enum CaptureIssue: String, Sendable, CaseIterable, Identifiable {
    case glare, dark, blurry, lowContrast, screenPattern
    public var id: String { rawValue }

    /// What the person sees.
    public var title: String {
        switch self {
        case .glare: "Bright glare"
        case .dark: "Too dark"
        case .blurry: "Out of focus"
        case .lowContrast: "Faint or washed out"
        case .screenPattern: "Stripes from a screen"
        }
    }

    public var tip: String {
        switch self {
        case .glare: "Tilt the phone slightly or turn off overhead lights so no bright patch sits on the numbers."
        case .dark: "Move to brighter, even light or turn the screen brightness up before taking the photo."
        case .blurry: "Hold steady, tap the numbers to focus, and keep the phone a little further back."
        case .lowContrast: "Fill the frame with the document and avoid shooting through glass or plastic."
        case .screenPattern: "Photos of a screen pick up stripes. Step back a little and zoom in, or tilt the phone slightly; a printout or the device's own PDF reads better."
        }
    }
}

public struct CaptureMetrics: Equatable, Sendable {
    /// Mean brightness, 0…255.
    public var mean: Double
    /// Standard deviation of brightness (contrast).
    public var spread: Double
    /// Share of pixels that are fully blown out (≥ 253).
    public var clipped: Double
    /// Brightness range between the darkest and brightest 1% of pixels.
    public var range: Double
    /// Mean absolute Laplacian: higher is sharper.
    public var sharpness: Double
}

public enum CaptureQuality {
    // Thresholds were set against fictional test images (a sharp scan, a
    // blurred and tilted one, a dim one, one with a blown-out patch). They
    // are only used to explain a weak reading, never to refuse one.
    public static let darkBelow = 80.0
    public static let lowContrastRangeBelow = 90.0
    public static let glareAbove = 0.02
    public static let blurryBelow = 2.2
    /// Fine interference from photographing a display makes nearly every
    /// pixel an edge; real text photos stay far below this.
    public static let screenPatternAbove = 40.0

    /// `gray` is row-major 8-bit luminance, ideally about 768 px on the long side.
    public static func metrics(gray: [UInt8], width: Int, height: Int) -> CaptureMetrics {
        let n = Double(gray.count)
        guard n > 0, width > 2, height > 2 else { return CaptureMetrics(mean: 0, spread: 0, clipped: 0, range: 0, sharpness: 0) }
        var sum = 0.0, sq = 0.0, clip = 0.0
        var histogram = [Int](repeating: 0, count: 256)
        for v in gray {
            let d = Double(v)
            sum += d; sq += d * d
            if v >= 253 { clip += 1 }
            histogram[Int(v)] += 1
        }
        func percentile(_ p: Double) -> Int {
            let target = Int(n * p); var acc = 0
            for (i, c) in histogram.enumerated() { acc += c; if acc > target { return i } }
            return 255
        }
        let range = Double(percentile(0.99) - percentile(0.01))
        let mean = sum / n
        let spread = max(0, sq / n - mean * mean).squareRoot()
        var lap = 0.0
        var count = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let i = y * width + x
                let c = 4 * Int(gray[i])
                let l = c - Int(gray[i - 1]) - Int(gray[i + 1]) - Int(gray[i - width]) - Int(gray[i + width])
                lap += Double(abs(l)); count += 1
            }
        }
        return CaptureMetrics(mean: mean, spread: spread, clipped: clip / n, range: range, sharpness: lap / max(count, 1))
    }

    public static func issues(_ m: CaptureMetrics) -> [CaptureIssue] {
        var out: [CaptureIssue] = []
        if m.sharpness > screenPatternAbove { out.append(.screenPattern) }
        if m.clipped > glareAbove { out.append(.glare) }
        if m.mean < darkBelow { out.append(.dark) }
        // A dark photo also looks soft and flat; say the root cause once.
        if m.sharpness < blurryBelow && !out.contains(.dark) { out.append(.blurry) }
        if m.range < lowContrastRangeBelow && !out.contains(.dark) { out.append(.lowContrast) }
        return out
    }

    public static func assess(gray: [UInt8], width: Int, height: Int) -> [CaptureIssue] {
        issues(metrics(gray: gray, width: width, height: height))
    }
}
