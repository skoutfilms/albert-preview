import ImageIO
import SwiftUI
import UIKit

/// A photo that has been read and resized but not yet attached to a weigh-in.
struct PreparedPhoto {
    let jpeg: Data
    let preview: UIImage
    /// From the photo's own metadata, when it has any.
    let takenAt: Date?
}

/// Progress photos, kept privately in the app's own storage.
///
/// Each photo is one file named after its weigh-in's stable ID, so a weigh-in
/// has at most one photo and replacing it can never create a duplicate. The
/// weigh-in record itself is not touched when a photo changes.
@MainActor
@Observable
final class PhotoStore {
    static let shared = PhotoStore()

    /// Bumped on every change so views that read it refresh.
    private(set) var revision = 0

    @ObservationIgnored private let cache = NSCache<NSString, UIImage>()
    @ObservationIgnored private var captureDates: [String: Date] = [:]
    @ObservationIgnored private let directory: URL

    private var indexURL: URL { directory.appendingPathComponent("capture-dates.json") }

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        directory = base.appendingPathComponent("WeighInPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([String: Date].self, from: data) {
            captureDates = saved
        }
    }

    private func url(_ id: UUID) -> URL {
        directory.appendingPathComponent("\(id.uuidString).jpg")
    }

    func has(_ id: UUID) -> Bool {
        _ = revision
        return FileManager.default.fileExists(atPath: url(id).path)
    }

    /// The capture date from the photo's metadata, if it had one.
    func takenAt(_ id: UUID) -> Date? {
        _ = revision
        return captureDates[id.uuidString]
    }

    func image(_ id: UUID) -> UIImage? {
        thumbnail(id, maxPixel: 1600)
    }

    func thumbnail(_ id: UUID, maxPixel: Int) -> UIImage? {
        _ = revision
        let key = "\(id.uuidString)-\(maxPixel)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let source = CGImageSourceCreateWithURL(url(id) as CFURL, nil),
              let cg = Self.downsample(source, maxPixel: maxPixel) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.setObject(image, forKey: key)
        return image
    }

    /// Attaches or replaces the photo for a weigh-in.
    func commit(_ photo: PreparedPhoto, for id: UUID) {
        do {
            try photo.jpeg.write(to: url(id), options: [.atomic, .completeFileProtectionUnlessOpen])
            captureDates[id.uuidString] = photo.takenAt
            changed()
        } catch {
            // Leave any existing photo as it was.
        }
    }

    /// Weigh-in IDs that have a photo.
    var ids: Set<UUID> {
        _ = revision
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(files.compactMap { $0.hasSuffix(".jpg") ? UUID(uuidString: String($0.dropLast(4))) : nil })
    }

    /// The stored JPEG bytes, for backup.
    func data(_ id: UUID) -> Data? {
        try? Data(contentsOf: url(id))
    }

    /// Writes several restored photos, then refreshes once. Throws if any
    /// file cannot be written, so a restore can report it.
    func restore(_ items: [(id: UUID, jpeg: Data, takenAt: Date?)]) throws {
        defer { changed() }
        for item in items {
            try item.jpeg.write(to: url(item.id), options: [.atomic, .completeFileProtectionUnlessOpen])
            captureDates[item.id.uuidString] = item.takenAt
        }
    }

    func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(id))
        captureDates[id.uuidString] = nil
        changed()
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        captureDates = [:]
        changed()
    }

    var count: Int {
        _ = revision
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return files.filter { $0.hasSuffix(".jpg") }.count
    }

    private func changed() {
        cache.removeAllObjects()
        if let data = try? JSONEncoder().encode(captureDates) {
            try? data.write(to: indexURL, options: [.atomic, .completeFileProtectionUnlessOpen])
        }
        revision += 1
    }

    // MARK: Preparing a picked photo

    /// Resizes a picked image to a sensible size, fixes its orientation, and
    /// reads its capture date. Returns nil if the data is not an image.
    static func prepare(_ data: Data) -> PreparedPhoto? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = downsample(source, maxPixel: 1600) else { return nil }
        let image = UIImage(cgImage: cg)
        guard let jpeg = image.jpegData(compressionQuality: 0.85) else { return nil }
        return PreparedPhoto(jpeg: jpeg, preview: image, takenAt: captureDate(source))
    }

    private static func downsample(_ source: CGImageSource, maxPixel: Int) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// EXIF "date taken". It carries no time zone, so it is read as local time
    /// and the app only ever shows its date.
    private static func captureDate(_ source: CGImageSource) -> Date? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: raw)
    }
}
