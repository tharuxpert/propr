import AppKit
import QuartzCore
import SwiftUI


/// Custom panel that can become key so SwiftUI TextFields inside can receive keyboard input.
/// We still keep nonactivatingPanel style so it doesn't steal activation from the original app aggressively.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}


// Presentation of the floating bar: building the panel, sizing it to its SwiftUI
// content and placing it on screen. Separated from the refine/apply logic, which is
// what the controller itself is about.
extension FloatingBarController {
    /// - Parameter localTarget: a text view inside Propr to write into, in place of
    ///   the focused field of another app.
    func showCentered(for snapshot: FieldSnapshot, localTarget: LocalTextWriter? = nil) {
        print("[Propr Bar] summon — showing centered for \(snapshot.appName)")

        // Fresh ID so SwiftUI recreates the view and resets all @State (prompt, hasApplied, etc.)
        summonID = UUID()
        contentHeight = 0
        sessionState = FloatingBarSessionState(
            startsInAskMode: RefinePreferences.startMode == .ask,
            isSavedQuickAI: false,
            selectedModelID: ModelStore.shared.selectedModelID
        )
        appliedRevisions = []
        conversation = []
        lastApplyUndo = nil

        localApplyTarget = localTarget
        localSessionEvents = nil
        localSessionCancellable = nil
        if localTarget != nil {
            applyTargetElement = nil
            applyTargetPID = snapshot.pid
            applyStrategy = .direct
        } else {
            applyTargetElement = captureCurrentFocusedElement()
            applyTargetPID = resolveTargetPID(from: applyTargetElement, fallback: snapshot.pid)
            applyStrategy = strategy(
                for: applyTargetElement, role: snapshot.role, appName: snapshot.appName)
        }
        let selectedText = snapshot.selectedText?.isEmpty == false ? snapshot.selectedText! : ""
        fallbackReplacesExistingInput = selectedText.isEmpty && !snapshot.fullText.isEmpty
        logTarget(snapshot: snapshot)
        currentSnapshot = snapshot

        presentPanel(for: snapshot)
    }

    /// Presents standalone Quick AI (⌃×2): skips AX/text capture completely and
    /// restores the last saved Quick AI session.
    func showQuickAICentered() {
        print("[Propr Bar] summon — showing Quick AI panel")

        refineTask?.cancel()
        refineTask = nil
        summonID = UUID()
        contentHeight = 0

        let lastSession = QuickAIChatStore.shared.lastOpenedSession()
        let fallbackModelID = ModelStore.shared.selectedModelID
        sessionState = FloatingBarSessionState(
            startsInAskMode: true,
            isSavedQuickAI: true,
            selectedModelID: lastSession?.modelID ?? fallbackModelID
        )
        sessionState.loadSavedSession(lastSession, fallbackModelID: fallbackModelID)

        appliedRevisions = []
        conversation = lastSession?.messages.map(\.refinementTurn) ?? []
        lastApplyUndo = nil

        localApplyTarget = nil
        localSessionEvents = nil
        localSessionCancellable = nil
        applyTargetElement = nil
        applyTargetPID = 0
        applyStrategy = .clipboardPaste
        fallbackReplacesExistingInput = false

        let emptySnapshot = FieldSnapshot(
            appName: "—", pid: 0, fullText: "", selectedText: nil, role: nil)
        currentSnapshot = emptySnapshot

        presentPanel(for: emptySnapshot)
    }

    private func presentPanel(for snapshot: FieldSnapshot) {
        ensurePanelExists()
        guard let panel, let hosting = hostingView else { return }
        heightChangeGeneration &+= 1
        if isMorphingPanel {
            // Supersede the previous summon's animation before reusing its panel.
            isMorphingPanel = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                panel.animator().setFrame(panel.frame, display: false)
            }
        }

        let view = AnyView(
            FloatingBarView(
                snapshot: snapshot,
                sessionState: sessionState,
                onRefine: { [weak self] prompt, intent in
                    self?.performRefine(context: prompt, snapshot: snapshot, intent: intent)
                },
                onStop: { [weak self] in self?.stopRefine() },
                onClose: { [weak self] in self?.hide() },
                onUndo: { [weak self] in self?.undoLastApply() },
                onNewChat: { [weak self] in self?.startNewQuickAIChat() },
                onSelectSession: { [weak self] id in self?.switchQuickAISession(to: id) },
                onDeleteSession: { [weak self] id in self?.deleteQuickAISession(id) },
                onSelectModel: { [weak self] id in self?.selectQuickAIModel(id) },
                onContentHeightChange: { [weak self, summonID] height in
                    // Not from inside SwiftUI's layout pass.
                    DispatchQueue.main.async {
                        guard let self, self.isVisible, self.summonID == summonID else { return }
                        self.contentHeightChanged(to: height)
                    }
                }
            )
            .id(summonID)
        )

