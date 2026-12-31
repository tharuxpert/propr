import AppKit
@preconcurrency import ApplicationServices
import Combine
import SwiftUI
enum TextApplyStrategy: Equatable {
    /// Written straight into the field by a `TextFieldWriter`: through Accessibility
    /// in another app, or into one of Propr's own text views.
    case direct
    case clipboardPaste
}

/// How to reverse an apply.
///
/// Replaces three loose properties that encoded two modes by convention ("the element
/// is nil but the pid is not" meant "send ⌘Z"), which would not have survived a third.
enum ApplyUndo {
    /// Put a field back through its writer, exactly as it was before the apply.
    case restoreField(writer: any TextFieldWriter, before: TextFieldState)
    /// Reverse typed keystrokes in the given process, by ⌘Z or by Backspace.
    case keystrokes(pid: pid_t, KeystrokeUndo, cursorTrailingCharacters: Int)
    /// Replace the current fallback result with the previous session result.
    case restorePreviousKeystrokes(
        pid: pid_t,
        removeCurrent: KeystrokeUndo,
        currentCursorTrailingCharacters: Int,
        previousText: String,
        previousCursorTrailingCharacters: Int,
        replacingExistingInput: Bool,
        appName: String
    )
}

struct AppliedRevision {
    let turn: RefinementTurn
    let undo: ApplyUndo
    /// Exact UTF-16 range occupied by this result in an AX-backed field.
    let accessibilityRange: CFRange?
    /// Caret position within `turn.output`, or nil to leave it at the end.
    let cursorUTF16Offset: Int?

    var cursorTrailingCharacterCount: Int {
        CursorMarkedText(text: turn.output, cursorUTF16Offset: cursorUTF16Offset)
            .trailingCharacterCount
    }
}

enum TextApplyError: LocalizedError {
    case cannotWriteAX
    case cannotPaste
    case sourceChanged
    case requestTimedOut

    var errorDescription: String? {
        switch self {
        case .cannotWriteAX:
            return "Could not update the focused text field directly."
        case .cannotPaste:
            return "Could not paste or type the generated text into the source app."
        case .sourceChanged:
            return "The source text changed after Propr wrote it. Start a new session to avoid replacing the wrong text."
        case .requestTimedOut:
            return "The model request timed out. Try again or choose a faster model."
        }
    }
}

/// Controls the floating refinement bar (NSPanel + SwiftUI content).
///
/// - Shown centered on screen when the user summons it; it never appears on its own.
/// - Non-activating where possible so it doesn't steal focus from the source app.
/// - Captures the live AX element at show time for later "apply with typing" operations.
/// - All AX element mutation for apply happens here.
@MainActor
final class FloatingBarController {
    var panel: FloatingPanel?
    var hostingView: FloatingPanelHostingView?

    var sessionState = FloatingBarSessionState()
    var refineTask: Task<Void, Never>?

    /// Incremented per refine request so a superseded task cannot publish its result.
    var refineGeneration = 0

    /// Keeps the panel sized to its content. The bar grows when a wrapped error
    /// message appears, which a fixed panel height would otherwise clip.
    var sessionStateCancellable: AnyCancellable?

    /// The AX element we will write results back into. Captured when we first show the bar for a field.
    var applyTargetElement: AXUIElement?
    var applyTargetPID: pid_t = 0
    var applyStrategy: TextApplyStrategy = .clipboardPaste
    /// Set instead of the AX target when the bar works on a text view inside Propr.
    var localApplyTarget: LocalTextWriter?

    /// What onboarding's practice wants to hear from a session on its text view, so
    /// it can tick off switching to Ask and getting an answer.
    struct LocalSessionEvents {
        var onAskModeChange: @MainActor (Bool) -> Void = { _ in }
        var onAnswer: @MainActor (_ inAskMode: Bool) -> Void = { _ in }
    }

    /// Only set alongside `localApplyTarget`; sessions in other apps report nothing.
    var localSessionEvents: LocalSessionEvents?
    var localSessionCancellable: AnyCancellable?

    /// Snapshot the bar is currently showing for (drives the header + preview).
    var currentSnapshot: FieldSnapshot?

    /// How to reverse an incomplete streamed apply, or the latest completed apply.
    var lastApplyUndo: ApplyUndo?

    /// Edits written into the document in this summon: the revision stack used by
    /// turn-by-turn Undo.
    var appliedRevisions: [AppliedRevision] = []

    /// Every completed exchange in this summon — edits, answers and refusals — sent
    /// to the model as chat history. A temporary chat: cleared when the bar closes.
    var conversation: [RefinementTurn] = []

    /// Whether fallback writes replace the original whole field. Follow-ups unwind
    /// to that same base state before inserting their next complete revision.
    var fallbackReplacesExistingInput = false

    // Used to force SwiftUI view recreation on every summon (resets @State)
    var summonID = UUID()

    /// The bar's natural height as SwiftUI last measured it; zero until it has.
    var contentHeight: CGFloat = 0
    /// Bumped on every reported height, so a delayed shrink can tell it is stale.
    var heightChangeGeneration = 0
    /// Hold off on further frame writes until the compact-to-thread resize settles.
    var isMorphingPanel = false

