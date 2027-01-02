import SwiftUI

/// Which row shows its Delete button. One at a time, as in a system list.
@MainActor @Observable
final class OpenSwipe {
    static let shared = OpenSwipe()
    var id: UUID?
}

extension View {
    /// Swipe left for Delete, all the way to delete at once. For rows in a scrolling page: `swipeActions` needs a list.
    func swipeToDelete(_ id: UUID, action: @escaping () -> Void) -> some View {
        modifier(SwipeToDelete(id: id, action: action))
    }

    /// A page with tasks: scrolling puts an open row back, and a task just deleted or finished can be brought back.
    func taskPage() -> some View {
        onScrollPhaseChange { _, phase in
            if phase == .interacting, OpenSwipe.shared.id != nil { withAnimation(.snappy) { OpenSwipe.shared.id = nil } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { UndoTaskBar() }
    }
}

private struct SwipeToDelete: ViewModifier {
    let id: UUID
    let action: () -> Void
    @State private var swipes = OpenSwipe.shared
    @State private var drag: CGFloat = 0
    @State private var swiping = false
    @State private var width: CGFloat = 0
    private let button: CGFloat = 84

    private var open: Bool { swipes.id == id }
    private var offset: CGFloat { min(0, (open ? -button : 0) + drag) }

    func body(content: Content) -> some View {
        content
            // Letting go after a swipe isn't a tap on the row.
            .disabled(swiping)
            .overlay {
                if open, !swiping {
                    Color.clear.contentShape(Rectangle()).onTapGesture { close() }.accessibilityHidden(true)
                }
            }
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Button(role: .destructive, action: delete) {
                        Image(systemName: "trash").font(.system(size: 17, weight: .medium)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.red, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Delete").accessibilityIdentifier("task.delete")
                    .frame(width: max(0, -offset - 10)).padding(.vertical, 5)
                }
            }
            .contentShape(Rectangle())
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .gesture(SidewaysPan(id: id, moved: moved, ended: ended))
            .accessibilityAction(named: "Delete", delete)
            .onDisappear { if open { swipes.id = nil } }
    }

    private func moved(_ x: CGFloat) {
        if !swiping {
            swiping = true
            if !open { withAnimation(.snappy) { swipes.id = nil } }
        }
        drag = x
    }

    private func ended(_ x: CGFloat, velocity: CGFloat) {
        let end = (open ? -button : 0) + x
        if width > 0, end < -width * 0.6 {
            delete()
        } else {
            withAnimation(.snappy) {
                swipes.id = end < -button / 2 && velocity < 300 || velocity < -400 ? id : nil
                drag = 0
            }
        }
        swiping = false
    }

    private func close() { withAnimation(.snappy) { swipes.id = nil } }

    private func delete() {
        withAnimation(.snappy) {
            swipes.id = nil
            drag = 0
            action()
        }
    }
}

/// A drag that only starts sideways, so the page still scrolls from anywhere on a row.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    let id: UUID
    let moved: (CGFloat) -> Void
    let ended: (CGFloat, _ velocity: CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(id: id) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: moved(x)
        case .ended: ended(x, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let id: UUID
        init(id: UUID) { self.id = id }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            // To the right only to close it; otherwise that's the swipe back to the previous page.
            return abs(speed.x) > abs(speed.y) && (speed.x < 0 || OpenSwipe.shared.id == id)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

/// Undo for a task just deleted or finished. It goes away by itself.
private struct UndoTaskBar: View {
    @Environment(NestStore.self) private var store
    var body: some View {
        VStack(spacing: 0) {
            if let removed = store.removedTask {
                UndoBar(text: String(localized: "“\(removed.task.title)” deleted"), identifier: "tasks.undo") { store.undoRemovedTask() }
            }
            if let task = store.finished {
                UndoBar(text: String(localized: "“\(task.title)” done"), identifier: "tasks.reopen") { store.reopen(task.id) }
            }
            if let saved = store.savedDump {
                UndoBar(
                    text: saved.count == 1 ? String(localized: "1 thing saved") : String(localized: "\(saved.count) things saved"),
                    identifier: "dump.undo"
                ) { store.undoSavedDump() }
            }
        }
        .animation(.snappy, value: store.savedDump?.id)
        .animation(.snappy, value: store.removedTask?.id).animation(.snappy, value: store.finished?.id)
    }
}
