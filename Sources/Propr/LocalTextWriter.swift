import AppKit

/// Writes generated text into a text view inside Propr, for onboarding's practice.
///
/// Goes through `shouldChangeText` and `didChangeText` like typing does, so the edit
/// lands on the view's undo stack and its delegate hears about it.
@MainActor
struct LocalTextWriter: TextFieldWriter {
    weak var textView: NSTextView?

    func prepareForReplacement(replacingWholeValue: Bool) throws {
        let view = try liveView()
        if replacingWholeValue {
            view.setSelectedRange(NSRange(location: 0, length: (view.string as NSString).length))
        }
        try replaceSelection(with: "", in: view)
    }

    func selectPreviouslyAppliedText(_ expected: String, range: CFRange) throws {
        let view = try liveView()
        let value = view.string as NSString
        let nsRange = NSRange(location: range.location, length: range.length)
        guard range.location >= 0, range.length >= 0, NSMaxRange(nsRange) <= value.length,
            value.substring(with: nsRange) == expected
        else {
            throw TextApplyError.sourceChanged
        }
        view.setSelectedRange(nsRange)
    }

    /// Typed out a character at a time. The practice reply is short, and a fast
    /// provider streams it in a few hundred milliseconds, so written as it arrives it
    /// lands all at once and the practice never shows the text being typed. Tokens
    /// that arrive meanwhile wait in the stream's buffer.
    func append(_ token: String) async throws {
        guard !token.isEmpty else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            try replaceSelection(with: token, in: liveView())
            return
        }
        for character in token {
            try replaceSelection(with: String(character), in: liveView())
            try await Task.sleep(for: Self.characterDelay)
        }
    }

    private static let characterDelay = Duration.milliseconds(14)

    func placeCaret(atUTF16Offset offset: Int) throws {
        let view = try liveView()
        guard offset >= 0, offset <= (view.string as NSString).length else {
            throw TextApplyError.cannotWriteAX
        }
        view.setSelectedRange(NSRange(location: offset, length: 0))
    }

    func currentState() -> TextFieldState? {
        guard let textView else { return nil }
        let selection = textView.selectedRange()
        return TextFieldState(
            value: textView.string,
            selectedRange: CFRange(location: selection.location, length: selection.length))
    }

    func restore(_ state: TextFieldState) {
        guard let textView else { return }
        textView.setSelectedRange(NSRange(location: 0, length: (textView.string as NSString).length))
        try? replaceSelection(with: state.value, in: textView)
        if let range = state.selectedRange {
            textView.setSelectedRange(NSRange(location: range.location, length: range.length))
        }
    }

    // MARK: - Helpers

    private func liveView() throws -> NSTextView {
        guard let textView else { throw TextApplyError.cannotWriteAX }
        return textView
    }

    /// Replaces the selection and leaves the caret after the new text.
    private func replaceSelection(with text: String, in view: NSTextView) throws {
        let range = view.selectedRange()
        guard let storage = view.textStorage,
            view.shouldChangeText(in: range, replacementString: text)
        else {
            throw TextApplyError.cannotWriteAX
        }
        // A bare string comes in with no attributes, so default black in Dark Mode.
        // Styled as typing would be, with the view's own font and colour on top in
        // case clearing the field reset those.
        var attributes = view.typingAttributes
        if let font = view.font { attributes[.font] = font }
        if let color = view.textColor { attributes[.foregroundColor] = color }
        storage.replaceCharacters(in: range, with: NSAttributedString(string: text, attributes: attributes))
        view.didChangeText()
        view.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
    }
}
