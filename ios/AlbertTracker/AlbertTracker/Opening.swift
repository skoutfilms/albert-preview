import AlbertCore
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

// Ways a document reaches ALBERT besides the + menu: shared or opened from
// another app (Files, Mail, a lab portal's PDF), and scanned with the camera.
// Either way it becomes an attachment first, then "Find values" offers to
// read it. Nothing is read or added without the person's say-so.

/// A file another app handed to ALBERT ("Open in ALBERT", Share → ALBERT).
@MainActor
enum OpenedFile {
    static let types: [UTType] = [.pdf, .image]

    /// The file as a pending attachment, or a plain-language reason it can't be one.
    static func pending(from url: URL) -> Result<PendingAttachment, OpenProblem> {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: url.pathExtension) ?? .data
        guard types.contains(where: { type.conforms(to: $0) }) else { return .failure(.notSupported) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .failure(.unreadable) }
        guard data.count <= AttachmentStore.maxBytes else { return .failure(.tooLarge(data.count)) }
        return .success(PendingAttachment(data: data, originalName: url.lastPathComponent, type: type))
    }
}

enum OpenProblem: Error, Identifiable {
    case notSupported, unreadable, tooLarge(Int)
    var id: String { message }
    var message: String {
        switch self {
        case .notSupported: return "ALBERT can attach PDFs and photos. This kind of file can't be attached."
        case .unreadable: return "That file could not be read, so nothing was attached."
        case .tooLarge(let n):
            return "That file is \(ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file)). Files up to 25 MB can be attached."
        }
    }
}

/// Attach the opened file, then go straight to reading it.
struct OpenedFileFlow: ViewModifier {
    @State private var pending: PendingAttachment?
    @State private var saved: RecordAttachment?
    @State private var reviewing: RecordAttachment?
    @State private var problem: OpenProblem?

    private func open(_ url: URL) {
        guard url.isFileURL else { return }
        switch OpenedFile.pending(from: url) {
        case .success(let p): pending = p
        case .failure(let e): problem = e
        }
    }

    func body(content: Content) -> some View {
        content
            .onOpenURL { url in open(url) }
            #if DEBUG
            // Screenshots and checks: `-albertOpen <file>` behaves like "Open in ALBERT".
            .onAppear {
                if let path = UserDefaults.standard.string(forKey: "albertOpen"), !path.isEmpty {
                    open(URL(fileURLWithPath: path))
                }
            }
            #endif
            .sheet(item: $pending, onDismiss: {
                // Only once the attach sheet has gone, so the two never overlap.
                if let a = saved { saved = nil; reviewing = a }
            }) { p in
                NavigationStack { AttachmentDetailsSheet(pending: p, onSaved: { saved = $0 }) }.warmText()
            }
            .sheet(item: $reviewing) { a in NavigationStack { ExtractionReviewView(attachment: a) }.warmText() }
            .alert("Not attached", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(problem?.message ?? "") }
    }
}

/// The system document camera: finds the page edges, squares the page up and
/// evens out the light, which a quick photo of a printout often lacks. The
/// pages come back as one PDF, kept on this iPhone.
struct DocumentScanner: UIViewControllerRepresentable {
    static var isSupported: Bool { VNDocumentCameraViewController.isSupported }
    /// The scanned pages as a PDF, or nil when cancelled.
    let done: (Data?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (Data?) -> Void
        init(done: @escaping (Data?) -> Void) { self.done = done }

        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            let pages = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }
            done(DocumentScanner.pdf(from: pages))
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(nil) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done(nil) }
    }

    /// One page per image, at the image's own proportions, compressed so a
    /// multi-page scan stays well under the attachment limit.
    static func pdf(from pages: [UIImage]) -> Data? {
        guard let first = pages.first else { return nil }
        let width: CGFloat = 612
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: width, height: width * first.size.height / max(first.size.width, 1)))
        return renderer.pdfData { ctx in
            for page in pages {
                let rect = CGRect(x: 0, y: 0, width: width, height: width * page.size.height / max(page.size.width, 1))
                ctx.beginPage(withBounds: rect, pageInfo: [:])
                let jpeg = page.jpegData(compressionQuality: 0.8).flatMap(UIImage.init(data:)) ?? page
                jpeg.draw(in: rect)
            }
        }
    }
}
