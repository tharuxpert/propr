import SwiftUI

/// One item on the setup page's checklist: its state, a short title, one line of
/// detail and the action that moves it on. The rows share a single box, the way
/// macOS's own setup screens list what they need.
struct OnboardingChecklistRow<Icon: View, Accessory: View>: View {
    let title: String
    var isOptional = false
    let detail: String
    @ViewBuilder let icon: Icon
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(spacing: 10) {
            icon
                .font(.title3)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.body.weight(.medium))
                    if isOptional {
                        Text("Optional")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .overlay(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(.separator))
                    }
                }
                Text(detail)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
            }

            Spacer(minLength: 8)

            accessory
        }
        .padding(.vertical, 4)
    }
}

/// A step's state: a green check once done, an empty circle until then. Neutral
/// rather than a warning, since nothing has gone wrong on a first run.
struct OnboardingStatusIcon: View {
    let isDone: Bool

    var body: some View {
        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
            .contentTransition(.symbolEffect(.replace))
    }
}

/// A shortcut that would fire alongside Look Up, ticked once the user changes it so
/// they see the fix land.
struct OnboardingConflictRow: View {
    let conflict: ShortcutConflict
    let isResolved: Bool

    var body: some View {
        OnboardingChecklistRow(
            title: conflict.gestureName,
            detail: isResolved ? "Free for Look Up." : conflict.shortDescription
        ) {
            Image(systemName: isResolved ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isResolved ? .green : .orange)
                .contentTransition(.symbolEffect(.replace))
        } accessory: {
            if !isResolved {
                Button("Open…") { NSWorkspace.shared.open(conflict.settingsPaneURL) }
                    .help("Open the System Settings pane for this shortcut")
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: isResolved)
    }
}
