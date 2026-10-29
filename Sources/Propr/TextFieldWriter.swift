import Foundation

/// Writes generated text straight into a text field, without keystrokes or the
/// pasteboard.
///
/// `AXTextWriter` does it in another app through the Accessibility API, and
/// `LocalTextWriter` in a text view inside Propr, which is where onboarding's
/// practice runs. Propr cannot reach its own views through Accessibility the way it
/// reaches other apps, so the refine path talks to this instead.
@MainActor
protocol TextFieldWriter {
    /// Clears the insertion point ready for generated text.
    ///
    /// - Parameter replacingWholeValue: select the field's entire contents first, so
    ///   the generated text replaces it rather than being appended.
    func prepareForReplacement(replacingWholeValue: Bool) throws

    /// Selects exactly the text Propr wrote on the previous turn. Refuses to move the
    /// selection when the field no longer matches, so a follow-up cannot overwrite a
    /// user's intervening edit or text whose range shifted behind Propr's back.
    func selectPreviouslyAppliedText(_ expected: String, range: CFRange) throws

    /// Replaces the selection with a streamed token, leaving the caret after it.
    func append(_ token: String) async throws

    /// Places a collapsed selection at an absolute UTF-16 offset.
    func placeCaret(atUTF16Offset offset: Int) throws

    /// The field's current value and selection, or nil if the value cannot be read —
    /// in which case there is no safe way to restore it.
    func currentState() -> TextFieldState?

    /// Puts the field back exactly as it was: the whole value, then the selection.
    func restore(_ state: TextFieldState)
}

/// Everything needed to put a field back as it was: its whole value, and where the
/// selection or caret sat.
struct TextFieldState {
    let value: String
    let selectedRange: CFRange?
}
