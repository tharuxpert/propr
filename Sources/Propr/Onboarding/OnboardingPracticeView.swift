import SwiftUI

/// Onboarding's last page: a practice run of Look Up, then of Refine when there is a
/// model to refine with, on sample text inside this window.
///
/// The triggers are the real ones and so are the Lookup panel and the bar. Only the
/// text is Propr's own, reached through `PracticeField`.
struct OnboardingPracticeView: View {
    /// Refine needs a model. Without one the practice is Look Up alone.
    let includesRefine: Bool
    let onFinish: () -> Void

    private enum Step: Int {
        case lookUp, refine
    }

    @State private var step = Step.lookUp
    @State private var lookUpDone = false
    @State private var refineDone = false

    private var stepCount: Int { includesRefine ? 2 : 1 }

    private var isLastStep: Bool {
        step == .refine || !includesRefine
    }

    private var isCurrentStepDone: Bool {
        step == .lookUp ? lookUpDone : refineDone
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 28)
                .padding(.top, 12)
                .padding(.bottom, 18)

            ZStack(alignment: .top) {
                switch step {
                case .lookUp:
                    LookUpPractice(isDone: $lookUpDone, showsRefineNote: !includesRefine)
                        .transition(pageTransition)
                case .refine:
                    RefinePractice(isDone: $refineDone)
                        .transition(pageTransition)
                }
            }
            .padding(.horizontal, 28)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .clipped()

            footer
                .padding(.horizontal, 28)
                .padding(.top, 22)
                .padding(.bottom, 24)
        }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            if stepCount > 1 {
                Text("Practice \(step.rawValue + 1) of \(stepCount)")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                    .contentTransition(.numericText())
            }
            Text("Try It Out")
                .font(.largeTitle.weight(.semibold))
        }
    }

    private var footer: some View {
        HStack {
            // Always there: the practice is a help, never a gate. Skips this step
            // only, so skipping Look Up still offers Refine.
            Button("Skip", action: advance)
                .buttonStyle(.link)
                .foregroundStyle(.secondary)

            Spacer()

            Button(isLastStep ? "Finish" : "Next", action: advance)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
                .disabled(!isCurrentStepDone)
        }
    }

    private var pageTransition: AnyTransition {
        .asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .move(edge: .leading).combined(with: .opacity))
    }

    private func advance() {
        guard !isLastStep else {
            onFinish()
            return
        }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) {
            step = .refine
        }
    }
}
