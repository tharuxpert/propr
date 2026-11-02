import AppKit
import SwiftUI

/// Select a word, press Fn, and the real Lookup panel opens on it.
struct LookUpPractice: View {
    @Binding var isDone: Bool

    /// Whether the word is selected right now.
    @State private var hasSelection = false
    /// What Fn last looked up when it was not the word. Empty for no selection.
    @State private var missedQuery: String?

    private static let word = "meticulous"
    private static let sample =
        "The lighthouse keeper kept a meticulous log of every ship that passed in the night."

    private let shortcutConflicts = ShortcutConflictMonitor.shared
    /// The Fn conflict as first seen here, kept once fixed so the fix shows as ticked.
    @State private var seenFnConflict: ShortcutConflict?

    /// Fn also doing something of its own is worth knowing before pressing it. Live:
    /// onboarding re-checks it while open.
    private var fnConflict: ShortcutConflict? {
        shortcutConflicts.conflicts.first {
            if case .fnKey = $0.kind { return true }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PracticeIntro(
                title: "Look Up",
                text: "Get a quick answer about any text you select, from Google or your AI model.")

            PracticeTextView(
                text: Self.sample,
                highlight: Self.word,
                handlers: .init(onLookUp: lookedUp),
                onSelectionChange: { selection in
                    // Live, so deselecting the word or selecting something else
                    // takes the tick back off.
                    let selected = Self.isWord(selection)
                    guard selected != hasSelection else { return }
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        hasSelection = selected
                        if selected { missedQuery = nil }
                    }
                }
            )
            .practiceSurface()

            VStack(alignment: .leading, spacing: 10) {
                PracticeStepRow(
                    number: 1, isDone: hasSelection || isDone, isCurrent: !hasSelection && !isDone
                ) {
                    Text("Double-click ") + Text(Self.word).bold() + Text(" to select it")
                }
                PracticeStepRow(number: 2, isDone: isDone, isCurrent: hasSelection && !isDone) {
                    HStack(spacing: 6) {
                        Text("Press")
                        PracticeKeyCap(label: "fn", isWaiting: hasSelection && !isDone)
                        Text("to look it up")
                    }
                }
            }

            if let missedQuery, !isDone {
                PracticeHint(
                    text: missedQuery.isEmpty
                        ? "Nothing was selected. Double-click \(Self.word) first, then press Fn."
                        : "That looked up “\(missedQuery)”. Select just \(Self.word), then press Fn.")
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if !TriggerPreferences.fnLookupEnabled {
                PracticeWarning(text: "Look up with Fn is turned off in Propr's General settings.")
            } else if let seen = seenFnConflict {
                ShortcutConflictList(
                    conflicts: [fnConflict ?? seen],
                    resolved: fnConflict == nil ? [seen.id] : [])
            }

            if isDone {
                PracticeSuccessNote(text: "That's Look Up. Select text in any app and press Fn.")
            }
        }
        .onChange(of: fnConflict, initial: true) { _, conflict in
            if let conflict { seenFnConflict = conflict }
        }
    }

    /// Counts only a lookup of the word asked for. Fn on nothing, or on other text,
    /// still opens the panel, as it would anywhere, but says what to do instead.
    private func lookedUp(_ query: String) {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            if Self.isWord(query) {
                isDone = true
            } else {
                missedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }

    /// The word on its own, give or take the space and punctuation a double-click
    /// or a drag can pick up around it.
    private static func isWord(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
            .caseInsensitiveCompare(word) == .orderedSame
    }
}
