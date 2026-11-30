import CryptoKit
import Foundation
import PDFKit
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct LoadedFile: Equatable {
    var data: Data
    var filename: String
    var contentType: String
}

enum IntakeError: LocalizedError {
    case empty
    case tooLarge
    case unreadable
    case unsupported

    var errorDescription: String? {
        switch self {
        case .empty:
            "文件是空的。"
        case .tooLarge:
            "文件超过 80MB。私有库适合放体检 PDF 和照片，不适合整套影像胶片。"
        case .unreadable:
            "没有读到文件内容。请再选一次，或改用“文件”导入。"
        case .unsupported:
            "目前只能放入 PDF 或图片。"
        }
    }
}

enum FileIntake {
    static func load(url: URL, preferredName: String? = nil) throws -> LoadedFile {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw IntakeError.unreadable
        }
        let name = preferredName?.isEmpty == false ? preferredName! : url.lastPathComponent
        return try validate(data: data, filename: name, contentType: sniff(data: data, filename: name))
    }

    static func validate(data: Data, filename: String, contentType: String) throws -> LoadedFile {
        if data.isEmpty { throw IntakeError.empty }
        if data.count > AppIdentity.maxFileBytes { throw IntakeError.tooLarge }
        let sniffed = sniff(data: data, filename: filename)
        let type = sniffed == UTType.data.identifier ? contentType : sniffed
        guard isSupported(type, filename: filename, data: data) else { throw IntakeError.unsupported }
        let cleanName = filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? defaultName(for: data) : filename
        return LoadedFile(data: data, filename: cleanName, contentType: type)
    }

    static func load(provider: NSItemProvider) async throws -> LoadedFile {
        if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
            return try await loadRepresentation(provider, type: UTType.pdf.identifier)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            return try await loadRepresentation(provider, type: UTType.image.identifier)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            return try await loadFileURL(provider)
        }
        throw IntakeError.unsupported
    }

    private static func loadFileURL(_ provider: NSItemProvider) async throws -> LoadedFile {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                let url: URL?
                if let direct = item as? URL {
                    url = direct
                } else if let data = item as? Data {
                    url = URL(dataRepresentation: data, relativeTo: nil)
                } else {
                    url = nil
                }
                guard let url else {
                    continuation.resume(throwing: error ?? IntakeError.unreadable)
                    return
                }
                do {
                    continuation.resume(returning: try load(url: url, preferredName: provider.suggestedName))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    static func checksum(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sniff(data: Data, filename: String) -> String {
        if data.starts(with: Data("%PDF".utf8)) { return UTType.pdf.identifier }
        if data.count >= 8, data.starts(with: Data([0x89, 0x50, 0x4E, 0x47])) { return UTType.png.identifier }
        if data.count >= 3, data[0] == 0xFF, data[1] == 0xD8, data[2] == 0xFF { return UTType.jpeg.identifier }
        if let type = UTType(filenameExtension: (filename as NSString).pathExtension), type.conforms(to: .image) || type == .pdf {
            return type.identifier
        }
        return UTType.data.identifier
    }

    private static func isSupported(_ type: String, filename: String, data: Data) -> Bool {
        if data.starts(with: Data("%PDF".utf8)) { return true }
        if let uti = UTType(type) {
            if uti.conforms(to: .pdf) || uti.conforms(to: .image) { return true }
        }
        let ext = (filename as NSString).pathExtension.lowercased()
        return ["pdf", "png", "jpg", "jpeg", "heic", "heif", "gif", "tif", "tiff", "webp"].contains(ext)
    }

    private static func defaultName(for data: Data) -> String {
        if data.starts(with: Data("%PDF".utf8)) { return "体检报告.pdf" }
        if data.count >= 8, data.starts(with: Data([0x89, 0x50, 0x4E, 0x47])) { return "体检报告.png" }
        return "体检报告.jpg"
    }

    private static func loadRepresentation(_ provider: NSItemProvider, type: String) async throws -> LoadedFile {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? IntakeError.unreadable)
                    return
                }
                do {
                    let loaded = try load(url: url, preferredName: provider.suggestedName)
                    continuation.resume(returning: loaded)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}

struct InboxFileMeta: Codable, Equatable {
    var filename: String
    var contentType: String
}

struct HoldingItem: Identifiable, Equatable {
    var id: UUID
    var filename: String
    var contentType: String
    var modified: Date
}

enum HoldingInbox {
    static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let folder = base.appendingPathComponent("PendingImports", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @discardableResult
    static func write(_ file: LoadedFile) throws -> UUID {
        let id = UUID()
        let folder = directory()
        try file.data.write(to: folder.appendingPathComponent(id.uuidString + ".bin"), options: .atomic)
        let meta = InboxFileMeta(filename: file.filename, contentType: file.contentType)
        try JSONEncoder().encode(meta).write(to: folder.appendingPathComponent(id.uuidString + ".json"), options: .atomic)
        return id
    }

    static func list() -> [HoldingItem] {
        let folder = directory()
        guard let urls = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return []
        }
        return urls.compactMap { url -> HoldingItem? in
            guard url.pathExtension == "bin", let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
            let meta = readMeta(id: id, folder: folder)
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            return HoldingItem(id: id, filename: meta?.filename ?? "待整理的文件", contentType: meta?.contentType ?? UTType.data.identifier, modified: modified)
        }
        .sorted { $0.modified < $1.modified }
    }

    static func read(_ id: UUID) -> LoadedFile? {
        let folder = directory()
        let bin = folder.appendingPathComponent(id.uuidString + ".bin")
        guard let data = try? Data(contentsOf: bin) else { return nil }
        let meta = readMeta(id: id, folder: folder)
        return LoadedFile(
            data: data,
            filename: meta?.filename ?? "待整理的文件",
            contentType: meta?.contentType ?? FileIntake.sniff(data: data, filename: meta?.filename ?? "")
        )
    }

    static func remove(_ id: UUID) {
        let folder = directory()
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString + ".bin"))
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString + ".json"))
    }

    static func removeAll() {
        list().forEach { remove($0.id) }
    }

    static func count() -> Int { list().count }

    private static func readMeta(id: UUID, folder: URL) -> InboxFileMeta? {
        let url = folder.appendingPathComponent(id.uuidString + ".json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(InboxFileMeta.self, from: data)
    }
}

