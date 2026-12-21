import AlbertCore
import PDFKit
import QuickLook
import SwiftData
import SwiftUI
import UIKit
import Vision

// "Find values in this file": on-device text recognition, then a review
// screen. Extracted candidates → the person's selection → confirmed records
// with provenance. Nothing is written until "Add Selected to My Records".
// No network, no model download, no medical interpretation.

/// What reading a file produced, before anything is proposed.
struct ReadOutcome {
    /// Recognised lines from every page read so far (first pass).
    var lines: [RecognizedLine] = []
    /// A second reading of a photo with contrast enhanced, when the first was weak.
    var enhancedLines: [RecognizedLine] = []
    /// Pages read so far, always from page 1.
    var pagesRead = 0
    var pageCount = 0
    /// Pages whose text came straight from the PDF (no recognition needed).
    var textLayerPages = 0
    /// What the photo itself looked like, for plain-language tips.
    var issues: [CaptureIssue] = []
    /// The second reading used the page cut out of the photo and squared up.
    var flattened = false

    var hadTextLayer: Bool { textLayerPages > 0 && textLayerPages == pagesRead }
    var usedSecondPass: Bool { !enhancedLines.isEmpty }

    /// Both passes combined: for each value, the clearer reading wins.
    var result: ExtractionResult {
        let first = DocumentExtractor.extract(recognized: lines)
        return enhancedLines.isEmpty ? first : DocumentExtractor.merge(first, DocumentExtractor.extract(recognized: enhancedLines))
    }

    /// Lab values, read from the same text.
    var labs: LabReading {
        let first = LabExtractor.extract(recognized: lines)
        return enhancedLines.isEmpty ? first : LabExtractor.merge(first, LabExtractor.extract(recognized: enhancedLines))
    }
}

/// Reads the text in an image or PDF pages, on this iPhone.
@MainActor
enum TextReader {
    /// Pages read per batch; more can be read on request.
    static let pagesPerBatch = 4
    /// Long side of the grey copy used for the capture-quality checks.
    static let qualityPixels = 768.0

    /// Reads a photo, or the next batch of PDF pages after `previous`.
    static func read(_ attachment: RecordAttachment, continuing previous: ReadOutcome = ReadOutcome()) async -> ReadOutcome {
        guard let data = AttachmentStore.data(for: attachment) else { return previous }
        return await read(data: data, isPDF: attachment.type.conforms(to: .pdf), continuing: previous)
    }

    /// `thorough: false` skips the second, cleaned-up reading of a photo
    /// (indexing for search needs the words, not every value read twice).
    static func read(data: Data, isPDF: Bool, continuing previous: ReadOutcome = ReadOutcome(),
                     thorough: Bool = true) async -> ReadOutcome {
        var out = previous
        if isPDF, let pdf = PDFDocument(data: data) {
            out.pageCount = pdf.pageCount
            let end = min(pdf.pageCount, out.pagesRead + pagesPerBatch)
            for i in out.pagesRead..<end {
                guard let page = pdf.page(at: i) else { continue }
                // A page with real text is read directly; a scanned page is rendered and recognised.
                if let text = page.string, text.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 {
                    out.lines += text.components(separatedBy: .newlines).map { RecognizedLine($0) }
                    out.textLayerPages += 1
                } else {
                    let box = page.bounds(for: .mediaBox)
                    let scale = 2000 / max(box.width, box.height)
                    if let cg = page.thumbnail(of: CGSize(width: box.width * scale, height: box.height * scale), for: .mediaBox).cgImage {
                        let image = CIImage(cgImage: cg)
                        if out.issues.isEmpty { out.issues = quality(image) }
                        out.lines += await recognise(image)
                    }
                }
            }
            out.pagesRead = end
            return out
        }
        // Photos: honour the rotation flag the camera stored, so a sideways shot reads upright.
        guard let ui = UIImage(data: data), let cg = ui.cgImage else { return out }
        let image = CIImage(cgImage: cg).oriented(CGImagePropertyOrientation(ui.imageOrientation))
        out.pageCount = 1; out.pagesRead = 1
        out.issues = quality(image)
        out.lines = await recognise(image)
        guard thorough else { return out }
        // A second reading on a cleaned-up copy: the page itself, cut out of
        // the photo and squared up when it was taken at an angle or on a
        // table, then evened out. A weak first reading of a well-framed photo
        // gets the evened-out copy alone.
        // A page seen at an angle is always read a second time, squared up.
        let page = flattened(image)
        if page != nil || wantsSecondPass(out.lines) {
            out.flattened = page != nil
            out.enhancedLines = await recognise(enhanced(page ?? image, issues: out.issues))
        }
        return out
    }

    /// Weak when the weight reading was weak, or any lab value or scan number is hard to read.
    static func wantsSecondPass(_ lines: [RecognizedLine]) -> Bool {
        DocumentExtractor.wantsSecondPass(DocumentExtractor.extract(recognized: lines))
            || LabExtractor.extract(recognized: lines).candidates.contains { $0.needsCareCheck }
    }

    /// The page in a photo, squared up, when the photo shows the page at an
    /// angle or with background around it. Nil when the page already fills
    /// the frame or no page edge is clear; the photo is then read as it is.
    nonisolated static func flattened(_ image: CIImage) -> CIImage? {
        let request = VNDetectDocumentSegmentationRequest()
        // Where page detection is unavailable, the largest clear rectangle stands in.
        let rectangles = VNDetectRectanglesRequest()
        rectangles.minimumConfidence = 0.6
        rectangles.minimumAspectRatio = 0.3
        rectangles.quadratureTolerance = 35
        rectangles.minimumSize = 0.3
        let handler = VNImageRequestHandler(ciImage: image)
        try? handler.perform([request])
        var found: VNRectangleObservation? = request.results?.first.flatMap { $0.confidence >= 0.6 ? $0 : nil }
        if found == nil {
            try? handler.perform([rectangles])
            found = rectangles.results?.max { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }
        }
        guard let page = found else { return nil }
        let area = page.boundingBox.width * page.boundingBox.height
        guard area >= 0.2, area <= 0.9 else { return nil }
        let e = image.extent
        func point(_ p: CGPoint) -> CIVector { CIVector(x: e.minX + p.x * e.width, y: e.minY + p.y * e.height) }
        return image.applyingFilter("CIPerspectiveCorrection", parameters: [
            "inputTopLeft": point(page.topLeft), "inputTopRight": point(page.topRight),
            "inputBottomLeft": point(page.bottomLeft), "inputBottomRight": point(page.bottomRight),
        ])
    }

