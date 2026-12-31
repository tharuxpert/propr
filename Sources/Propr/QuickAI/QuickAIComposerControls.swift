import SwiftUI

struct QuickAIComposerControls: View {
    let availableModels: [ModelSelection]
    let selectedModelID: UUID?
    let isWebSearchEnabled: Bool
    let hasWebSearchKey: Bool
    let isBusy: Bool
    let onSelectModel: (UUID) -> Void
    let onToggleWebSearch: () -> Void

    var body: some View {
        webSearchButton
        modelPicker
    }

    private var fullModelName: String {
        availableModels.first { $0.id == selectedModelID }?.displayName
            ?? availableModels.first?.displayName ?? "No Model"
    }

    private var currentModelName: String {
        let label = Self.compactName(fullModelName)
        let ambiguous = availableModels.contains {
            $0.displayName != fullModelName && Self.compactName($0.displayName) == label
        }
        return ambiguous ? fullModelName : label
    }

    /// Drop build dates and version tokens only from long toolbar labels.
    /// Preserve the family and variant. The menu always shows the original names.
    static func compactName(_ name: String) -> String {
        guard name.count > 18 else { return name }
        let words = name.split(whereSeparator: { $0 == " " || $0 == "-" })
        let kept = words.filter { word in
            let token = word.lowercased()
            return !((token.hasPrefix("v") && token.dropFirst().first?.isNumber == true
                && token.dropFirst().allSatisfy { $0.isNumber || $0 == "." })
                || ([4, 8].contains(token.count) && token.allSatisfy(\.isNumber)))
        }
        guard kept.count >= 2, kept.count < words.count else { return name }
        return kept.joined(separator: " ")
    }

    private var webSearchButton: some View {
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

    private var modelPicker: some View {
        Menu {
            if availableModels.isEmpty {
                Text("No models configured")
            } else {
                ForEach(availableModels) { model in
                    Button {
                        onSelectModel(model.id)
                    } label: {
                        if model.id == selectedModelID {
                            Label(model.displayName, systemImage: "checkmark")
                        } else {
                            Text(model.displayName)
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(currentModelName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 112, alignment: .trailing)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .frame(minHeight: 21)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 128, alignment: .trailing)
        .disabled(isBusy || availableModels.isEmpty)
        .help(fullModelName)
        .accessibilityLabel("Model: \(fullModelName)")
    }

}
