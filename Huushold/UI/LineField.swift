import SwiftUI
import UIKit

/// A one-line field for something typed straight into a list. It takes the keyboard when it appears, and
/// editing ends on delete in an empty line or on a tap anywhere outside its row. SwiftUI's own field
/// can't tell either.
struct LineField: UIViewRepresentable {
    let prompt: String
    @Binding var text: String
    let identifier: String
    /// Return was pressed. The keyboard stays for the next one if this returns true.
    let onReturn: () -> Bool
    /// The line lost the keyboard.
    let onEnd: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.delegate = context.coordinator
        field.placeholder = prompt
        field.accessibilityIdentifier = identifier
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont(name: "DMSans400", size: 17) ?? .systemFont(ofSize: 17))
        field.adjustsFontForContentSizeCategory = true
        field.textColor = UIColor(Color.ink)
        field.tintColor = UIColor(Color.violet)
        field.returnKeyType = .next
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.changed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.parent = self
        if field.text != text, field.markedTextRange == nil { field.text = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: uiView.intrinsicContentSize.height)
    }

    static func dismantleUIView(_ field: Field, coordinator: Coordinator) {
        coordinator.watchTaps(field, false)
        field.delegate = nil
    }

    final class Field: UITextField {
        private var started = false
        private var lastDelete = Date.distantPast

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, !started else { return }
            started = true
            DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
        }

        override func deleteBackward() {
            // Holding delete to clear the text shouldn't also take the line away.
            let held = Date.now.timeIntervalSince(lastDelete) < 0.35
            lastDelete = .now
            if text?.isEmpty != false, !held { resignFirstResponder() } else { super.deleteBackward() }
        }
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate, UIGestureRecognizerDelegate {
        var parent: LineField
        private weak var field: Field?
        private lazy var tap: UITapGestureRecognizer = {
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            return tap
        }()

        init(_ parent: LineField) { self.parent = parent }

        @objc func changed(_ field: UITextField) { parent.text = field.text ?? "" }

        func textFieldDidBeginEditing(_ field: UITextField) {
            self.field = field as? Field
            watchTaps(field, true)
        }

        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            if !parent.onReturn() { field.resignFirstResponder() }
            return false
        }

        func textFieldDidEndEditing(_ field: UITextField) {
            watchTaps(field, false)
            parent.onEnd()
        }

        func watchTaps(_ field: UIView, _ on: Bool) {
            tap.view?.removeGestureRecognizer(tap)
            if on { field.window?.addGestureRecognizer(tap) }
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard let field else { return }
            // The rest of the row, such as its Details button, belongs to the line.
            let y = tap.location(in: field).y
            if y < -14 || y > field.bounds.height + 14 { field.resignFirstResponder() }
        }

        /// Whatever was tapped also gets the tap.
        func gestureRecognizer(_ tap: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