        hosting.rootView = view
        hosting.setFrameSize(viewSize(for: snapshot))

        sizePanelToFitContent(recenter: true)
        observeSessionStateForResizing()

        panel.alphaValue = 0
        panel.orderFront(nil)
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            panel.animator().alphaValue = 1
        }

        isVisible = true
    }

    /// The bar eases to a new height while the panel jumps to it. Growing, that is
    /// fine: the panel makes room and the bar eases into it. Shrinking, the panel
    /// would cut the bar off as it eased, so it waits for the bar to finish.
    func contentHeightChanged(to height: CGFloat) {
        heightChangeGeneration &+= 1
        let generation = heightChangeGeneration
        // Rewrapping during the width change can produce several intermediate
        // heights. Keep the latest measurement without restarting the animation.
        if isMorphingPanel {
            contentHeight = height
            return
        }
        let shrinking = height < contentHeight

        guard shrinking else {
            contentHeight = height
            sizePanelToFitContent(recenter: false)
            return
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self, self.heightChangeGeneration == generation else { return }
            self.contentHeight = height
            self.sizePanelToFitContent(recenter: false)
        }
    }

    /// Resizes the panel to whatever height its SwiftUI content currently needs.
    ///
    /// - Parameter recenter: `true` on first show. On later updates the top edge is
    ///   pinned instead, so the bar grows downward rather than jumping under the
    ///   cursor when an error appears.
    func sizePanelToFitContent(recenter: Bool) {
        guard !isMorphingPanel, let panel, let hosting = hostingView else { return }

        hosting.layoutSubtreeIfNeeded()

        // The panel only ever grows past its base size. Until SwiftUI has measured
        // the new content there is no height yet, and the base size stands in.
        let base = baseContentSize
        let size = NSSize(
            width: base.width,
            height: max(base.height, ceil(contentHeight))
        )

        guard size != panel.frame.size || recenter else { return }

        if recenter {
            centerPanel(size: size)
            hosting.setFrameSize(size)
            // The window shadow traces the drawn shapes, which just changed.
            panel.invalidateShadow()
        } else {
            let current = panel.frame
            let widthChanged = abs(size.width - current.width) > 0.5
            // Expand symmetrically around center when switching width, and keep the
            // top edge pinned so the panel grows downward. AppKit origins are bottom-left.
            var origin = CGPoint(
                x: widthChanged ? current.midX - size.width / 2 : current.origin.x,
                y: current.maxY - size.height
            )
            if let visibleFrame = (panel.screen ?? NSScreen.main)?.visibleFrame {
                let insetFrame = visibleFrame.insetBy(dx: 16, dy: 16)
                origin.x = min(
                    max(origin.x, insetFrame.minX),
                    max(insetFrame.minX, insetFrame.maxX - size.width)
                )
                origin.y = min(
                    max(origin.y, insetFrame.minY),
                    max(insetFrame.minY, insetFrame.maxY - size.height)
                )
            }
            let targetFrame = NSRect(origin: origin, size: size)

            if widthChanged && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                isMorphingPanel = true
                NSAnimationContext.runAnimationGroup({ ctx in
                    ctx.duration = 0.28
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    ctx.allowsImplicitAnimation = true
                    panel.animator().setFrame(targetFrame, display: true)
                }, completionHandler: { [weak self, summonID] in
                    Task { @MainActor in
                        guard let self, self.summonID == summonID else { return }
                        self.isMorphingPanel = false
                        guard self.isVisible else { return }
                        self.panel?.invalidateShadow()
                        self.sizePanelToFitContent(recenter: false)
                    }
                })
            } else {
                panel.setFrame(targetFrame, display: true)
                hosting.setFrameSize(size)
                // The window shadow traces the drawn shapes, which just changed.
                panel.invalidateShadow()
            }
        }
    }

    /// Watches the session state so the panel can grow/shrink as content changes.
    func observeSessionStateForResizing() {
        sessionStateCancellable = sessionState.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self, summonID] _ in
                // objectWillChange fires before the value is applied, so resize on
                // the next runloop pass once SwiftUI has rendered the new content.
                DispatchQueue.main.async {
                    guard let self, self.isVisible, self.summonID == summonID else { return }
                    self.sizePanelToFitContent(recenter: false)
                }
            }
    }

    func centerPanel(size: NSSize) {
        if let origin = originBelowLocalTarget(size: size) {
            panel?.setFrame(NSRect(origin: origin, size: size), display: true)
            return
        }

        guard let screen = NSScreen.main else {
            panel?.setFrame(NSRect(origin: .zero, size: size), display: true)
            return
        }

        let screenFrame = screen.visibleFrame
        let origin = CGPoint(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.midY - size.height / 2
        )

        panel?.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    /// Under the window of a text view inside Propr, so the bar does not cover the
    /// practice it is working on. It grows downward, away from that window. Nil when
    /// there is no such target, or no room beneath it.
    private func originBelowLocalTarget(size: NSSize) -> CGPoint? {
        guard let window = localApplyTarget?.textView?.window,
            let screen = window.screen ?? NSScreen.main
        else { return nil }

        let gap: CGFloat = 16
        let bounds = screen.visibleFrame
        let top = window.frame.minY - gap
        // Room for the bar plus some of its growth (an answer or an error).
        guard top - size.height - 120 >= bounds.minY else { return nil }

        let x = min(max(window.frame.midX - size.width / 2, bounds.minX), bounds.maxX - size.width)
        return CGPoint(x: x, y: top - size.height)
    }

    func ensurePanelExists() {
        guard panel == nil else { return }

        // Provisional; sizePanelToFitContent settles the real size once content exists.
        let contentRect = NSRect(origin: .zero, size: baseContentSize)

        let newPanel = FloatingPanel(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        newPanel.isFloatingPanel = true
        newPanel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.floatingWindow)))
        newPanel.hidesOnDeactivate = false
        // A window shadow on a clear borderless panel is derived from the drawn alpha,
        // and since the bar became Liquid Glass that alpha includes the quick prompt
        // pills. The shadow then hugs their capsules, and its inner edge reads as a
        // hard black outline around them. Glass draws its own elevation, so the window
        // shadow goes on 26+. The older vibrancy path fills the bar and still needs it.
        if #available(macOS 26.0, *) {
            newPanel.hasShadow = false
        } else {
            newPanel.hasShadow = true
        }
        newPanel.backgroundColor = .clear
        newPanel.isOpaque = false
        newPanel.ignoresMouseEvents = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // macOS 14 needs AppKit background dragging. Later versions use the header gesture.
        if #unavailable(macOS 15.0) {
            newPanel.isMovableByWindowBackground = true
        }

        // We rely on .nonactivatingPanel style + not calling makeKeyAndOrderFront in ways that activate us.
        // canBecomeKey is get-only on NSWindow in this SDK; the style mask is the correct signal.

        let hosting = FloatingPanelHostingView(
            rootView: AnyView(
                FloatingBarView(
                    snapshot: FieldSnapshot(
                        appName: "—", pid: 0, fullText: "", selectedText: nil,
                        role: nil),
                    sessionState: sessionState,
                    onRefine: { _, _ in },
                    onStop: {},
                    onClose: {},
                    onUndo: nil
                )))
        hosting.frame = contentRect
        hosting.autoresizingMask = [.width, .height]
        // The panel is sized by hand from the height SwiftUI reports. Left to the
        // hosting view's constraints, AppKit grows the window from its bottom edge
        // first, jumping the bar up before it is moved back.
        hosting.sizingOptions = []

        newPanel.contentView = hosting

        self.panel = newPanel
        self.hostingView = hosting
    }

    /// The bar's resting size: the source strip over the composer row.
    /// `sizePanelToFitContent` grows past this when needed (a wrapped error message)
    /// but never below it.
    var baseContentSize: NSSize {
        if sessionState.isThreadMode {
            return NSSize(width: 640, height: 500)
        }
        return NSSize(width: 500, height: 74)
    }

    func viewSize(for snapshot: FieldSnapshot) -> NSSize {
        baseContentSize
    }

}