    /// Whether the bar is currently visible.
    /// Settable within the module because the presentation extension lives in
    /// another file, and Swift scopes `private(set)` to the declaring file.
    var isVisible: Bool = false

    init() {}

    /// The source target captured before the floating panel took keyboard focus.
    ///
    /// Do not try to recover a missing AX element here: once the panel is open, the
    /// focused element belongs to Propr and recapturing it replaces the real source
    /// PID with our own. Apps whose editors expose no AX element (including ChatGPT)
    /// must keep using the frontmost-app PID resolved at summon time.
    func capturedTargetForApply() -> (
        writer: (any TextFieldWriter)?, pid: pid_t, strategy: TextApplyStrategy
    ) {
        if let localApplyTarget {
            return (writer: localApplyTarget, pid: applyTargetPID, strategy: .direct)
        }
        let writer = applyTargetElement.map(AXTextWriter.init(element:))
        return (
            writer: writer,
            pid: applyTargetPID,
            strategy: writer == nil ? .clipboardPaste : applyStrategy
        )
    }

    // MARK: - Public API

    /// Summon the floating bar (centered on screen). Captures the currently focused text field.
    func summon() {
        // The short delay is unchanged from before: it lets a status-bar menu that was
        // just clicked finish closing, so the focus read below is the user's field and
        // not the menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }

            Task { @MainActor in
                // Read the focused field now. This used to come from a cache updated on
                // timers, which is how a summon could show the previous one's context.
                //
                // Capture happens before the panel becomes key: for fallback targets
                // such as terminals, the source app's selection can be gone after that.
                guard let snapshot = SelectionCaptureService.shared.snapshotForCurrentFocus()
                else { return }
                let element = self.captureCurrentFocusedElement()
                let fallback = self.strategy(
                    for: element, role: snapshot.role, appName: snapshot.appName) == .clipboardPaste
                let prepared = await SelectionCaptureService.shared.prepare(
                    snapshot, policy: .refinementContext, allowKeyboardFallback: fallback)
                guard NSWorkspace.shared.frontmostApplication?.processIdentifier == snapshot.pid
                else { return }
                self.showCentered(for: prepared)
            }
        }
    }

    /// Legacy name kept for the menu/hotkey call site
    func summonForCurrentFocus() {
        summon()
    }

    /// Summon standalone Quick AI (⌃×2) without capturing any text or AX target
    /// from the frontmost app. Restores the last saved Quick AI thread.
    func summonQuickAI() {
        showQuickAICentered()
    }

    func startNewQuickAIChat() {
        guard sessionState.isSavedQuickAI else { return }
        refineTask?.cancel()
        refineTask = nil
        conversation = []
        let fallbackModelID = sessionState.selectedModelID ?? ModelStore.shared.selectedModelID
        sessionState.loadSavedSession(nil, fallbackModelID: fallbackModelID)
    }

    func switchQuickAISession(to id: UUID) {
        guard sessionState.isSavedQuickAI,
              let session = QuickAIChatStore.shared.session(id: id)
        else { return }
        refineTask?.cancel()
        refineTask = nil
        QuickAIChatStore.shared.selectSession(id)
        conversation = session.messages.map(\.refinementTurn)
        sessionState.loadSavedSession(session, fallbackModelID: ModelStore.shared.selectedModelID)
    }

    func deleteQuickAISession(_ id: UUID) {
        guard sessionState.isSavedQuickAI else { return }
        let deletingActive = sessionState.activeQuickAISessionID == id
        QuickAIChatStore.shared.deleteSession(id)
        if deletingActive {
            refineTask?.cancel()
            refineTask = nil
            let next = QuickAIChatStore.shared.lastOpenedSession()
            conversation = next?.messages.map(\.refinementTurn) ?? []
            sessionState.loadSavedSession(next, fallbackModelID: ModelStore.shared.selectedModelID)
        }
    }

    func selectQuickAIModel(_ modelID: UUID) {
        sessionState.selectedModelID = modelID
        if sessionState.isSavedQuickAI, let sessionID = sessionState.activeQuickAISessionID {
            QuickAIChatStore.shared.updateModel(modelID, for: sessionID)
        }
    }

    /// Hide the floating bar and clear any captured target.
    func hide() {
        guard isVisible else { return }
        heightChangeGeneration &+= 1
        refineTask?.cancel()
        refineTask = nil
        sessionStateCancellable = nil
        localSessionEvents = nil
        localSessionCancellable = nil
        panel?.orderOut(nil)
        isVisible = false
        currentSnapshot = nil

        // Propr's own window was the source, so it gets the keyboard back, as the
        // source app does when the bar closes over it.
        if let window = localApplyTarget?.textView?.window {
            window.makeKeyAndOrderFront(nil)
        }
        localApplyTarget = nil

        // Nothing to undo once the bar is dismissed, and the chat ends with it: the
        // history, answers and captured text are dropped rather than kept until the
        // next summon.
        lastApplyUndo = nil
        appliedRevisions = []
        conversation = []
        sessionState = FloatingBarSessionState()
        fallbackReplacesExistingInput = false
    }

}
