import ImageIO
import PDFKit
import UIKit
import UniformTypeIdentifiers

/// Reads what another app shares: text, a web page, photos or a PDF.
@MainActor
enum SharedLoader {
    static func load(_ items: [NSExtensionItem]) async -> (item: SharedItem, photos: [Data]) {
        var result = SharedItem()
        var photos: [Data] = []
        var texts: [String] = []
        for item in items {
            if let title = item.attributedTitle?.string, result.title.isEmpty { result.title = tidy(title) }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier) {
                    // Safari, through GetPage.js.
                    guard let page = await page(provider) else { continue }
                    if let title = page["title"], result.title.isEmpty { result.title = tidy(title) }
                    if let url = page["url"], url.hasPrefix("http") { result.link = url }
                    if let text = page["text"] { texts.append(text) }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) {
                    guard let data = await data(provider, .pdf) else { continue }
                    let read = pdf(data, room: SharedItem.maxPhotos - photos.count)
                    if !read.text.isEmpty { texts.append(read.text) }
                    if read.cut { result.cut = true }
                    photos += read.pages
                    if result.title.isEmpty, let name = provider.suggestedName { result.title = name }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    if photos.count < SharedItem.maxPhotos, let photo = await photo(provider) { photos.append(photo) }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                    !provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                {
                    if let url = await url(provider), url.scheme?.hasPrefix("http") == true { result.link = url.absoluteString }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    if let text = await text(provider) { texts.append(text) }
                }
            }
            // Some apps give the text only here, or a page's title beside its address.
            if let text = item.attributedContentText?.string, !tidy(text).isEmpty, texts.isEmpty {
                if result.link != nil, result.title.isEmpty, text.count < 200 { result.title = tidy(text) } else { texts.append(text) }
            }
        }
        var text = texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        if result.link == nil, !text.contains(where: \.isWhitespace), let url = URL(string: text), url.scheme?.hasPrefix("http") == true {
            result.link = text
            text = ""
        }
        if text.count > SharedItem.textLimit { result.cut = true }
        result.text = String(text.prefix(SharedItem.textLimit))
        result.photos = photos.count
        return (result, photos)
    }

    private static func tidy(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func data(_ provider: NSItemProvider, _ type: UTType) async -> Data? {
        await withCheckedContinuation { done in
            _ = provider.loadDataRepresentation(for: type) { data, _ in done.resume(returning: data) }
        }
    }

    private static func page(_ provider: NSItemProvider) async -> [String: String]? {
        await withCheckedContinuation { done in
            provider.loadItem(forTypeIdentifier: UTType.propertyList.identifier) { value, _ in
                let results = (value as? NSDictionary)?[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: Any]
                done.resume(returning: results?.compactMapValues { $0 as? String })
            }
        }
    }

    private static func url(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
        }
    }

    private static func text(_ provider: NSItemProvider) async -> String? {
        let value: String? = await withCheckedContinuation { done in
            _ = provider.loadObject(ofClass: String.self) { text, _ in done.resume(returning: text) }
        }
        if let value { return value }
        return await data(provider, .plainText).flatMap { String(data: $0.prefix(200_000), encoding: .utf8) }
    }

    /// Shrunk while it's read: a share sheet has little memory, and a full photo could use all of it.
    private static func photo(_ provider: NSItemProvider) async -> Data? {
        let file: Data? = await withCheckedContinuation { done in
            _ = provider.loadFileRepresentation(for: .image) { url, _, _ in
                done.resume(returning: url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }.flatMap(shrink))
            }
        }
        if let file { return file }
        return await data(provider, .image).flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap(shrink)
    }

    nonisolated private static func shrink(_ source: CGImageSource) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1600,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.7)
    }

    /// The text of a PDF, or its first pages as photos when it's a scan.
    private static func pdf(_ data: Data, room: Int) -> (text: String, pages: [Data], cut: Bool) {
        guard let document = PDFDocument(data: data) else { return ("", [], false) }
        let text = (0..<min(document.pageCount, 20)).compactMap { document.page(at: $0)?.string }.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count < 40 else { return (text, [], document.pageCount > 20) }
        let pages = (0..<min(document.pageCount, max(room, 0))).compactMap { index in
            document.page(at: index)?.thumbnail(of: CGSize(width: 1600, height: 1600), for: .mediaBox).jpegData(compressionQuality: 0.7)
        }
        return (text, pages, document.pageCount > pages.count)
    }
}