    /// Greyscale, more contrast; brightened if dark; softened if a screen's
    /// stripes are present (they read as noise), otherwise lightly sharpened.
    static func enhanced(_ image: CIImage, issues: [CaptureIssue]) -> CIImage {
        var img = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.35])
        if issues.contains(.dark) {
            img = img.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: 1.2])
        }
        if issues.contains(.screenPattern) {
            img = img.clampedToExtent().applyingGaussianBlur(sigma: 1.4).cropped(to: image.extent)
        } else {
            img = img.applyingFilter("CIUnsharpMask", parameters: [kCIInputRadiusKey: 2.0, kCIInputIntensityKey: 0.6])
        }
        return img
    }

    /// Grey pixels at ~768 px for `CaptureQuality`.
    static func quality(_ image: CIImage) -> [CaptureIssue] {
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return [] }
        let s = qualityPixels / max(extent.width, extent.height)
        let w = max(3, Int(extent.width * s)), h = max(3, Int(extent.height * s))
        let scaled = image.transformed(by: CGAffineTransform(scaleX: s, y: s))
        let ctx = CIContext(options: [.workingColorSpace: NSNull()])
        guard let cg = ctx.createCGImage(scaled, from: CGRect(x: scaled.extent.minX, y: scaled.extent.minY, width: CGFloat(w), height: CGFloat(h))) else { return [] }
        var px = [UInt8](repeating: 0, count: w * h)
        guard let gray = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                   space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return [] }
        gray.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return CaptureQuality.assess(gray: px, width: w, height: h)
    }

    /// Vision's text recogniser runs entirely on the device.
    private nonisolated static func recognise(_ image: CIImage) async -> [RecognizedLine] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
                // Top to bottom, then left to right, so labels precede their values.
                let ordered = observations.sorted {
                    abs($0.boundingBox.midY - $1.boundingBox.midY) > 0.01
                        ? $0.boundingBox.midY > $1.boundingBox.midY
                        : $0.boundingBox.minX < $1.boundingBox.minX
                }
                continuation.resume(returning: ordered.compactMap { o in
                    o.topCandidates(1).first.map { RecognizedLine($0.string, confidence: Double($0.confidence)) }
                })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            do {
                try VNImageRequestHandler(ciImage: image).perform([request])
            } catch {
                continuation.resume(returning: [])
            }
        }
    }
}

extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// One proposal as the person edits it before deciding.
struct ProposalRow: Identifiable {
    let candidate: ExtractedCandidate
    var include: Bool
    var value: String
    var unit: String
    /// A value from this file of this kind is already in the records.
    var alreadyAdded: Bool
    var id: String { candidate.id }
    var edited: Bool { value != candidate.value || unit != candidate.unit }
    var isValid: Bool { (Double(value) ?? 0) > 0 }
}

/// One lab value as the person edits it before deciding.
struct LabProposalRow: Identifiable {
    let candidate: LabCandidate
    var include: Bool
    var value: String
    var unit: String
    var comparator: String
    /// This test from this file is already in the records.
    var alreadyAdded: Bool
    var id: String { candidate.id }
    var edited: Bool { value != candidate.value || unit != candidate.unit || comparator != candidate.comparator }
    var isValid: Bool { Double(value) != nil && !unit.trimmingCharacters(in: .whitespaces).isEmpty }
    var display: String { LabValueText.display(value: value, comparator: comparator, unit: unit) }
}

/// "Review what ALBERT found." The confirmation gate between a document and
/// the person's records.
struct ExtractionReviewView: View {
    let attachment: RecordAttachment

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var sources: [WeightSource]
    @Query private var measurements: [BodyMeasurement]
    @Query private var weights: [WeightEntry]
    @Query private var labValues: [LabValue]

    @State private var reading = true
    @State private var outcome = ReadOutcome()
    @State private var result: ExtractionResult?
    @State private var rows: [ProposalRow] = []
    @State private var labs = LabReading()
    @State private var labRows: [LabProposalRow] = []
    @State private var date = Date()
    @State private var note = ""
    /// What the last Add wrote, so the done state can list it and Undo can remove exactly it.
    @State private var added: AddedBatch?
    @State private var failed = false
    @State private var showText = false
    @State private var showDetails = false
    @State private var readingMore = false
    @State private var previewURL: URL?
    @FocusState private var focused: String?

    var body: some View {
        if let added {
            AddedView(batch: added, attachmentTitle: attachment.title,
                      onUndo: { undo(added) }, onDone: { dismiss() })
        } else {
            review
        }
    }

    private var review: some View {
        List {
            originalCard
            if reading {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Reading on this iPhone…").foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                summary
                stateNotice
                if !rows.isEmpty {
                    Section {
                        ForEach($rows) { $row in proposalRow($row) }
                    } header: {
                        Text(labRows.isEmpty ? "Found in this file" : "Body composition")
                    } footer: {
                        Text("Tick what is right. Tap a number to correct it first. Anything you leave unticked is ignored."
                             + (typeSize.isAccessibilitySize ? " Nothing is saved until you tap Add." : ""))
                    }
                }
                // Catalog values in three groups: more body composition, lab values, vitals.
                ForEach([RecordKind.measurement, .lab, .vital], id: \.self) { kind in
                    let indices = labRows.indices.filter { labRows[$0].candidate.marker.group.recordKind == kind }
                    if !indices.isEmpty {
                        Section {
                            ForEach(indices, id: \.self) { i in labRow($labRows[i]) }
                        } header: {
                            Text(catalogHeader(kind))
                        } footer: {
                            Text("Tick what is right. Tap a number or unit to correct it first."
                                 + (kind == .lab ? " Ranges and the lab's own flags are not copied." : "")
                                 + (typeSize.isAccessibilitySize ? " Nothing is saved until you tap Add." : ""))
                        }
                    }
                }
                if !rows.isEmpty || !labRows.isEmpty {
                    Section {
                        DatePicker(labRows.contains { $0.candidate.marker.group.recordKind == .lab } ? "Collected on" : "Measured on", selection: $date, in: ...clock.now,
                                   displayedComponents: .date)
                        TextField("Note (optional)", text: $note, axis: .vertical).lineLimit(1...3)
                    } footer: {
                        Text(dateSource.map { "Date read from: “\($0)”" } ?? "No date was found on the document, so check this one.")
                    }
                }
                if !outcome.lines.isEmpty {
                    // The first reading's text; a second, enhanced reading may have filled gaps.
                    Section {
                        DisclosureGroup("How ALBERT read this", isExpanded: $showDetails) {
                            readerDetails
                        }
                        DisclosureGroup("All text ALBERT read (\(outcome.lines.count) lines)", isExpanded: $showText) {
                            Text(outcome.lines.map(\.text).joined(separator: "\n"))
                                .font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        }
                    }
                }
            }
            Section {
                Label("ALBERT copies only the numbers you confirm. It does not judge them, compare them with ranges or suggest any change.",
                      systemImage: "hand.raised")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .albertList()
        .navigationTitle("Review values")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .keyboard) {
                HStack { Spacer(); Button("Done") { focused = nil } }
            }
        }
        .safeAreaInset(edge: .bottom) { primaryBar }
        .quickLookPreview($previewURL)
        .alert("Not added", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        } message: { Text("ALBERT could not save, so nothing was added. Try again.") }
        .task { await read() }
    }

