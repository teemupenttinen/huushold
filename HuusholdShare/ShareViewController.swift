import SwiftUI
import UIKit
import UserNotifications

/// The share sheet. It keeps what was shared for the app, which suggests tasks and dates to approve.
@objc(ShareViewController)
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        let host = UIHostingController(
            rootView: ShareView(
                load: { await SharedLoader.load(items) },
                done: { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) },
                cancel: { [weak self] in self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled)) })
            .environment(\.locale, AppLanguage.locale))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

struct ShareView: View {
    let load: () async -> (item: SharedItem, photos: [Data])
    let done: () -> Void
    let cancel: () -> Void
    @State private var item: SharedItem?
    @State private var photos: [Data] = []
    @State private var problem: String?
    @State private var saving = false
    @State private var personal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Button("Cancel", action: cancel).font(.nest(16, .regular)).foregroundStyle(Color.muted)
                Spacer()
                Button { save() } label: {
                    Text("Save").font(.nest(16, .medium)).foregroundStyle(Color.paper).padding(.horizontal, 18).frame(minHeight: 38)
                        .background(Color.ink, in: Capsule())
                }
                .buttonStyle(.plain).disabled(item?.isEmpty != false || saving).opacity(item?.isEmpty != false ? 0.4 : 1)
                .accessibilityIdentifier("share.save")
            }
            Text("Share to Huushold").font(.display(30)).foregroundStyle(Color.ink)
            if let item {
                if item.isEmpty {
                    Text("Huushold can’t read this. It takes text, web pages, photos and PDFs.")
                        .font(.nest(16, .regular)).foregroundStyle(Color.muted)
                } else {
                    preview(item)
                    if item.cut == true {
                        Text("This was too long to take in whole. Only the first part is here.")
                            .font(.nest(14, .regular)).foregroundStyle(Color.ink)
                    }
                    Text("Next time you open Huushold, it suggests tasks and dates from this. You choose what’s added.")
                        .font(.nest(14, .regular)).foregroundStyle(Color.muted)
                    if item.fitsNote { note }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            }
            if let problem { Text(problem).font(.nest(14, .regular)).foregroundStyle(.red) }
            Spacer(minLength: 0)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.snow.ignoresSafeArea())
        .task {
            let found = await load()
            (item, photos) = (found.item, found.photos)
        }
    }

    /// For a list or other text to keep as it is.
    private var note: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Or keep every line as it is, without suggestions:").font(.nest(14, .regular)).foregroundStyle(Color.muted)
            Button { save(asNote: true) } label: {
                Label("Save as a note", systemImage: "note.text").font(.nest(16, .medium)).foregroundStyle(Color.ink)
                    .frame(maxWidth: .infinity, minHeight: 48).background(Color.mist, in: Capsule())
            }
            .buttonStyle(.plain).disabled(saving).accessibilityIdentifier("share.note")
            Toggle("Only me", isOn: $personal).font(.nest(16, .regular)).foregroundStyle(Color.ink).tint(.violet)
        }
    }

    private func preview(_ item: SharedItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(item.headline).font(.nest(16, .medium)).foregroundStyle(Color.ink).lineLimit(2)
            if let link = item.link, let host = URL(string: link)?.host() {
                Label(host, systemImage: "link").font(.nest(14, .regular)).foregroundStyle(Color.muted).lineLimit(1)
            }
            if !item.text.isEmpty, item.text != item.headline {
                Text(item.text.prefix(600)).font(.nest(14, .regular)).foregroundStyle(Color.muted).lineLimit(6)
            }
            if !photos.isEmpty {
                HStack(spacing: 8) {
                    ForEach(Array(photos.enumerated()), id: \.offset) { _, data in
                        if let image = UIImage(data: data) {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 64, height: 64)
                                .clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
                        }
                    }
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.mist, in: RoundedRectangle(cornerRadius: 16))
    }

    private func save(asNote: Bool = false) {
        guard var item, !saving else { return }
        saving = true
        if asNote { item.note = true }
        if personal { item.personal = true }
        do {
            guard let inbox = SharedInbox.shared else { throw CocoaError(.fileNoSuchFile) }
            try inbox.add(item, photos: photos)
        } catch {
            saving = false
            problem = String(localized: "This couldn’t be saved. \(error.localizedDescription)", bundle: AppLanguage.texts)
            return
        }
        Task {
            // A note needs no review.
            if !asNote { await Self.notify(item) }
            done()
        }
    }

    /// A tap on it goes straight to the suggestions. Without permission for alerts, they wait in the app.
    private static func notify(_ item: SharedItem) async {
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .authorized else { return }
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Review what you shared", bundle: AppLanguage.texts)
        content.body = item.headline
        try? await center.add(UNNotificationRequest(identifier: SharedInbox.notification + item.id.uuidString, content: content, trigger: nil))
    }
}
