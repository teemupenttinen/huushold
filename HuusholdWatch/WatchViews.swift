import SwiftUI

/// Say something, and see what came of the last ones.
struct WatchHome: View {
    @Environment(WatchLine.self) private var line

    var body: some View {
        @Bindable var line = line
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    SayButton(title: "Add to Huushold", main: true)
                    if line.entries.isEmpty {
                        Text("Say it all at once, in your own words.").font(.nest(14, .regular)).foregroundStyle(Color.muted)
                            .padding(.horizontal, 10).padding(.top, 4)
                    } else {
                        Text("Said lately").font(.nest(13)).foregroundStyle(Color.muted).padding(.horizontal, 10).padding(.top, 6)
                        ForEach(line.entries) { entry in
                            Button { line.shown = entry.id } label: { SaidRow(entry: entry) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Huushold")
            .navigationDestination(item: $line.shown) { SaidView(id: $0) }
        }
    }
}

/// Opens the watch's own dictation. An app on a watch can't listen by itself.
struct SayButton: View {
    @Environment(WatchLine.self) private var line
    let title: LocalizedStringKey
    var main = false

    var body: some View {
        TextFieldLink(prompt: Text("What should I add?")) {
            HStack(spacing: 8) {
                if main { Image(systemName: "mic.fill").font(.system(size: 16, weight: .medium)) }
                Text(title)
            }
        } onSubmit: { line.say($0) }
            .buttonStyle(WatchButtonStyle(main: main))
            .accessibilityIdentifier("watch.say")
    }
}

struct WatchButtonStyle: ButtonStyle {
    var main = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.nest(16)).foregroundStyle(main ? Color.paper : .ink)
            .frame(maxWidth: .infinity, minHeight: 44).padding(.horizontal, 8)
            .background(main ? Color.ink : .field, in: Capsule())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private struct SaidRow: View {
    @Environment(WatchLine.self) private var line
    let entry: WatchLine.Entry

    var body: some View {
        HStack(spacing: 10) {
            SaidMark(state: entry.reply?.state, sending: line.sending.contains(entry.id)).frame(width: 20)
            Text(entry.said.text).font(.nest(15, .regular)).lineLimit(2)
                .foregroundStyle(entry.reply?.state == .undone ? Color.faint : .ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 48)
        .background(Color.mist, in: RoundedRectangle(cornerRadius: 16)).contentShape(Rectangle())
    }
}

private struct SaidMark: View {
    let state: WatchReply.State?
    let sending: Bool

    var body: some View {
        if sending || state == .working {
            ProgressView().controlSize(.small).frame(width: 18, height: 18)
        } else {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                .foregroundStyle([.done, .undone].contains(state) ? Color.violet : .muted).accessibilityHidden(true)
        }
    }
    private var symbol: String {
        switch state {
        case .done: "checkmark.circle.fill"
        case .undone: "arrow.uturn.backward.circle"
        case .answer: "bubble.left"
        case .failed: "info.circle"
        default: "iphone"
        }
    }
}

/// What was said and what came of it.
struct SaidView: View {
    @Environment(WatchLine.self) private var line
    let id: UUID
    private var entry: WatchLine.Entry? { line.entries.first { $0.id == id } }

    var body: some View {
        ScrollView {
            if let entry {
                let state = entry.reply?.state
                let sending = line.sending.contains(id)
                VStack(alignment: .leading, spacing: 6) {
                    Text("“\(entry.said.text)”").font(.nest(14, .regular)).foregroundStyle(Color.muted)
                        .lineLimit(state == nil && sending ? nil : 1).padding(.horizontal, 8)
                    switch state {
                    case nil where sending:
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).frame(width: 18, height: 18)
                            Text("Sorting it out…")
                        }.font(.nest(16)).padding(.horizontal, 8)
                    case .done, .undone:
                        ChangesCard(reply: entry.reply!, busy: sending) { line.undo(id) }
                    case .answer:
                        Text(entry.reply?.text ?? "").font(.nest(16, .regular)).padding(.horizontal, 8).padding(.bottom, 4)
                        SayButton(title: "Say more")
                    default:
                        SaidCard(state: state)
                        if state == .failed {
                            Button("Try again") { line.again(id) }.buttonStyle(WatchButtonStyle(main: true))
                        }
                    }
                    if state != nil || !sending {
                        Button("Done") { line.shown = nil }.buttonStyle(WatchButtonStyle())
                    }
                }
            }
        }
        .navigationTitle("Huushold")
        .sensoryFeedback(.success, trigger: entry?.reply?.state) { _, now in now == .done }
    }
}

/// What the AI changed, with Undo.
private struct ChangesCard: View {
    let reply: WatchReply
    let busy: Bool
    let undo: () -> Void
    private var undone: Bool { reply.state == .undone }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill").font(.system(size: 15, weight: .medium))
                Text(undone ? String(localized: "Undone") : reply.lines.count == 1 ? String(localized: "1 change") : String(localized: "\(reply.lines.count) changes"))
                Spacer(minLength: 4)
                if !undone {
                    Button("Undo", action: undo).buttonStyle(.plain).disabled(busy).opacity(busy ? 0.5 : 1)
                        .frame(minHeight: 32).contentShape(Rectangle()).accessibilityIdentifier("watch.undo")
                }
            }
            .font(.nest(14, .semibold)).foregroundStyle(Color.violet)
            ForEach(Array(reply.lines.enumerated()), id: \.offset) { _, text in
                Text(text).font(.nest(15, .regular)).foregroundStyle(undone ? Color.muted : .ink).strikethrough(undone)
            }
        }
        .watchCard()
    }
}

/// Where the words are when nothing was changed yet.
private struct SaidCard: View {
    let state: WatchReply.State?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                SaidMark(state: state, sending: false)
                Text(title).font(.nest(15, .semibold))
            }
            Text(detail).font(.nest(14, .regular)).foregroundStyle(Color.muted)
        }
        .watchCard()
    }

    private var title: LocalizedStringKey {
        switch state {
        case nil: "Saved on your watch"
        case .working: "Got it"
        case .failed: "Couldn’t sort this out"
        case .setup: "Open Huushold on your iPhone"
        default: "Waiting on your iPhone"
        }
    }
    private var detail: LocalizedStringKey {
        switch state {
        case nil: "It’s sorted out once your iPhone is nearby."
        case .working: "Your iPhone is still sorting this out. You can lower your wrist."
        case .failed: "What you said is kept on your iPhone’s Home."
        case .setup: "Set up your household there first, then say this again."
        case .consent: "Ask something in Huushold on your iPhone once and allow the AI. After that this works from the watch."
        case .locked: "Unlock your iPhone and open Huushold to sort this out."
        default: "No AI is connected, so check the suggestions on Home first."
        }
    }
}

private extension View {
    func watchCard() -> some View {
        padding(.horizontal, 13).padding(.vertical, 11).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.mist, in: RoundedRectangle(cornerRadius: 18))
    }
}
