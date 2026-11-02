import SwiftUI

/// One instruction in a practice: a numbered circle that turns into a check once
/// it is done. The current one is at full strength, the ones after it fade back.
struct PracticeStepRow<Content: View>: View {
    let number: Int
    let isDone: Bool
    let isCurrent: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ZStack {
                Circle()
                    .fill(isDone ? Color.green : isCurrent ? Color.accentColor : Color.primary.opacity(0.12))
                if isDone {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                } else {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(isCurrent ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                        .transition(.opacity)
                }
            }
            .frame(width: 20, height: 20)
            // Lines the circle up with the text's first line rather than its top.
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }

            content
                .font(.callout)
                .foregroundStyle(isDone || isCurrent ? .primary : .secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .opacity(isDone || isCurrent ? 1 : 0.55)
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isDone)
        .animation(.easeOut(duration: 0.2), value: isCurrent)
    }
}

/// A key drawn as a keycap, for "press fn" and "double-tap ⌘". While it is the key to
/// press it breathes, to draw the eye there.
struct PracticeKeyCap: View {
    let label: String
    var isWaiting = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
    }

    var body: some View {
        Text(label)
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 7)
            .frame(minWidth: 26, minHeight: 22)
            .background(shape.fill(Color.primary.opacity(0.08)))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5))
            .overlay(alignment: .bottom) {
                // The keycap's lower lip.
                shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                    .mask(alignment: .bottom) { Rectangle().frame(height: 3) }
            }
            .phaseAnimator([false, true]) { cap, pulsed in
                let pulse = isWaiting && pulsed && !reduceMotion
                cap
                    .overlay(
                        shape.strokeBorder(Color.accentColor, lineWidth: 1.5)
                            .opacity(isWaiting ? (pulse ? 0.9 : 0.3) : 0))
                    .scaleEffect(pulse ? 1.06 : 1)
            } animation: { _ in
                .easeInOut(duration: 0.7)
            }
            .fixedSize()
            .accessibilityLabel(label)
    }
}

/// Shown once a practice is done: what was just learnt, in a line.
struct PracticeSuccessNote: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.green)
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.green.opacity(0.1)))
        .transition(.scale(scale: 0.96).combined(with: .opacity))
    }
}

/// Over the locked Refine practice: what it needs, and the button that adds it.
struct RefineProviderPrompt: View {
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(.tint)
            Text("Refine needs an AI provider")
                .font(.headline)
            Text("Connect any OpenAI-compatible service with your own API key to try it.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add Provider…", action: onAdd)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
    }
}
