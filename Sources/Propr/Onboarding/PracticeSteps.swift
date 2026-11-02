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

/// Double-tap ⌘ in a rough message, ask for a rewrite, and the bar writes it back.
///
/// Without a model the step says so and offers to add a provider, then turns into
/// the practice in place once one is added.
struct RefinePractice: View {
    @Binding var isDone: Bool

    @State private var hasSummoned = false
    @State private var modelStore = ModelStore.shared
    @State private var editor: ProviderEditor?

    private var hasModel: Bool { modelStore.selectedModel() != nil }

    private static let sample = "hey cant make it tmrw, can we do thursday instead? sry for the late notice"

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PracticeIntro(
                title: "Refine",
                text: "Rewrite, fix or reply to text right where you type it, in any app.")

            if hasModel {
                practice
                    .transition(.opacity)
            } else {
                // The system's empty state, flat in the page: what is missing and the
                // one action that fixes it.
                ContentUnavailableView {
                    Label("No AI Provider Yet", systemImage: "text.cursor")
                } description: {
                    Text("Refine rewrites text with a model from a provider you choose. Add one to try it here.")
                } actions: {
                    Button("Add Provider…") { editor = .add }
                }
                .transition(.opacity)
            }

            if hasModel && !TriggerPreferences.refineDoubleTapEnabled {
                PracticeWarning(text: "Double-tap ⌘ is turned off in Propr's General settings.")
            }

            if isDone {
                PracticeSuccessNote(
                    text: "That's Refine. Undo in the bar puts the original back, and Esc closes it.")
            }
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: hasModel)
        .providerEditorSheet($editor)
    }

    /// The sample message and the steps.
    private var practice: some View {
        VStack(alignment: .leading, spacing: 14) {
            PracticeTextView(
                text: Self.sample,
                isEditable: true,
                handlers: .init(onRefine: summoned),
                onTextChange: { text in
                    // Done once the bar has written something back. Typing before
                    // summoning it is just editing the practice text.
                    if hasSummoned && text != Self.sample && !isDone {
                        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { isDone = true }
                    }
                }
            )
            .practiceSurface()

            VStack(alignment: .leading, spacing: 10) {
                PracticeStepRow(number: 1, isDone: hasSummoned, isCurrent: !hasSummoned) {
                    HStack(spacing: 6) {
                        Text("With the cursor in the message, double-tap")
                        PracticeKeyCap(label: "⌘", isWaiting: !hasSummoned)
                    }
                }
                PracticeStepRow(number: 2, isDone: isDone, isCurrent: hasSummoned && !isDone) {
                    Text("Pick a quick prompt, or type something like ")
                        + Text("make it polite").italic()
                        + Text(", then press Return")
                }
            }
        }
    }

    private func summoned() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { hasSummoned = true }
    }
}

// MARK: - Shared pieces

private struct PracticeIntro: View {
    let title: String
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.title3.weight(.semibold))
            Text(text)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Something in Propr's own settings that would stop the practice working.
private struct PracticeWarning: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}

/// A nudge after a try that did not count.
private struct PracticeHint: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "info.circle.fill")
                .foregroundStyle(.blue)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
    }
}

private extension View {
    /// The practice text's box: a text-field background, so it reads as somewhere
    /// text lives rather than as a label.
    func practiceSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return background(shape.fill(Color(nsColor: .textBackgroundColor)))
            .overlay(shape.strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.5))
            .clipShape(shape)
    }
}
