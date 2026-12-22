import SwiftUI
import UIKit

/// A window above the app, so the note button also shows over sheets such as the chat.
/// Touches outside the button pass through to the app below.
final class DevNotesWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === rootViewController?.view ? nil : hit
    }
}

@MainActor
final class DevNotesOverlay {
    static let shared = DevNotesOverlay()
    private weak var scene: UIWindowScene?
    private var window: DevNotesWindow?

    func attach(to scene: UIWindowScene) {
        self.scene = scene
        DevNotes.shared.onToggle = { [weak self] _ in self?.update() }
        update()
    }

    private func update() {
        if DevNotes.shared.enabled, window == nil, let scene {
            let window = DevNotesWindow(windowScene: scene)
            window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
            window.rootViewController = DevNotesController()
            window.isHidden = false
            self.window = window
        } else if !DevNotes.shared.enabled {
            window?.isHidden = true
            window = nil
        }
    }
}

/// Holds the note button. Tap writes a note about the current screen; long press opens all notes.
final class DevNotesController: UIViewController, UIAdaptivePresentationControllerDelegate {
    private let button = UIButton(type: .custom)
    private weak var appWindow: UIWindow?
    private static let positionKey = "dev.notes.position"

    override func loadView() {
        view = UIView()
        view.backgroundColor = .clear
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var config = UIButton.Configuration.filled()
        config.image = UIImage(
            systemName: "ladybug.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        config.baseBackgroundColor = UIColor(Color.ink).withAlphaComponent(0.82)
        config.baseForegroundColor = UIColor(Color.paper)
        config.cornerStyle = .capsule
        button.configuration = config
        button.frame.size = CGSize(width: 44, height: 44)
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.18
        button.layer.shadowRadius = 6
        button.layer.shadowOffset = CGSize(width: 0, height: 3)
        button.accessibilityLabel = "Write a feedback note"
        button.accessibilityHint = "Long press to see all notes"
        button.accessibilityIdentifier = "devnotes.button"
        button.addAction(UIAction { [weak self] _ in self?.write() }, for: .primaryActionTriggered)
        button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(longPress(_:))))
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        view.addSubview(button)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // Saved as a share of the screen, so it survives rotation. Default: left edge, above the tab bar.
        let saved = UserDefaults.standard.array(forKey: Self.positionKey) as? [Double]
        let x = saved?.first ?? 0
        let y = saved?.last ?? 0.78
        place(at: CGPoint(x: x * view.bounds.width, y: y * view.bounds.height))
    }

    private func place(at point: CGPoint) {
        let area = view.bounds.inset(by: view.safeAreaInsets).insetBy(dx: 30, dy: 30)
        guard area.width > 0, area.height > 0 else { return }
        button.center = CGPoint(
            x: min(max(point.x, area.minX), area.maxX), y: min(max(point.y, area.minY), area.maxY))
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        let moved = gesture.translation(in: view)
        place(at: CGPoint(x: button.center.x + moved.x, y: button.center.y + moved.y))
        gesture.setTranslation(.zero, in: view)
        if gesture.state == .ended {
            // Snap to the nearest side so it stays out of the way.
            let side = button.center.x < view.bounds.midX ? 0.0 : 1.0
            UIView.animate(withDuration: 0.2) {
                self.place(at: CGPoint(x: side * self.view.bounds.width, y: self.button.center.y))
            }
            UserDefaults.standard.set([side, Double(button.center.y / view.bounds.height)], forKey: Self.positionKey)
        }
    }

    @objc private func longPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        show(NavigationStack { DevNotesView().toolbar { DoneButton { [weak self] in self?.close() } } })
    }

    private func write() {
        let scene = view.window?.windowScene
        let app = scene?.windows.first { !($0 is DevNotesWindow) && $0.windowLevel == .normal && !$0.isHidden }
        let image = app.map { window in
            UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            }
        }
        let screen = MainActor.assumeIsolated { NestStore.shared.whereAmI }
        show(DevNoteEditor(screen: screen, image: image) { [weak self] in self?.close() })
    }

    private func show(_ content: some View) {
        guard presentedViewController == nil else { return }
        appWindow = view.window?.windowScene?.windows.first { !($0 is DevNotesWindow) && $0.isKeyWindow }
        let host = UIHostingController(
            rootView: content.font(.nest(16)).foregroundStyle(Color.ink).tint(.violet).preferredColorScheme(.dark)
        )
        host.presentationController?.delegate = self
        if let sheet = host.sheetPresentationController {
            sheet.detents = [.large()]
            sheet.prefersGrabberVisible = true
        }
        button.isHidden = true
        view.window?.makeKey()
        present(host, animated: true)
    }

    private func close() {
        dismiss(animated: true) { [weak self] in self?.restore() }
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        restore()
    }

    private func restore() {
        button.isHidden = false
        appWindow?.makeKey()
    }
}

private struct DoneButton: ToolbarContent {
    let action: () -> Void
    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) { Button("Done", action: action) }
    }
}