    // MARK: Original

    private var originalCard: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                                                  : AnyLayout(HStackLayout(spacing: 14))
        return Section {
            layout {
                thumbnail
                    .frame(width: 64, height: 80)
                    .background(Theme.well)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(attachment.title).font(.headline)
                    Text(pagesLine).font(.caption).foregroundStyle(.secondary)
                    Button {
                        previewURL = AttachmentStore.shareURL(for: attachment)
                    } label: {
                        Label("Preview original", systemImage: "doc.viewfinder").font(.subheadline.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.accent)
                    .padding(.top, 2)
                }
            }
        }
    }

    @ViewBuilder private var thumbnail: some View {
        if attachment.isImage, let data = AttachmentStore.data(for: attachment), let ui = UIImage(data: data) {
            Image(uiImage: ui).resizable().scaledToFill()
        } else if attachment.type.conforms(to: .pdf), let data = AttachmentStore.data(for: attachment),
                  let page = PDFDocument(data: data)?.page(at: 0) {
            Image(uiImage: page.thumbnail(of: CGSize(width: 128, height: 160), for: .mediaBox)).resizable().scaledToFit()
        } else {
            Image(systemName: attachment.icon).font(.title).foregroundStyle(Theme.accent)
        }
    }

    private var pagesLine: String {
        if reading { return attachment.sizeText }
        var parts: [String] = []
        if outcome.pageCount > 1 {
            parts.append(outcome.pagesRead == 1 ? "Read page 1 of \(outcome.pageCount)" : "Read pages 1–\(outcome.pagesRead) of \(outcome.pageCount)")
        } else {
            parts.append(outcome.hadTextLayer ? "Read from the PDF's text" : "Read on this iPhone")
        }
        if outcome.usedSecondPass { parts.append("read twice for clarity") }
        return parts.joined(separator: " · ")
    }

    private var isWeak: Bool {
        guard let r = result else { return false }
        return (rows.isEmpty && labRows.isEmpty) || rows.contains { $0.candidate.needsCareCheck }
            || labRows.contains { $0.candidate.needsCareCheck }
            || (r.overallConfidence ?? 0) < DocumentExtractor.lowConfidenceBelow
    }

    private func catalogHeader(_ kind: RecordKind) -> String {
        let source = labs.provider.map { " · \($0)" } ?? ""
        switch kind {
        case .measurement: return (rows.isEmpty ? "Body composition" : "More from this scan") + source
        case .vital: return "Vitals"
        default: return "Lab values" + source
        }
    }

    /// Where the date came from: the collection date when lab values were found.
    private var dateSource: String? {
        labRows.isEmpty ? (result?.dateSource ?? labs.dateSource) : (labs.dateSource ?? result?.dateSource)
    }

    // MARK: Summary

    private var foundCount: Int { rows.count + labRows.count }
    private var clearIndices: (rows: [Int], labs: [Int]) {
        (rows.indices.filter { !rows[$0].candidate.needsCareCheck && rows[$0].isValid && !rows[$0].alreadyAdded },
         labRows.indices.filter { !labRows[$0].candidate.needsCareCheck && labRows[$0].isValid && !labRows[$0].alreadyAdded })
    }

    /// "Found 15 values · Quest Diagnostics", and one tap to tick every clear one.
    @ViewBuilder private var summary: some View {
        if foundCount > 0 {
            let clear = clearIndices
            let clearCount = clear.rows.count + clear.labs.count
            let allTicked = clearCount > 0 && clear.rows.allSatisfy { rows[$0].include } && clear.labs.allSatisfy { labRows[$0].include }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(foundCount == 1 ? "Found 1 value" : "Found \(foundCount) values").font(.headline)
                    Text(summaryDetail).font(.subheadline).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if clearCount > 1 {
                    Button {
                        withAnimation(.snappy) {
                            for i in clear.rows { rows[i].include = !allTicked }
                            for i in clear.labs { labRows[i].include = !allTicked }
                        }
                    } label: {
                        Label(allTicked ? "Untick the \(clearCount) clear values" : "Tick all \(clearCount) clear values",
                              systemImage: allTicked ? "circle" : "checkmark.circle")
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(Theme.accent)
                }
            } footer: {
                if clearCount > 1 && !allTicked {
                    Text("Values marked “Check carefully” are never ticked for you. Compare them with the original first.")
                }
            }
        }
    }

    private var summaryDetail: String {
        var parts: [String] = []
        if let p = labs.provider { parts.append(p) }
        if let d = labs.date ?? result?.date, let when = d.date(hour: 12, minute: 0, in: .current) {
            let isLab = labRows.contains { $0.candidate.marker.group.recordKind == .lab }
            parts.append("\(isLab ? "collected" : "dated") \(when.formatted(date: .abbreviated, time: .omitted))")
        }
        let careful = rows.filter(\.candidate.needsCareCheck).count + labRows.filter(\.candidate.needsCareCheck).count
        if careful > 0 { parts.append("\(careful) to check carefully") }
        return parts.isEmpty ? "Nothing is saved until you tap Add." : parts.joined(separator: " · ")
    }

    /// What the reader did, for checking a real document: how each page was
    /// read and how sure the reading was of each value.
    private var readerDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                detailLine("Pages", outcome.pageCount > 1 ? "\(outcome.pagesRead) of \(outcome.pageCount) read" : "1")
                detailLine("Text", outcome.hadTextLayer ? "from the PDF's own text"
                           : outcome.textLayerPages > 0 ? "\(outcome.textLayerPages) pages from the PDF's text, the rest recognised on this iPhone"
                           : "recognised on this iPhone")
                if outcome.usedSecondPass {
                    detailLine("Second reading", outcome.flattened ? "page squared up, contrast evened out" : "contrast evened out")
                }
                if !outcome.issues.isEmpty {
                    detailLine("Photo", outcome.issues.map(\.title).joined(separator: ", "))
                }
                detailLine("Lines read", "\(outcome.lines.count + outcome.enhancedLines.count)")
            }
            if foundCount > 0 {
                Divider()
                ForEach(rows) { r in
                    detailValue(r.candidate.kind.title, "\(r.candidate.value) \(r.candidate.unit)", r.candidate.confidence)
                }
                ForEach(labRows) { r in
                    detailValue(r.candidate.marker.name, r.candidate.display, r.candidate.confidence)
                }
            }
        }
        .font(.caption)
        .padding(.vertical, 4)
    }

    private func detailLine(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(value).multilineTextAlignment(.trailing)
        }
    }

    private func detailValue(_ name: String, _ value: String, _ confidence: Double) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(name)
            Spacer(minLength: 8)
            Text(value).monospacedDigit()
            Text("\(Int((confidence * 100).rounded()))% sure").foregroundStyle(confidence < ExtractedCandidate.checkCarefullyBelow ? Theme.due : .secondary)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: States

    @ViewBuilder private var stateNotice: some View {
        if outcome.lines.isEmpty && outcome.enhancedLines.isEmpty {
            notice("I couldn't read this clearly",
                   "No text could be read from it. The file is still attached as a record, and you can enter any values yourself in Progress.",
                   icon: "eye.slash")
        } else if rows.isEmpty && labRows.isEmpty {
            notice("No values found",
                   "ALBERT read the text but didn't find weight, body composition or any of the \(LabCatalog.markers.count) tests and readings it knows next to a number. The file is kept as a record, and you can still open it any time.",
                   icon: "doc.text.magnifyingglass")
        } else if isWeak {
            notice("Parts of this were hard to read",
                   "Compare each value with the original before you add it. Values marked “Check carefully” are the least certain.",
                   icon: "exclamationmark.magnifyingglass")
        }
        if let r = result, !rows.isEmpty {
            let missing = DocumentExtractor.missing(r)
            if !missing.isEmpty {
                Section {
                    Text("Not found in this file: \(missing.map { $0.title.lowercased() }.joined(separator: ", ")). If it is on the document, you can add it by hand.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        let notFound = labs.keyMarkersNotFound
        if !notFound.isEmpty {
            Section {
                Text("Not found on the \(outcome.pagesRead == 1 ? "page" : "pages") read: \(notFound.map(\.name).joined(separator: ", ")). If one is on the report, you can add it by hand in Lab values.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        captureTips
        if outcome.pageCount > outcome.pagesRead {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Read pages 1–\(outcome.pagesRead) of \(outcome.pageCount)").font(.headline)
                        Text("The whole PDF stays attached. Values come from the first page they appear on.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "doc.on.doc").foregroundStyle(Theme.accent)
                }
                .accessibilityElement(children: .combine)
                Button {
                    Task { await readMore() }
                } label: {
                    let next = min(outcome.pageCount, outcome.pagesRead + TextReader.pagesPerBatch)
                    HStack {
                        Text(next == outcome.pagesRead + 1 ? "Read page \(next)" : "Read pages \(outcome.pagesRead + 1)–\(next)")
                        if readingMore { Spacer(); ProgressView() }
                    }
                }
                .disabled(readingMore)
            }
        }
    }

    /// Plain-language tips when the reading was weak, tailored to what the photo looked like.
    @ViewBuilder private var captureTips: some View {
        let missingSome = result.map { !DocumentExtractor.missing($0).isEmpty } ?? false
        // Tips when the reading was weak, or values are missing and the photo shows a known problem.
        if (isWeak || (missingSome && !outcome.issues.isEmpty)) && (attachment.isImage || outcome.textLayerPages < outcome.pagesRead) {
            Section {
                if outcome.issues.isEmpty {
                    tip("Try another photo", "Fill the frame with the numbers, hold the phone flat over the page, and use even light without glare.")
                } else {
                    ForEach(outcome.issues) { issue in tip(issue.title, issue.tip) }
                }
            } header: {
                Text("For a clearer reading")
            } footer: {
                Text("The file you attached is kept either way. A new photo can be attached and read next to it.")
            }
        }
    }

    private func tip(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline.weight(.semibold))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func notice(_ title: String, _ detail: String, icon: String) -> some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: icon).foregroundStyle(Theme.due)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Rows

    private func proposalRow(_ row: Binding<ProposalRow>) -> some View {
        let r = row.wrappedValue
        let large = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                row.include.wrappedValue.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: r.include ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(r.include ? Theme.accent : Theme.secondaryText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.candidate.kind.title).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        badges(r)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(r.candidate.kind.title), \(r.value) \(r.unit)")
            .accessibilityValue(r.include ? "Selected" : "Not selected")
            .accessibilityHint(r.candidate.needsCareCheck ? "Hard to read; compare with the original" : "")
            .accessibilityAddTraits(r.include ? [.isButton, .isSelected] : .isButton)

            let field = HStack(spacing: 8) {
                TextField("Value", text: row.value)
                    .keyboardType(.decimalPad)
                    .focused($focused, equals: r.id)
                    .font(.title3.monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(maxWidth: large ? .infinity : 140)
                    .accessibilityLabel("\(r.candidate.kind.title) value")
                if r.candidate.kind == .bodyFatPercent {
                    Text("%").foregroundStyle(.secondary)
                } else {
                    Picker("Unit", selection: row.unit) { Text("lb").tag("lb"); Text("kg").tag("kg") }
                        .pickerStyle(.segmented).frame(width: 110)
                }
            }
            .padding(.leading, large ? 0 : 40)
            field

            SourceLine(source: r.candidate.sourceText, value: r.candidate.value)
                .padding(.leading, large ? 0 : 40)
            if !r.isValid {
                Text("Enter a number to add this.").font(.caption).foregroundStyle(Theme.due)
                    .padding(.leading, large ? 0 : 40)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: r.value) { _, _ in
            // Editing a value is a deliberate act: select it.
            if r.edited && r.isValid && !r.include { row.include.wrappedValue = true }
        }
    }

    @ViewBuilder private func badges(_ r: ProposalRow) -> some View {
        HStack(spacing: 6) {
            if r.candidate.needsCareCheck {
                badge("Check carefully", color: Theme.due)
            } else {
                badge("Clear", color: Theme.accent)
            }
            if r.edited { badge("Edited", color: Theme.accent) }
            if r.alreadyAdded { badge("Already added from this file", color: .secondary) }
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private func labRow(_ row: Binding<LabProposalRow>) -> some View {
        let r = row.wrappedValue
        let large = typeSize.isAccessibilitySize
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                row.include.wrappedValue.toggle()
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: r.include ? "checkmark.circle.fill" : "circle")
                        .font(.title2)
                        .foregroundStyle(r.include ? Theme.accent : Theme.secondaryText)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.candidate.marker.name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        HStack(spacing: 6) {
                            badge(r.candidate.needsCareCheck ? "Check carefully" : "Clear",
                                  color: r.candidate.needsCareCheck ? Theme.due : Theme.accent)
                            if r.edited { badge("Edited", color: Theme.accent) }
                            if r.alreadyAdded { badge("Already added from this file", color: .secondary) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(r.candidate.marker.name), \(r.display)")
            .accessibilityValue(r.include ? "Selected" : "Not selected")
            .accessibilityHint(r.candidate.needsCareCheck ? "Hard to read; compare with the original" : "")
            .accessibilityAddTraits(r.include ? [.isButton, .isSelected] : .isButton)

            HStack(spacing: 8) {
                Menu {
                    Picker("Reported as", selection: row.comparator) {
                        Text("A number").tag("")
                        Text("Below (<)").tag("<")
                        Text("Above (>)").tag(">")
                    }
                } label: {
                    Text(r.comparator.isEmpty ? "=" : r.comparator)
                        .font(.title3.monospacedDigit()).frame(minWidth: 22)
                        .foregroundStyle(r.comparator.isEmpty ? Theme.secondaryText : Theme.accent)
                }
                .accessibilityLabel("Reported as")
                .accessibilityValue(r.comparator.isEmpty ? "a number" : r.comparator == "<" ? "below" : "above")
                TextField("Value", text: row.value)
                    .keyboardType(.decimalPad)
                    .focused($focused, equals: "lab.\(r.id)")
                    .font(.title3.monospacedDigit())
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.well, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .frame(maxWidth: large ? .infinity : 120)
                    .accessibilityLabel("\(r.candidate.marker.name) value")
                Menu {
                    ForEach(r.candidate.marker.units, id: \.self) { u in Button(u) { row.unit.wrappedValue = u } }
                } label: {
                    Text(r.unit.isEmpty ? "Unit" : r.unit).font(.subheadline.weight(.semibold))
                        .foregroundStyle(r.unit.isEmpty ? Theme.due : Theme.accent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                .accessibilityLabel("Unit")
                .accessibilityValue(r.unit.isEmpty ? "not set" : r.unit)
            }
            .padding(.leading, large ? 0 : 40)

            SourceLine(source: r.candidate.sourceText, value: r.candidate.value, printedName: r.candidate.printedName)
                .padding(.leading, large ? 0 : 40)
            if r.unit.isEmpty {
                Text("No unit was printed beside it. Choose the one on the report.").font(.caption).foregroundStyle(Theme.due)
                    .padding(.leading, large ? 0 : 40)
            } else if Double(r.value) == nil {
                Text("Enter a number to add this.").font(.caption).foregroundStyle(Theme.due)
                    .padding(.leading, large ? 0 : 40)
            }
        }
        .padding(.vertical, 4)
        .onChange(of: r.value) { _, _ in
            if r.edited && r.isValid && !r.include { row.include.wrappedValue = true }
        }
    }

    // MARK: Primary action

    private var chosen: [ProposalRow] { rows.filter { $0.include && $0.isValid } }
    private var chosenLabs: [LabProposalRow] { labRows.filter { $0.include && $0.isValid } }
    private var chosenCount: Int { chosen.count + chosenLabs.count }

    @ViewBuilder private var primaryBar: some View {
        if !reading && rows.isEmpty && labRows.isEmpty {
            // Never a dead end: the file is a record in its own right.
            VStack(spacing: 6) {
                Button { dismiss() } label: { Text("Keep the File as a Record").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryCapsule())
                Text("It stays in Records with its date and note.").font(.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
        } else {
            valuesBar
        }
    }

    private var valuesBar: some View {
        VStack(spacing: 6) {
            Button { add() } label: {
                Text(chosenCount == 0 ? "Select values to add" : "Add \(chosenCount) Selected to My Records")
                    .frame(maxWidth: .infinity)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .minimumScaleFactor(0.8)
            }
            .buttonStyle(PrimaryCapsule())
            .disabled(reading || chosenCount == 0)
            .opacity(reading || chosenCount == 0 ? 0.4 : 1)
            // At large sizes this line moves into the list so the bar stays small.
            if !reading && !(rows.isEmpty && labRows.isEmpty) && !typeSize.isAccessibilitySize {
                Text("Nothing is saved until you tap Add.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    // MARK: Read and add

    private func readMore() async {
        readingMore = true
        outcome = await TextReader.read(attachment, continuing: outcome)
        apply(outcome.result, labs: outcome.labs)
        readingMore = false
    }

    private func read() async {
        guard reading else { return }
        outcome = await TextReader.read(attachment)
        apply(outcome.result, labs: outcome.labs)
        reading = false
    }

    /// Builds rows from a result, keeping any choices and edits already made.
    private func apply(_ r: ExtractionResult, labs l: LabReading) {
        let firstTime = result == nil
        result = r
        labs = l
        let labsHere = Set(labValues.filter { $0.sourceAttachmentID == attachment.id }.map(\.markerID))
        let previousLabs = Dictionary(labRows.map { ($0.candidate.marker.id, $0) }, uniquingKeysWith: { a, _ in a })
        labRows = l.candidates.map { c in
            if let kept = previousLabs[c.marker.id] { return kept }
            return LabProposalRow(candidate: c, include: false, value: c.value, unit: c.unit, comparator: c.comparator,
                                  alreadyAdded: labsHere.contains(c.marker.id))
        }
        // Only links whose weigh-in still exists count; a deleted one is not "already added".
        let existing = Set(weights.map(\.id))
        let mine = Set(sources.filter { $0.attachmentID == attachment.id && existing.contains($0.weightID) }.map(\.weightID))
        let measured = Set(measurements.filter { $0.sourceAttachmentID == attachment.id }.map(\.kind))
        // Nothing is ticked until the person looks: they opt each value in.
        let previous = Dictionary(rows.map { ($0.candidate.kind, $0) }, uniquingKeysWith: { a, _ in a })
        rows = r.candidates.map { c in
            if let kept = previous[c.kind] { return kept }
            return ProposalRow(candidate: c, include: false, value: c.value, unit: c.unit,
                               alreadyAdded: c.kind == .weight ? !mine.isEmpty : measured.contains(c.kind))
        }
        // A lab report's collection date, else the date printed on the document.
        let printed = l.candidates.isEmpty ? (r.date ?? l.date) : (l.date ?? r.date)
        if firstTime, let d = printed ?? attachment.day, let when = d.date(hour: 12, minute: 0, in: .current) {
            date = min(when, clock.now)
        }
    }

    private func add() {
        let zone = TimeZone.current
        let day = LocalDay(date, in: zone)
        let at = min(day.date(hour: 12, minute: 0, in: zone) ?? date, clock.now)
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var batch = AddedBatch(day: day)
        for row in chosen {
            guard let value = Decimal(string: row.value, locale: Locale(identifier: "en_US_POSIX")) else { continue }
            let typed = BackupCodec.formatAmount(value)
            // Provenance keeps the recognised text and, if corrected, both what
            // was read and what it was corrected to.
            let source = row.edited
                ? "\(row.candidate.sourceText) (read as \(row.candidate.value) \(row.candidate.unit), corrected to \(typed) \(row.unit))"
                : row.candidate.sourceText
            switch row.candidate.kind {
            case .weight:
                let entry = WeightEntry(value: value, unit: row.unit, takenAt: at, zoneID: zone.identifier,
                                        recordedAt: Date(),
                                        note: trimmedNote.isEmpty ? "From \(attachment.title)" : "\(trimmedNote) · from \(attachment.title)")
                context.insert(entry)
                context.insert(WeightSource(weightID: entry.id, attachmentID: attachment.id, sourceText: source,
                                            addedValue: typed, addedUnit: row.unit))
                batch.weightIDs.append(entry.id)
            case .bodyFatPercent, .skeletalMuscleMass:
                let m = BodyMeasurement(kind: row.candidate.kind, value: value, unit: row.unit, takenAt: at,
                                        recordedAt: Date(), sourceAttachmentID: attachment.id, sourceText: source)
                context.insert(m)
                batch.measurementIDs.append(m.id)
            }
            batch.lines.append(AddedBatch.Line(title: row.candidate.kind.title, value: "\(typed) \(row.unit)", corrected: row.edited))
        }
        for row in chosenLabs {
            guard let value = Decimal(string: row.value, locale: Locale(identifier: "en_US_POSIX")) else { continue }
            let typed = BackupCodec.formatAmount(value)
            let shown = LabValueText.display(value: typed, comparator: row.comparator, unit: row.unit)
            let source = row.edited
                ? "\(row.candidate.sourceText) (read as \(row.candidate.display), corrected to \(shown))"
                : row.candidate.sourceText
            let v = LabValue(markerID: row.candidate.marker.id, name: row.candidate.marker.name,
                             printedName: row.candidate.printedName, value: value, comparator: row.comparator,
                             unit: row.unit, collectedAt: at, recordedAt: Date(), sourceAttachmentID: attachment.id,
                             sourceText: source, provider: labs.provider ?? "")
            context.insert(v)
            batch.labValueIDs.append(v.id)
            if row.candidate.marker.group.recordKind == .lab { batch.hasLabTests = true }
            batch.lines.append(AddedBatch.Line(title: row.candidate.marker.name, value: shown, corrected: row.edited))
        }
        // The note also stays with the document, where it applies to every value.
        batch.priorAttachmentNote = attachment.note
        if !trimmedNote.isEmpty {
            attachment.note = attachment.note.isEmpty ? trimmedNote : "\(attachment.note)\n\(trimmedNote)"
        }
        do {
            try context.save()
            withAnimation { added = batch }
        } catch {
            context.rollback()
            failed = true
        }
    }

    /// Removes exactly what this Add wrote, and nothing else.
    private func undo(_ batch: AddedBatch) {
        for id in batch.weightIDs {
            let wid = id
            if let w = try? context.fetch(FetchDescriptor<WeightEntry>(predicate: #Predicate { $0.id == wid })).first {
                context.delete(w)
            }
            WeightSource.removeLinks(to: id, in: context)
        }
        for id in batch.measurementIDs {
            let mid = id
            if let m = try? context.fetch(FetchDescriptor<BodyMeasurement>(predicate: #Predicate { $0.id == mid })).first {
                context.delete(m)
            }
        }
        for id in batch.labValueIDs {
            let lid = id
            if let v = try? context.fetch(FetchDescriptor<LabValue>(predicate: #Predicate { $0.id == lid })).first {
                context.delete(v)
            }
        }
        attachment.note = batch.priorAttachmentNote
        do {
            try context.save()
            dismiss()
        } catch {
            context.rollback()
            failed = true
        }
    }
}

/// What one "Add" wrote, for the done state and its Undo.
struct AddedBatch {
    struct Line: Identifiable { let id = UUID(); let title: String; let value: String; let corrected: Bool }
    let day: LocalDay
    var lines: [Line] = []
    var weightIDs: [UUID] = []
    var measurementIDs: [UUID] = []
    var labValueIDs: [UUID] = []
    /// A lab test was added (its date is a collection date); scans and vitals are measured.
    var hasLabTests = false
    var priorAttachmentNote = ""
}

/// The calm close of the loop: what is now in the history, where it lives,
/// and a way back.
struct AddedView: View {
    let batch: AddedBatch
    let attachmentTitle: String
    let onUndo: () -> Void
    let onDone: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text("Added to your history").font(Theme.display(.title2, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(batch.lines) { line in
                        HStack(alignment: .firstTextBaseline) {
                            Text(line.title)
                            Spacer()
                            Text(line.value).monospacedDigit().font(.body.weight(.semibold))
                        }
                        .accessibilityElement(children: .combine)
                        if line.corrected {
                            Text("You corrected this before adding; the original reading is kept with it.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .albertCard()
                Label {
                    Text((batch.hasLabTests ? "Collected" : "Measured") + " \(batch.day.display). Each value links back to “\(attachmentTitle)”, which stays attached. "
                         + (batch.labValueIDs.isEmpty ? "Weight appears in Progress; body measurements under Records."
                                                      : "They are under Records › Lab values & readings, and you can search them in Your Record."))
                } icon: {
                    Image(systemName: "paperclip").foregroundStyle(Theme.accent)
                }
                .font(.subheadline).foregroundStyle(.secondary)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { buttons }
                    VStack(spacing: 10) { buttons }
                }
            }
            .padding(20)
        }
        .background(Theme.canvas)
        .navigationTitle("Added")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden()
        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
        .sensoryFeedback(.success, trigger: batch.lines.count)
        .onAppear {
            AccessibilityNotification.Announcement("Added \(batch.lines.count) values to your history").post()
        }
    }

    @ViewBuilder private var buttons: some View {
        Button(action: onDone) { Text("Done").frame(maxWidth: .infinity) }
            .buttonStyle(PrimaryCapsule())
        Button(action: onUndo) { Text("Undo").frame(maxWidth: .infinity) }
            .buttonStyle(QuietCapsule())
            .accessibilityHint("Removes the values just added")
    }
}

/// On an attachment: what has been confirmed from it, each removable.
struct ConfirmedFromFileSection: View {
    let attachment: RecordAttachment
    @Environment(\.modelContext) private var context
    @Query private var sources: [WeightSource]
    @Query private var weights: [WeightEntry]
    @Query(sort: \BodyMeasurement.takenAt) private var measurements: [BodyMeasurement]
    @Query(sort: \LabValue.collectedAt) private var labValues: [LabValue]
    @Environment(AppClock.self) private var clock

    var body: some View {
        let mySources = sources.filter { $0.attachmentID == attachment.id }
        let myWeights = weights.filter { w in mySources.contains { $0.weightID == w.id } }
        let myMeasures = measurements.filter { $0.sourceAttachmentID == attachment.id }
        let myLabs = labValues.filter { $0.sourceAttachmentID == attachment.id }
        if !myWeights.isEmpty || !myMeasures.isEmpty || !myLabs.isEmpty {
            Section {
                ForEach(myWeights) { w in
                    VStack(alignment: .leading, spacing: 2) {
                        LabeledContent("Weight · \(w.takenAt.formatted(date: .abbreviated, time: .omitted))", value: "\(w.value.plain) \(w.unit)")
                        if let link = mySources.first(where: { $0.weightID == w.id }), link.editedSinceAdded(w) {
                            Text("Edited since added (was \(link.addedValue) \(link.addedUnit))")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions { Button("Remove", role: .destructive) { remove(weight: w) } }
                }
                ForEach(myMeasures) { m in
                    LabeledContent("\(m.kind.title) · \(m.takenAt.formatted(date: .abbreviated, time: .omitted))", value: "\(m.value.plain) \(m.unit)")
                        .swipeActions { Button("Remove", role: .destructive) { context.delete(m); try? context.save() } }
                }
                ForEach(myLabs) { v in
                    LabeledContent("\(v.name) · \(v.collectedAt.formatted(date: .abbreviated, time: .omitted))", value: v.display)
                        // Kept in Data › Removed entries, so it can be put back.
                        .swipeActions { Button("Remove", role: .destructive) { try? RecordTrail.remove(v, context: context, now: clock.now) } }
                }
            } header: {
                Text("Added to your records from this file")
            } footer: {
                Text("Swipe to remove a value. The file itself stays attached.")
            }
        }
    }

    /// Removing keeps the weigh-in in Data › Removed entries, with its link
    /// to this file, so putting it back restores both.
    private func remove(weight: WeightEntry) {
        try? RecordTrail.remove(weight, context: context, now: .now)
    }
}

/// Body-composition values the person confirmed, newest first.
struct BodyMeasurementsView: View {
    @Query(sort: \BodyMeasurement.takenAt, order: .reverse) private var measurements: [BodyMeasurement]
    @Query private var attachments: [RecordAttachment]

    var body: some View {
        let byID = Dictionary(attachments.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        List {
            if measurements.isEmpty {
                Text("None yet. Open an attached scan or report and choose Find values.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(ExtractedKind.allCases.filter { $0 != .weight }) { kind in
                let rows = measurements.filter { $0.kind == kind }
                if !rows.isEmpty {
                    Section(kind.title) {
                        ForEach(rows) { m in
                            VStack(alignment: .leading, spacing: 2) {
                                LabeledContent(m.takenAt.formatted(date: .abbreviated, time: .omitted), value: "\(m.value.plain) \(m.unit)")
                                if let a = m.sourceAttachmentID.flatMap({ byID[$0] }) {
                                    NavigationLink { AttachmentDetailView(attachment: a) } label: {
                                        Label("From \(a.title)", systemImage: "paperclip").font(.caption)
                                    }
                                    .foregroundStyle(Theme.accent)
                                }
                            }
                        }
                    }
                }
            }
        }
        .albertList()
        .navigationTitle("Body measurements")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// One confirmed lab value and everything about where it came from.
struct LabValueDetailView: View {
    let value: LabValue
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock
    @Query private var attachments: [RecordAttachment]
    @State private var failed = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(value.name).font(.headline)
                    Text(value.display).font(Theme.display(.title, weight: .bold)).monospacedDigit()
                    Text("Collected \(value.collectedAt.formatted(date: .long, time: .omitted))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            }
            Section("Where it came from") {
                if value.sourceAttachmentID == nil {
                    LabeledContent("Source", value: LabValue.enteredByHand)
                } else {
                    LabeledContent("Printed as", value: value.printedName)
                }
                if !value.provider.isEmpty { LabeledContent("Lab", value: value.provider) }
                if value.sourceAttachmentID != nil {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Read from").font(.subheadline)
                        Text("“\(value.sourceText)”").font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
                if let a = attachments.first(where: { $0.id == value.sourceAttachmentID }) {
                    NavigationLink { AttachmentDetailView(attachment: a) } label: {
                        Label("Open \(a.title)", systemImage: "paperclip")
                    }
                    .foregroundStyle(Theme.accent)
                } else if value.sourceAttachmentID != nil {
                    Text("Its file was deleted; the value and the text it was read from are kept.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Added", value: value.recordedAt.formatted(date: .abbreviated, time: .shortened))
            }
            Section {
                Button("Remove from my record", role: .destructive) {
                    do {
                        try RecordTrail.remove(value, context: context, now: clock.now)
                        dismiss()
                    } catch { failed = true }
                }
            } footer: {
                Text("It is kept in Data › Removed entries and can be put back. ALBERT records lab values as printed and confirmed; it doesn't say whether a value is high or low.")
            }
        }
        .albertList()
        .navigationTitle(value.name)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Not removed", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
            Text("ALBERT could not save, so nothing changed.")
        }
    }
}

/// Entering a reading by hand: blood pressure from a home cuff, a lab value
/// read off a portal, a scan value that was missed. Kept exactly as typed,
/// marked "Entered by hand", never judged.
struct ReadingEntrySheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppClock.self) private var clock

    /// "bp" is blood pressure (two numbers, optional pulse); otherwise a catalog marker ID.
    @State private var choice: String

    init(initialChoice: String = "bp") { _choice = State(initialValue: initialChoice) }
    @State private var value = ""
    @State private var systolic = ""
    @State private var diastolic = ""
    @State private var pulse = ""
    @State private var unit = ""
    @State private var when = Date()
    /// For body readings: what it was measured with ("Hume Body Pod"), optional.
    @State private var device = ""
    @State private var failed = false
    @FocusState private var focused: Bool

    private var marker: LabMarker? { choice == "bp" ? nil : LabCatalog.marker(choice) }
    /// Body fat % and skeletal muscle mass are body measurements, like those read from a scan.
    private var bodyKind: ExtractedKind? {
        choice == ExtractedKind.bodyFatPercent.rawValue ? .bodyFatPercent
            : choice == ExtractedKind.skeletalMuscleMass.rawValue ? .skeletalMuscleMass : nil
    }
    private var units: [String] { bodyKind == .bodyFatPercent ? ["%"] : bodyKind != nil ? ["lb", "kg"] : marker?.units ?? [] }
    /// A body reading: the body reader's kinds, or a printed body-composition value.
    private var isBody: Bool { bodyKind != nil || marker?.group == .bodyComposition }
    static let devices = ["Hume Body Pod", "InBody", "DEXA scan", "Smart scale", "Clinic"]
    private var handSource: String { device.trimmingCharacters(in: .whitespaces).isEmpty ? LabValue.enteredByHand
        : "\(LabValue.enteredByHand) · \(device.trimmingCharacters(in: .whitespaces))" }
    private static let choosable = LabCatalog.markers.filter { !["bpSystolic", "bpDiastolic", "leanBodyMass", "visceralFatLevel"].contains($0.id) }

    private func number(_ s: String) -> Decimal? {
        guard Double(s) != nil else { return nil }
        return Decimal(string: s, locale: Locale(identifier: "en_US_POSIX"))
    }

    private var valid: Bool {
        if choice == "bp" {
            guard let s = Double(systolic), let d = Double(diastolic) else { return false }
            return s > 0 && d > 0 && (pulse.isEmpty || Double(pulse) != nil)
        }
        return number(value) != nil && !unit.isEmpty && (marker != nil || bodyKind != nil)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Reading", selection: $choice) {
                        Text("Blood pressure").tag("bp")
                        Section("Body") {
                            Text("Body fat %").tag(ExtractedKind.bodyFatPercent.rawValue)
                            Text("Skeletal muscle mass").tag(ExtractedKind.skeletalMuscleMass.rawValue)
                            Text("Lean body mass").tag("leanBodyMass")
                            Text("Visceral fat level").tag("visceralFatLevel")
                        }
                        ForEach(LabGroup.allCases, id: \.self) { group in
                            let items = Self.choosable.filter { $0.group == group }
                            if !items.isEmpty {
                                Section(group.title) {
                                    ForEach(items) { m in Text(m.name).tag(m.id) }
                                }
                            }
                        }
                    }
                    .pickerStyle(.navigationLink)
                }
                Section {
                    if choice == "bp" {
                        numberRow("Systolic", text: $systolic, unit: "mmHg")
                        numberRow("Diastolic", text: $diastolic, unit: "mmHg")
                        numberRow("Pulse (optional)", text: $pulse, unit: "bpm")
                    } else if marker != nil || bodyKind != nil {
                        HStack {
                            Text("Value")
                            Spacer()
                            TextField("0", text: $value)
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 120)
                                .focused($focused)
                            Menu {
                                ForEach(units, id: \.self) { u in Button(u) { unit = u } }
                            } label: {
                                Text(unit.isEmpty ? "Unit" : unit).font(.subheadline.weight(.semibold))
                            }
                            .accessibilityLabel("Unit")
                        }
                    }
                    DatePicker("When", selection: $when, in: ...clock.now)
                } footer: {
                    Text("Entered by hand. ALBERT keeps the numbers as you type them and doesn't say whether they're high or low.")
                }
                if isBody {
                    Section {
                        TextField("Measured with (optional)", text: $device)
                            .textInputAutocapitalization(.words)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Self.devices, id: \.self) { d in
                                    Button(d) { device = d }
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(device == d ? Theme.accent.opacity(0.18) : Theme.well, in: Capsule())
                                        .foregroundStyle(device == d ? Theme.accent : .primary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    } footer: {
                        Text("Kept with the number, so readings from different devices stay apart. Body composition values are each device's own estimate.")
                    }
                }
            }
            .albertList()
            .navigationTitle("Add a reading")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Log it") { save() }.sheetPrimaryAction().disabled(!valid)
                }
            }
            .onChange(of: choice) { _, _ in unit = units.first ?? ""; value = "" }
            .onAppear { when = clock.now; if unit.isEmpty { unit = units.first ?? "" } }
            .alert("Not saved", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
                Text("ALBERT could not save, so nothing was added. Try again.")
            }
        }
    }

    private func numberRow(_ title: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func save() {
        var entries: [(String, Decimal, String)] = []
        if choice == "bp" {
            if let s = number(systolic) { entries.append(("bpSystolic", s, "mmHg")) }
            if let d = number(diastolic) { entries.append(("bpDiastolic", d, "mmHg")) }
            if let p = number(pulse) { entries.append(("pulse", p, "bpm")) }
        } else if let kind = bodyKind, let v = number(value) {
            context.insert(BodyMeasurement(kind: kind, value: v, unit: unit, takenAt: when, recordedAt: Date(),
                                           sourceAttachmentID: nil, sourceText: handSource))
        } else if let v = number(value) {
            entries.append((choice, v, unit))
        }
        for (id, v, u) in entries {
            guard let m = LabCatalog.marker(id) else { continue }
            context.insert(LabValue(markerID: id, name: m.name, printedName: m.name, value: v, comparator: "", unit: u,
                                    collectedAt: when, recordedAt: Date(), sourceAttachmentID: nil,
                                    sourceText: LabValue.enteredByHand,
                                    provider: m.group == .bodyComposition ? device.trimmingCharacters(in: .whitespaces) : ""))
        }
        do { try context.save(); dismiss() } catch { context.rollback(); failed = true }
    }
}

/// "Read from: …" with the value itself in bold, so the eye finds it in a
/// long printed row ("TESTOSTERONE, TOTAL 602 250-827 ng/dL 410.0 04/10/2026").
struct SourceLine: View {
    let source: String
    let value: String
    var printedName: String = ""

    var body: some View {
        Text(attributed)
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityLabel("Read from: \(source)")
    }

    private var attributed: AttributedString {
        var a = AttributedString("Read from: “\(source)”")
        // The value after the printed name, as a whole number, not inside a range or date.
        let text = String(a.characters)
        let start = printedName.isEmpty ? text.startIndex
            : (text.range(of: printedName)?.upperBound ?? text.startIndex)
        let pattern = "(?<![\\d.,/-])" + NSRegularExpression.escapedPattern(for: value) + "(?![\\d/-]|\\.\\d)"
        if let r = text.range(of: pattern, options: .regularExpression, range: start..<text.endIndex),
           let lower = AttributedString.Index(r.lowerBound, within: a), let upper = AttributedString.Index(r.upperBound, within: a) {
            a[lower..<upper].font = .caption.weight(.bold)
            a[lower..<upper].foregroundColor = .primary
        }
        return a
    }
}
