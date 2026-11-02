import SwiftUI

/// Double-tap ⌘ in a rough message, ask for a rewrite, and the bar writes it back.
/// Then the other half of the bar: Tab to Ask, which answers a question about the
/// text in the bar and leaves the text alone.
///
/// Without a model the step says so and offers to add a provider, then turns into
/// the practice in place once one is added.
struct RefinePractice: View {
    /// Both halves: an edit written back, and an answer in Ask mode.
    @Binding var isDone: Bool

    @State private var hasSummoned = false
    @State private var hasEdited = false
    @State private var isAskMode = false
    @State private var hasAsked = false
    /// An answer came back in Edit mode, where the model chose to answer. Worth a
    /// nudge, since the step is about the mode that always answers.
    @State private var answeredInEditMode = false
    @State private var modelStore = ModelStore.shared
    @State private var editor: ProviderEditor?

    private var hasModel: Bool { modelStore.selectedModel() != nil }

    private static let sample = "hey cant make it tmrw, can we do thursday instead? sry for the late notice"
    private static let spring = Animation.spring(response: 0.4, dampingFraction: 0.8)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PracticeIntro(
                title: "Refine",
                text: "Rewrite text right where you type it, or ask about it, in any app.")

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

            if let hint {
                PracticeHint(text: hint)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }

            if isDone {
                PracticeSuccessNote(
                    text: "That's Refine. Edit writes into your text, Ask answers in the bar and leaves it alone.")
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
                handlers: .init(
                    onRefine: summoned,
                    onAskModeChange: { isAsk in withAnimation(Self.spring) { isAskMode = isAsk } },
                    onAnswer: answered),
                onTextChange: { text in
                    // An edit once the bar has written something back. Typing before
                    // summoning it is just editing the practice text.
                    if hasSummoned && text != Self.sample && !hasEdited {
                        complete { hasEdited = true }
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
                PracticeStepRow(number: 2, isDone: hasEdited, isCurrent: hasSummoned && !hasEdited) {
                    Text("Pick a quick prompt, or type something like ")
                        + Text("make it polite").italic()
                        + Text(", then press Return")
                }
                // Revealed once there is something to contrast it with.
                if hasEdited || hasAsked {
                    PracticeStepRow(number: 3, isDone: hasAsked, isCurrent: hasEdited && !hasAsked) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text("Press")
                                PracticeKeyCap(label: "tab", isWaiting: hasEdited && !isAskMode && !hasAsked)
                                Text("in the bar to switch to Ask")
                            }
                            (Text("then ask something like ")
                                + Text("what's the tone here?").italic())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    /// What to do differently, when the last thing the user did was not the step.
    private var hint: String? {
        guard hasModel, !isDone else { return nil }
        if hasSummoned && isAskMode && !hasEdited {
            return "You're in Ask mode, which only answers. Press Tab to switch to Edit."
        }
        if answeredInEditMode && hasEdited && !hasAsked {
            return "Edit mode answered that one itself. Ask mode always answers and never touches your text."
        }
        return nil
    }

    private func summoned() {
        withAnimation(Self.spring) { hasSummoned = true }
    }

    private func answered(inAskMode: Bool) {
        if inAskMode {
            complete { hasAsked = true }
        } else {
            withAnimation(Self.spring) { answeredInEditMode = true }
        }
    }

    /// Records a half of the practice, and the whole once both are in.
    private func complete(_ change: () -> Void) {
        withAnimation(Self.spring) {
            change()
            isDone = hasEdited && hasAsked
        }
    }
}
