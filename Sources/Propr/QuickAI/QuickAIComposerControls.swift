import SwiftUI

struct QuickAIComposerControls: View {
    let isWebSearchEnabled: Bool
    let hasWebSearchKey: Bool
    let isBusy: Bool
    let onToggleWebSearch: () -> Void

    var body: some View {
        let isActive = isWebSearchEnabled && hasWebSearchKey
        return Button(action: onToggleWebSearch) {
            Image(systemName: "globe")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .frame(width: 24, height: 21)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(
                            isActive
                                ? Color.accentColor.opacity(0.16)
                                : Color.primary.opacity(0.06)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(
                            isActive
                                ? Color.accentColor.opacity(0.35)
                                : Color.primary.opacity(0.12),
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .help(
            !hasWebSearchKey
                ? "Web search (add a Tavily API key in Settings → Quick AI)"
                : (isWebSearchEnabled ? "Web search on (Tavily)" : "Web search off")
        )
    }
}

/// Keep the backdrop separate so the editor survives the compact-to-chat transition.
struct QuickAIComposerBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .circular)
        shape
            .fill(Color(nsColor: .windowBackgroundColor))
            .overlay(shape.fill(scheme == .dark ? Color.white.opacity(0.09) : Color.white))
            .overlay(shape.strokeBorder(Color.primary.opacity(0.13), lineWidth: 1))
            .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
            .allowsHitTesting(false)
    }
}