enum SharedInbox {
    static var isAppGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.appGroupID) != nil
    }

    static func groupInboxURL() -> URL? {
        guard let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppIdentity.appGroupID) else {
            return nil
        }
        let inbox = base.appendingPathComponent("Inbox", isDirectory: true)
        try? FileManager.default.createDirectory(at: inbox, withIntermediateDirectories: true)
        return inbox
    }

    /// 把分享扩展收下的文件移进本机待整理目录。移走后扩展和主应用不会同时改同一份。
    static func adoptGroupInbox() {
        guard let inbox = groupInboxURL() else { return }
        let holding = HoldingInbox.directory()
        guard let urls = try? FileManager.default.contentsOfDirectory(at: inbox, includingPropertiesForKeys: nil) else { return }
        for url in urls where url.pathExtension == "bin" || url.pathExtension == "json" {
            let destination = holding.appendingPathComponent(url.lastPathComponent)
            if FileManager.default.fileExists(atPath: destination.path) {
                try? FileManager.default.removeItem(at: destination)
            }
            try? FileManager.default.moveItem(at: url, to: destination)
        }
    }
}

enum Thumbnailer {
    static func make(data: Data, contentType: String, filename: String) -> Data? {
        if data.starts(with: Data("%PDF".utf8)) || contentType == UTType.pdf.identifier || filename.lowercased().hasSuffix(".pdf") {
            return pdfThumbnail(data)
        }
        return imageThumbnail(data)
    }

    private static func pdfThumbnail(_ data: Data) -> Data? {
        guard let document = PDFDocument(data: data), let page = document.page(at: 0) else { return nil }
        let size = CGSize(width: 180, height: 240)
        #if os(iOS)
        return page.thumbnail(of: size, for: .mediaBox).jpegData(compressionQuality: 0.72)
        #else
        let image = page.thumbnail(of: size, for: .mediaBox)
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72])
        #endif
    }

    private static func imageThumbnail(_ data: Data) -> Data? {
        let target = CGSize(width: 180, height: 240)
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        let canvas = CGRect(origin: .zero, size: target)
        let fitted = aspectFit(image.size, in: target)
        let renderer = UIGraphicsImageRenderer(size: target)
        let thumb = renderer.image { context in
            UIColor(white: 0.96, alpha: 1).setFill()
            context.fill(canvas)
            image.draw(in: fitted)
        }
        return thumb.jpegData(compressionQuality: 0.72)
        #else
        guard let image = NSImage(data: data) else { return nil }
        let thumb = NSImage(size: target)
        thumb.lockFocus()
        NSColor(white: 0.96, alpha: 1).setFill()
        NSRect(origin: .zero, size: target).fill()
        image.draw(in: aspectFit(image.size, in: target))
        thumb.unlockFocus()
        guard let tiff = thumb.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.72])
        #endif
    }

    private static func aspectFit(_ size: CGSize, in target: CGSize) -> CGRect {
        guard size.width > 0, size.height > 0 else { return CGRect(origin: .zero, size: target) }
        let scale = min(target.width / size.width, target.height / size.height)
        let width = size.width * scale
        let height = size.height * scale
        return CGRect(x: (target.width - width) / 2, y: (target.height - height) / 2, width: width, height: height)
    }
}
