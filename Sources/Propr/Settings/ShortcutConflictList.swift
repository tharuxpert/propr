import AppKit
import SwiftUI

/// The current shortcut conflicts, re-checked whenever Propr becomes active, so
/// changing the setting in System Settings and switching back clears a warning
/// without reopening anything.
@MainActor
@Observable
final class ShortcutConflictMonitor {
    static let shared = ShortcutConflictMonitor()

    private(set) var conflicts = ShortcutConflictDetector.current()

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { ShortcutConflictMonitor.shared.refresh() }
        }
    }

    func refresh() {
        let latest = ShortcutConflictDetector.current()
        if latest != conflicts { conflicts = latest }
    }

    /// Also re-checked several times a second while onboarding is open, as Scry's
    /// onboarding does. There the user fixes the setting with System Settings in
    /// front, and Propr does not become active again to notice; this way the warning
    /// clears while they watch. Counted, so overlapping pages can each ask for it.
    func startWatching() {
        watchers += 1
        guard pollTask == nil else { return }
        refresh()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(400))
                self?.refresh()
            }
        }
    }

    func stopWatching() {
        watchers = max(0, watchers - 1)
        guard watchers == 0 else { return }
        pollTask?.cancel()
        pollTask = nil
    }

    @ObservationIgnored private var watchers = 0
    @ObservationIgnored private var pollTask: Task<Void, Never>?
}

/// Lists shortcut conflicts with the fix for each and a link to the right System
/// Settings pane.
struct ShortcutConflictList: View {
    let conflicts: [ShortcutConflict]
    /// Conflicts the user has since fixed. Shown ticked rather than removed, where a
    /// page wants them to see the fix land.
    var resolved: Set<ShortcutConflict.ID> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(conflicts) { conflict in
                let isResolved = resolved.contains(conflict.id)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: isResolved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(isResolved ? .green : .orange)
                        .contentTransition(.symbolEffect(.replace))
                        .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(isResolved ? conflict.resolvedTitle : conflict.title)
                            .font(.callout.weight(.medium))
                        if !isResolved {
                            Text(conflict.fix)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer(minLength: 8)

                    if !isResolved {
                        Button("Open…") { NSWorkspace.shared.open(conflict.settingsPaneURL) }
                            .controlSize(.small)
                            .help("Open the System Settings pane for this shortcut")
                    }
                }
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: resolved)
    }
}
