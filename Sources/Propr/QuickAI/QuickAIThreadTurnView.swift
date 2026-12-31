import AppKit
import SwiftUI

struct QuickAIThreadTurnView: View {
    let item: QuickAIThreadItem

    /// The outer thread normally handles all scrolling.
    private static let unboundedAnswerHeight: CGFloat = 10_000

    // Measure the whole turn so a short reply never constrains later streamed text.
    @State private var turnWidth: CGFloat = 640 - 28
    private static let bubbleInset: CGFloat = 8

    var body: some View {
        let canCopy = item.isComplete && !item.answer.isEmpty
        let content = SearchAnswerFormatter.render(item.answer)
        let maxBubbleWidth = floor(turnWidth * 0.74)
        let textSize = AnswerTextSizing.fittedSize(
            for: content, maxWidth: maxBubbleWidth - 2 * Self.bubbleInset,
            maxHeight: Self.unboundedAnswerHeight)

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

            VStack(alignment: .leading, spacing: 3) {
                agentBubble(content: content, textSize: textSize)
                    .frame(maxWidth: maxBubbleWidth, alignment: .leading)

                if canCopy || !item.sources.isEmpty {
                    HStack(spacing: 6) {
                        if canCopy {
                            AnswerCopyButton(content: content)
                        }
                        if !item.sources.isEmpty {
                            sourceLinks
                        }
                    }
                    .padding(.leading, 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            if width > 0 { turnWidth = width }
        }
    }

    private var sourceLinks: some View {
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
    }

    @ViewBuilder
    private func agentBubble(content: NSAttributedString, textSize: CGSize) -> some View {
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
                    fittedHeight: textSize.height,
                    maxHeight: Self.unboundedAnswerHeight,
                    animatesStreaming: !item.isComplete
                )
                .frame(width: textSize.width, height: textSize.height)
            }
        }
        // AnswerTextView already supplies 4pt horizontal and 5pt vertical text insets.
        .padding(.horizontal, Self.bubbleInset)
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
