import AppKit

/// The text view in onboarding's practice that Propr's real triggers act on.
///
/// Propr ignores its own windows everywhere else: the Fn and double-⌘ paths refuse
/// its own process, so a summon can never target the bar or the Lookup panel. This is
/// the one exception, and only while the practice view's window is the key window.
@MainActor
enum PracticeField {
    /// What the practice wants to hear about once a trigger has acted on it.
    struct Handlers {
        /// With the text that was looked up, so the practice can check it was the
        /// word it asked for.
        var onLookUp: (String) -> Void = { _ in }
        var onRefine: () -> Void = {}
        /// The bar switched between Edit and Ask while working on the practice.
        var onAskModeChange: (Bool) -> Void = { _ in }
        /// The bar answered in itself instead of editing, and in which mode.
        var onAnswer: (_ inAskMode: Bool) -> Void = { _ in }
    }

    private static weak var registeredView: NSTextView?
    private static var handlers = Handlers()

    static func register(_ view: NSTextView, handlers: Handlers) {
        registeredView = view
        self.handlers = handlers
    }

    /// Only clears the registration if it is still this view's, since the next
    /// practice step can register before the previous one is torn down.
    static func unregister(_ view: NSTextView) {
        guard registeredView === view else { return }
        registeredView = nil
        handlers = Handlers()
    }

    /// The practice view, when its window is where the user is working.
    static var active: NSTextView? {
        guard let view = registeredView, view.window?.isKeyWindow == true else { return nil }
        return view
    }

    static func didLookUp(_ query: String) { handlers.onLookUp(query) }
    static func didRefine() { handlers.onRefine() }

    /// Passed to the bar when it is summoned on the practice, so it reports to
    /// whichever practice is registered at the time.
    static var barEvents: FloatingBarController.LocalSessionEvents {
        .init(
            onAskModeChange: { handlers.onAskModeChange($0) },
            onAnswer: { handlers.onAnswer($0) })
    }

    /// The selected text, and a point under its start in AppKit screen
    /// coordinates, for placing the Lookup panel the way a lookup in another app is.
    static func selection(in view: NSTextView) -> (text: String, point: CGPoint?) {
        let range = view.selectedRange()
        let text = (view.string as NSString).substring(with: range)
        guard range.length > 0 else { return (text, nil) }
        let rect = view.firstRect(forCharacterRange: range, actualRange: nil)
        return (text, rect.isEmpty ? nil : CGPoint(x: rect.minX, y: rect.minY))
    }
}
