import SwiftUI
import AppKit
@preconcurrency import ApplicationServices
import Combine

extension Notification.Name {
    static let proprOpenSettings = Notification.Name("proprOpenSettings")
}

@main
struct ProprApp: App {
    // Access the single long-lived instances that live on the AppDelegate.
    // This avoids duplicate managers and controllers in a menu-bar-only LSUIElement app.
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    private var accessibility: AccessibilityManager { appDelegate.accessibility }

    init() {
        // Nothing extra — the delegate wires everything in applicationDidFinishLaunching.
    }

    var body: some Scene {
        // Dummy scene to keep the SwiftUI app lifecycle happy in this LSUIElement app.
        // The actual Settings window is created manually for reliable opening from the menu.
        WindowGroup {
            EmptyView()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 0, height: 0)
    }
}

// MARK: - App Delegate (gives us the most reliable "app finished launching" hook)
// Marked @MainActor because it owns @MainActor-isolated objects (AccessibilityManager, controller)
// and all delegate callbacks + AX work happen on the main thread anyway.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    // Long-lived core objects owned by the delegate (reliable lifetime in LSUIElement apps).
    let accessibility = AccessibilityManager.shared
    // Eagerly created so menu/hotkey summons can reuse one controller for the app lifetime.
    private let floatingBarController: FloatingBarController
    private let searchPanelController: SearchPanelController
    private var searchTriggerService: SearchTriggerService?
    private var searchGeneration = 0

    // Double-tap modifier detection for quick summon
    private let commandTapDetector = CommandDoubleTapDetector()
    private let controlTapDetector = ControlDoubleTapDetector()
    private var commandKeyMonitor: Any?
    /// Sees the presses in Propr's own windows, which the global monitor never does.
    /// Onboarding's practice acts on ⌘×2; ⌃×2 works from Propr's windows too.
    private var commandKeyLocalMonitor: Any?

    // Lazily-created windows presented manually via NSWindow + NSHostingView.
    // This is required for reliable "Settings..." / "Manage Models..." and first-launch
    // onboarding in a pure LSUIElement (menu-bar-only) agent app.
    // Internal rather than private: AppDelegate+Windows.swift needs them, and
    // Swift's `private` is scoped to the file.
    var onboardingWindow: NSWindow?
    var settingsWindow: NSWindow?

    static let summonFloatingBarNotification = Notification.Name("ProprSummonFloatingBar")
    static let summonQuickAINotification = Notification.Name("ProprSummonQuickAI")

    /// True when Xcode launched this process as the host for the unit tests.
    static var isHostingTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }

    // Allow the AppKit menu controller to trigger onboarding/permission UI without tight coupling.
    static weak var shared: AppDelegate?

    override init() {
        floatingBarController = FloatingBarController()
        searchPanelController = SearchPanelController()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self

        // The test suite runs inside a copy of the app. Without this it would add a
        // second menu bar icon and a second ⌘⌘ listener for the length of the run.
        guard !Self.isHostingTests else { return }

        // Kick an initial permission check
        accessibility.startMonitoring()
        accessibility.checkPermission(prompt: false)

        // Double-Command key summon
        setupDoubleCommandHotkey()
        setupSearchLookupTriggers()

        // Reliable way for menu bar items (and anything) to summon the bar
        NotificationCenter.default.addObserver(
            forName: Self.summonFloatingBarNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.summonFloatingBar()
            }
        }

        NotificationCenter.default.addObserver(
            forName: Self.summonQuickAINotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.summonQuickAI()
            }
        }

        // Full AppKit status item for reliable menubar (no SwiftUI menu flicker)
        StatusItemController.shared.setup()

        // Listen for requests to open Settings (from AppKit menu items like "Settings..." and "Manage Models...")
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(openSettingsWindow(_:)),
            name: .proprOpenSettings,
            object: nil
        )

        // This is the most reliable place to decide to show onboarding on a true cold launch.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            MainActor.assumeIsolated {
                self?.showOnboardingIfNeededOnLaunch()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        searchTriggerService?.stop()
        searchTriggerService = nil
        if let commandKeyMonitor {
            NSEvent.removeMonitor(commandKeyMonitor)
        }
        commandKeyMonitor = nil
        if let commandKeyLocalMonitor {
            NSEvent.removeMonitor(commandKeyLocalMonitor)
        }
        commandKeyLocalMonitor = nil
    }

    private func setupDoubleCommandHotkey() {
        // The handler is a `nonisolated static` function, passed by reference — not a
        // closure written here.
        //
        // A closure written inside this method inherits the class's @MainActor
        // isolation (it is not @Sendable), and because it is handed to an Objective-C
        // API the compiler cannot vouch for, Swift inserts a runtime "am I on the main
        // actor?" assertion at its entry. That assertion is what was crashing — every
        // report was EXC_BAD_ACCESS inside swift_task_isCurrentExecutor, called from
        // this callback. Removing captures or changing the body does not help, because
        // neither changes the inherited isolation. Declaring the handler nonisolated
        // does: there is then no assertion to run.
        //
        // Key presses and clicks are watched too: they are what tell a ⌘ tap apart
        // from ⌘ used in a shortcut such as ⌘C or ⌘-click.
        let mask: NSEvent.EventTypeMask = [
            .flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
        commandKeyMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: mask,
            handler: AppDelegate.handleCommandHotkeyEvent
        )
        commandKeyLocalMonitor = NSEvent.addLocalMonitorForEvents(
            matching: mask,
            handler: AppDelegate.handleLocalCommandHotkeyEvent
        )
    }

    /// Runs on AppKit's event-monitor callback. Nonisolated by declaration, so no
    /// actor-isolation check is emitted at its entry.
    nonisolated private static func handleCommandHotkeyEvent(_ event: NSEvent) {
        forwardCommandHotkeyEvent(event, onlyForPractice: false)
    }

    /// The same, for Propr's own windows. Ignored unless onboarding's practice is
    /// the key window, so a double ⌘ in Settings or the Lookup panel still does
    /// nothing, as it always has.
    nonisolated private static func handleLocalCommandHotkeyEvent(_ event: NSEvent) -> NSEvent? {
        forwardCommandHotkeyEvent(event, onlyForPractice: true)
        return event
    }

    nonisolated private static func forwardCommandHotkeyEvent(_ event: NSEvent, onlyForPractice: Bool) {
        // Read only Sendable values; the NSEvent itself must not be carried into the
        // task. keyCode is only valid on keyboard events, so mouse events skip it.
        guard event.type == .flagsChanged else {
            Task { @MainActor in
                AppDelegate.shared?.controlTapDetector.interrupt()
                guard !onlyForPractice || PracticeField.active != nil else { return }
                AppDelegate.shared?.commandTapDetector.interrupt()
            }
            return
        }
        let keyCode = event.keyCode
        let flags = event.modifierFlags
        let time = event.timestamp

        // Enqueue onto the main actor. Creating a Task does not ask the runtime which
        // executor we are currently on, which is the call that was failing.
        Task { @MainActor in
            AppDelegate.shared?.handleControlFlagsChanged(keyCode: keyCode, flags: flags, at: time)
            guard !onlyForPractice || PracticeField.active != nil else { return }
            AppDelegate.shared?.handleCommandFlagsChanged(keyCode: keyCode, flags: flags, at: time)
        }
    }

    /// Feeds a modifier change to the detector, summoning the bar on a double tap.
    @MainActor
    private func handleCommandFlagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, at time: TimeInterval) {
        if commandTapDetector.flagsChanged(keyCode: keyCode, flags: flags, at: time),
            TriggerPreferences.refineDoubleTapEnabled
        {
            summonFloatingBar()
        }
    }

    /// Feeds a modifier change to the Control detector, summoning Quick AI on a double tap.
    @MainActor
    private func handleControlFlagsChanged(keyCode: UInt16, flags: NSEvent.ModifierFlags, at time: TimeInterval) {
        if controlTapDetector.flagsChanged(keyCode: keyCode, flags: flags, at: time),
            TriggerPreferences.quickAIDoubleTapEnabled
        {
            summonQuickAI()
        }
    }

    @MainActor
    func summonQuickAI() {
        guard ModelStore.shared.selectedModel() != nil else { return }
        searchGeneration += 1
        searchPanelController.hide()
        if floatingBarController.isVisible && floatingBarController.sessionState.isSavedQuickAI {
            floatingBarController.panel?.makeKey()
            return
        }
        floatingBarController.summonQuickAI()
    }

    @MainActor
    func summonFloatingBar() {
        // Same rule as the menu bar's Show Floating Bar: until Propr can read the field
        // and has a model, the bar could only open on an error.
        guard AccessibilityManager.shared.hasPermission, ModelStore.shared.selectedModel() != nil
        else { return }
        searchGeneration += 1
        searchPanelController.hide()
        if let practice = PracticeField.active {
            floatingBarController.summon(into: practice, events: PracticeField.barEvents)
            PracticeField.didRefine()
            return
        }
        floatingBarController.summonForCurrentFocus()
    }

    private func setupSearchLookupTriggers() {
        searchPanelController.onDismiss = { [weak self] in
            self?.searchGeneration += 1
            SelectionCaptureService.shared.clearPreClickSelection()
        }
        let triggers = SearchTriggerService(
            onFn: { [weak self] in
                guard let self else { return }
                if let practice = PracticeField.active {
                    self.lookUp(inPractice: practice)
                    return
                }
                SelectionCaptureService.shared.clearPreClickSelection()
                let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
                self.summonSearch(pid: pid, gestureID: nil, near: nil)
            },
            onMouseDown: { gestureID, pid, point in
                SelectionCaptureService.shared.recordMouseDown(
                    gestureID: gestureID, pid: pid, at: point)
            },
            onForceClick: { [weak self] gestureID, pid, point in
                self?.summonSearch(pid: pid, gestureID: gestureID, near: point)
            }
        )
        triggers.isFnEnabled = { TriggerPreferences.fnLookupEnabled }
        triggers.isForceClickEnabled = { TriggerPreferences.forceClickLookupEnabled }
        searchTriggerService = triggers
        triggers.start()
    }

    /// Onboarding's practice: the selection comes straight from Propr's own text
    /// view rather than through Accessibility, and the real panel opens under it.
    private func lookUp(inPractice view: NSTextView) {
        searchGeneration += 1
        let selection = PracticeField.selection(in: view)
        floatingBarController.hide()
        searchPanelController.show(query: selection.text, near: selection.point)
        PracticeField.didLookUp(selection.text)
    }

    private func summonSearch(pid: pid_t, gestureID: UUID?, near point: CGPoint?) {
        guard pid != 0, pid != getpid() else { return }
        searchGeneration += 1
        let generation = searchGeneration

        Task { @MainActor [weak self] in
            let query = await SelectionCaptureService.shared.lookupSelection(
                pid: pid, gestureID: gestureID, at: point) ?? ""
            guard let self, self.searchGeneration == generation,
                NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            else { return }

            self.floatingBarController.hide()
            self.searchPanelController.show(query: query, near: point)
        }
    }
}
