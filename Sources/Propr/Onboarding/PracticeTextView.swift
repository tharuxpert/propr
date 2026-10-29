import AppKit
import SwiftUI

/// A real AppKit text view for onboarding's practice, registered with
/// `PracticeField` so Fn and a double ⌘ act on it as they would on text in any app.
///
/// AppKit rather than a SwiftUI `TextEditor` because the triggers need the view
/// itself: its selection, the selection's place on screen, and a target the bar can
/// write into.
struct PracticeTextView: NSViewRepresentable {
    let text: String
    var isEditable = false
    /// A word to mark, so the instructions can point at it.
    var highlight: String?
    var handlers = PracticeField.Handlers()
    var onSelectionChange: (String) -> Void = { _ in }
    var onTextChange: (String) -> Void = { _ in }

    func makeNSView(context: Context) -> NSTextView {
        let view = NSTextView()
        view.isRichText = false
        view.isEditable = isEditable
        view.isSelectable = true
        view.allowsUndo = true
        view.drawsBackground = false
        view.font = .systemFont(ofSize: 14)
        view.textColor = .labelColor
        view.textContainerInset = Self.inset
        view.textContainer?.widthTracksTextView = true
        // SwiftUI sizes it (see sizeThatFits). Left to resize itself, it shrinks to
        // its text and SwiftUI centres it in the space it was given.
        view.isVerticallyResizable = false
        view.string = text
        mark(highlight, in: view)
        view.delegate = context.coordinator

        PracticeField.register(view, handlers: handlers)

        // An editable practice starts with the caret in it, so the trigger works
        // without a click first. Not before the view is in its window.
        if isEditable {
            DispatchQueue.main.async {
                view.window?.makeFirstResponder(view)
                view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
            }
        }
        return view
    }

    func updateNSView(_ view: NSTextView, context: Context) {
        context.coordinator.parent = self
        PracticeField.register(view, handlers: handlers)
    }

    /// As tall as the text at the offered width, with one spare line for an
    /// editable practice, whose rewrite may run longer than the sample.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView view: NSTextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 400
        let padding = (view.textContainer?.lineFragmentPadding ?? 5) * 2
        let font = view.font ?? .systemFont(ofSize: 14)
        let textHeight = (view.string as NSString).boundingRect(
            with: NSSize(width: width - Self.inset.width * 2 - padding, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        ).height
        let spare = isEditable ? ceil(font.ascender - font.descender + font.leading) : 0
        return CGSize(width: width, height: ceil(textHeight) + spare + Self.inset.height * 2)
    }

    private static let inset = NSSize(width: 8, height: 10)

    static func dismantleNSView(_ view: NSTextView, coordinator: Coordinator) {
        PracticeField.unregister(view)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    private func mark(_ word: String?, in view: NSTextView) {
        guard let word, let storage = view.textStorage else { return }
        let range = (view.string as NSString).range(of: word)
        guard range.location != NSNotFound else { return }
        storage.addAttributes(
            [
                .backgroundColor: NSColor.controlAccentColor.withAlphaComponent(0.22),
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: NSColor.controlAccentColor,
            ],
            range: range)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: PracticeTextView

        init(parent: PracticeTextView) {
            self.parent = parent
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            parent.onSelectionChange(PracticeField.selection(in: view).text)
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            // A rewrite can run longer than the sample, so SwiftUI measures again.
            view.invalidateIntrinsicContentSize()
            parent.onTextChange(view.string)
        }
    }
}
