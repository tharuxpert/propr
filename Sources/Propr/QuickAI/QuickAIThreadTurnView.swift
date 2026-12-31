import AppKit
import SwiftUI

struct QuickAIThreadTurnView: View {
    let item: QuickAIThreadItem

    /// The outer thread normally handles all scrolling.
    private static let unboundedAnswerHeight: CGFloat = 10_000

    // Initial panel width less thread margins, action column and bubble padding.
    @State private var textWidth: CGFloat = 640 - 28 - 40 - 16

    var body: some View {
        let content = SearchAnswerFormatter.render(item.answer)
        let fittedHeight = AnswerTextSizing.height(
            for: content, width: textWidth, maxHeight: Self.unboundedAnswerHeight)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                Spacer(minLength: 80)

                Text(item.question)
                    .font(.system(size: 14))
                    .lineSpacing(3)
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color.accentColor.opacity(0.18), in: .rect(cornerRadius: 14))
            }

            HStack(alignment: .top, spacing: 0) {
                agentBubble(content: content, fittedHeight: fittedHeight)

                // Reserve the same gutter while streaming so completion never reflows text.
                Color.clear
                    .frame(width: 40, height: 32)
                    .overlay {
                        if item.isComplete && !item.answer.isEmpty {
                            AnswerCopyButton(content: content)
                        }
                    }
            }

            if !item.sources.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.sources) { source in
                            Button {
                                if let url = URL(string: source.url) {
                                    NSWorkspace.shared.open(url)
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "globe")
                                        .font(.system(size: 9.5, weight: .medium))
                                    Text(source.displayHost)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule()
                                        .fill(Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
                                )
                            }
                            .buttonStyle(.plain)
                            .help(source.title.isEmpty ? source.url : "\(source.title)\n\(source.url)")
                        }
                    }
                }
                .padding(.leading, 2)
            }
        }
    }

    @ViewBuilder
    private func agentBubble(content: NSAttributedString, fittedHeight: CGFloat) -> some View {
        Group {
            if !item.isComplete && item.answer.isEmpty {
                if let query = item.searchingQuery {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.tint)
                        Text("Searching “\(query)”…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                } else {
                    Text("Thinking…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                AnswerTextView(
                    content: content,
                    fittedHeight: fittedHeight,
                    maxHeight: Self.unboundedAnswerHeight,
                    animatesStreaming: !item.isComplete
                )
                .frame(height: fittedHeight)
                .background(
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { textWidth = proxy.size.width }
                            .onChange(of: proxy.size.width) { _, width in
                                textWidth = width
                            }
                    }
                )
            }
        }
        // AnswerTextView already supplies 4pt horizontal and 5pt vertical text insets.
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(0.055), in: .rect(cornerRadius: 14))
    }
}

private struct AnswerCopyButton: View {
    let content: NSAttributedString
    @State private var isHovered = false
    @State private var confirmation: UUID?

    var body: some View {
        let copied = confirmation != nil
        Button {
            NSPasteboard.general.clearContents()
            if NSPasteboard.general.setString(AnswerMarkdownTable.plainText(content), forType: .string) {
                confirmation = UUID()
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary.opacity(isHovered || copied ? 1 : 0.72))
                .frame(width: 26, height: 26)
                .background(Color.primary.opacity(isHovered ? 0.10 : 0), in: .rect(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(copied ? "Copied" : "Copy answer")
        .help(copied ? "Copied" : "Copy answer")
        .onHover { isHovered = $0 }
        .task(id: confirmation) {
            guard confirmation != nil else { return }
            do {
                try await Task.sleep(for: .seconds(1.5))
                confirmation = nil
            } catch { /* A second click or dismissal cancelled this confirmation. */ }
        }
    }
}
