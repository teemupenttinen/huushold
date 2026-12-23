import LinkPresentation
import SwiftUI

/// Any web page as a card: a picture when the site gives one, what it is, what it costs and which site it's on.
/// Tapping opens it. The buttons sit beside the text.
struct WebCard<Actions: View>: View {
    @Environment(\.openURL) private var openURL
    let link: WebLink
    @ViewBuilder var actions: Actions
    @State private var picture: UIImage?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                if let url = link.url { openURL(url) }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    thumbnail
                    VStack(alignment: .leading, spacing: 3) {
                        Text(link.title).font(.nest(16, .medium)).foregroundStyle(Color.ink).lineLimit(3)
                        if !link.price.isEmpty || !link.detail.isEmpty {
                            (Text(link.price).font(.nest(15, .bold)).foregroundStyle(Color.ink)
                                + Text(link.price.isEmpty || link.detail.isEmpty ? "" : "  ")
                                + Text(link.detail).font(.nest(14, .regular)).foregroundStyle(Color.muted))
                        }
                        if !link.note.isEmpty {
                            Text(link.note).font(.nest(14, .regular)).foregroundStyle(Color.muted)
                        }
                        Label(link.site, systemImage: "arrow.up.right").labelStyle(SiteLabel())
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isLink)
            .accessibilityHint("Opens \(link.site)").accessibilityIdentifier("web.card")
            VStack(spacing: 2) { actions }.foregroundStyle(Color.muted)
        }
        .padding(12)
        .background(Color.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: link.id) { picture = await LinkPreview.picture(for: link) }
    }

    private var thumbnail: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.snow)
            .overlay {
                if let picture {
                    Image(uiImage: picture).resizable().scaledToFill()
                } else {
                    Image(systemName: link.price.isEmpty ? "link" : "bag").font(.system(size: 19)).foregroundStyle(Color.faint)
                }
            }
            .frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private struct SiteLabel: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            HStack(spacing: 4) {
                configuration.title
                configuration.icon.font(.system(size: 9, weight: .semibold))
            }.font(.nest(13, .regular)).foregroundStyle(Color.muted).padding(.top, 1)
        }
    }
}

/// A round-target icon for a card's buttons.
struct CardIcon: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        Image(systemName: name).font(.system(size: 16)).frame(width: 40, height: 36).contentShape(Rectangle())
    }
}

/// Copy and share, for any link.
struct LinkMenuItems: View {
    let link: WebLink
    var body: some View {
        if let url = link.url {
            ShareLink(item: url, subject: Text(link.title)) { Label("Share", systemImage: "square.and.arrow.up") }
            Button("Copy link", systemImage: "doc.on.doc") { UIPasteboard.general.url = url }
        }
    }
}

/// The picture and title a page offers for links to it, as Messages shows them.
/// This phone asks the site directly. Kept in memory only; a site that refuses just has no picture.
@MainActor
enum LinkPreview {
    private static let pictures = NSCache<NSString, UIImage>()
    private static var missing: Set<String> = []
    private static let testing = ProcessInfo.processInfo.arguments.contains("-uitest")

    static func picture(for link: WebLink) async -> UIImage? {
        if let known = pictures.object(forKey: link.id as NSString) { return known }
        guard !testing, !missing.contains(link.id), let url = link.url else { return nil }
        let found = await fetch(url)
        if Task.isCancelled { return found.picture }
        if let picture = found.picture { pictures.setObject(picture, forKey: link.id as NSString) } else { missing.insert(link.id) }
        return found.picture
    }

    static func title(of link: WebLink) async -> String? {
        guard !testing, let url = link.url else { return nil }
        let found = await fetch(url)
        if let picture = found.picture { pictures.setObject(picture, forKey: link.id as NSString) }
        return found.title
    }

    private static func fetch(_ url: URL) async -> (title: String?, picture: UIImage?) {
        let provider = LPMetadataProvider()
        provider.timeout = 12
        return await withCheckedContinuation { continuation in
            provider.startFetchingMetadata(for: url) { metadata, _ in
                let title = metadata?.title
                guard let image = metadata?.imageProvider, image.canLoadObject(ofClass: UIImage.self) else {
                    continuation.resume(returning: (title, nil))
                    return
                }
                image.loadObject(ofClass: UIImage.self) { object, _ in
                    let small = (object as? UIImage)?.preparingThumbnail(of: CGSize(width: 256, height: 256))
                    continuation.resume(returning: (title, small))
                }
            }
        }
    }
}
