import AppKit
import SwiftUI

/// Lightweight display model for a single question/answer turn in the Quick AI thread view.
struct QuickAIThreadItem: Identifiable, Equatable {
    let id: UUID
    let question: String
    var answer: String
    var isComplete: Bool
    var sources: [WebSearchSource] = []
    var searchingQuery: String? = nil
}

/// Raycast-style multi-turn Quick AI thread UI rendered inside `FloatingBarSurface`.
///
/// Serves both standalone saved Quick AI sessions (`⌃×2`) and ephemeral auto-morphed
/// threads (`⌘×2`). Matches Propr's glass/vibrancy styling and reuses `AnswerTextView`,
/// `SearchAnswerFormatter`, `KeycapButtonStyle`, and the status banners.
struct QuickAIChatView: View {
    let isSavedSession: Bool
    let sourceAppName: String?
    let sourceAppPID: pid_t
    let sessionTitle: String?
    let messages: [QuickAIThreadItem]
    let savedSessions: [QuickAIChatSession]
    let activeSessionID: UUID?
    let availableModels: [ModelSelection]
    let selectedModelID: UUID?
    let isWebSearchEnabled: Bool
    let hasWebSearchKey: Bool
    let isBusy: Bool
    let errorMessage: String?
    let noticeMessage: String?
    let composerRevision: Int

    let onSend: (String) -> Void
    let onStop: () -> Void
    let onClose: () -> Void
    var onNewChat: (() -> Void)? = nil
    var onSelectSession: ((UUID) -> Void)? = nil
    var onDeleteSession: ((UUID) -> Void)? = nil
    let onSelectModel: (UUID) -> Void
    let onToggleWebSearch: () -> Void
    let onClearError: () -> Void
    let onClearNotice: () -> Void

    @State private var prompt = ""
    @State private var isHistoryPresented = false
    @State private var threadContentHeight: CGFloat = 0
    @FocusState private var isPromptFocused: Bool

    private static let minThreadHeight: CGFloat = 390
    private static let maxThreadHeight: CGFloat = 560
    private static let emptyStateHeight: CGFloat = 390
    private static let bottomAnchorID = "quickai-thread-bottom"

    private var trimmedPrompt: String {
        prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var headerTitle: String {
        let trimmed = sessionTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Quick AI" : trimmed
    }

    private var currentModelName: String {
        if let selectedModelID,
           let model = availableModels.first(where: { $0.id == selectedModelID })
        {
            return model.displayName
        }
        return availableModels.first?.displayName ?? "No Model"
    }

    private var sourceAppIcon: NSImage {
        if let app = NSRunningApplication(processIdentifier: sourceAppPID), let icon = app.icon {
            return icon
        }
        return NSWorkspace.shared.icon(for: .applicationBundle)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .modifier(DraggablePanelHeader())

            Divider().opacity(0.45)

            threadArea

            if let errorMessage {
                RefineErrorBanner(message: errorMessage, onDismiss: onClearError)
            }

            if let noticeMessage {
                RefineNoticeBanner(message: noticeMessage, onDismiss: onClearNotice)
            }

            Divider().opacity(0.45)

            composerRow
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            if isSavedSession {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.tint)

                Text(headerTitle)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Image(nsImage: sourceAppIcon)
                    .resizable()
                    .frame(width: 18, height: 18)

                Text(sourceAppName ?? "Quick AI")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("Not saved")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Spacer(minLength: 8)

            if isSavedSession {
                Button {
                    isHistoryPresented.toggle()
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(KeycapButtonStyle())
                .help("Chat history")
                .popover(isPresented: $isHistoryPresented, arrowEdge: .bottom) {
                    historyPopover
                }

                Button {
                    onNewChat?()
                } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(KeycapButtonStyle())
                .keyboardShortcut("n", modifiers: .command)
                .disabled(messages.isEmpty && !isBusy)
                .help("New chat (⌘N)")
            }

            Button("esc", action: onClose)
                .buttonStyle(KeycapButtonStyle())
                .keyboardShortcut(.escape, modifiers: [])
                .help("Close")
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
    }

    private var historyPopover: some View {
        VStack(alignment: .leading, spacing: 0) {
            if savedSessions.isEmpty {
                Text("No saved chats yet")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .center)
                    .padding(.horizontal, 16)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(savedSessions) { session in
                            QuickAIHistoryRow(
                                session: session,
                                isActive: session.id == activeSessionID,
                                onSelect: {
                                    isHistoryPresented = false
                                    onSelectSession?(session.id)
                                },
                                onDelete: {
                                    onDeleteSession?(session.id)
                                }
                            )
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 280)
            }
        }
        .frame(width: 280)
    }

    // MARK: - Thread Area

    @ViewBuilder
    private var threadArea: some View {
        if messages.isEmpty {
            Text(
                isSavedSession
                    ? "Ask anything — your conversation stays here."
                    : "Ask a follow-up — this thread is not saved."
            )
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: Self.emptyStateHeight, alignment: .center)
            .padding(.horizontal, 14)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(messages) { item in
                            QuickAIThreadTurnView(item: item)
                        }

                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomAnchorID)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { threadContentHeight = geo.size.height }
                                .onChange(of: geo.size.height) { _, newHeight in
                                    threadContentHeight = newHeight
                                }
                        }
                    )
                }
                .frame(height: min(max(threadContentHeight, Self.minThreadHeight), Self.maxThreadHeight))
                .onChange(of: messages.count) {
                    scrollToBottom(proxy: proxy, animated: true)
                }
                .onChange(of: messages.last?.answer.count) {
                    scrollToBottom(proxy: proxy, animated: false)
                }
                .onAppear {
                    scrollToBottom(proxy: proxy, animated: false)
                }
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        if animated {
            withAnimation(.easeOut(duration: 0.16)) {
                proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(Self.bottomAnchorID, anchor: .bottom)
        }
    }

    // MARK: - Composer Row

    private var composerRow: some View {
        HStack(spacing: 8) {
            ComposerField(
                placeholder: messages.isEmpty ? "Ask anything…" : "Ask a follow-up…",
                text: $prompt,
                submit: submitPrompt
            )
                .focused($isPromptFocused)
                .onAppear {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        isPromptFocused = true
                    }
                }
                .onChange(of: composerRevision) {
                    prompt = ""
                    DispatchQueue.main.async {
                        isPromptFocused = true
                    }
                }
                .disabled(isBusy)

            webSearchButton

            modelPicker

            if isBusy {
                Button(action: onStop) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.red)
                }
                .buttonStyle(KeycapButtonStyle())
                .help("Stop")
            } else {
                Button(action: submitPrompt) {
                    Image(systemName: "return")
                }
                .buttonStyle(KeycapButtonStyle(tint: trimmedPrompt.isEmpty ? nil : .accentColor))
                .disabled(trimmedPrompt.isEmpty)
                .help("Send")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 10)
        .animation(.easeOut(duration: 0.15), value: isBusy)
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
                    .truncationMode(.tail)
                    .frame(maxWidth: 132, alignment: .trailing)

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
        .fixedSize()
        .disabled(isBusy || availableModels.isEmpty)
        .help("Select model")
    }

    private func submitPrompt() {
        guard !isBusy, !trimmedPrompt.isEmpty else { return }
        let submitted = trimmedPrompt
        prompt = ""
        onSend(submitted)
    }
}

// MARK: - Subviews

private struct QuickAIThreadTurnView: View {
    let item: QuickAIThreadItem

    /// Large cap so each turn hugs its full rendered height and the outer
    /// thread `ScrollView` handles all scrolling instead of nested scroll views.
    private static let unboundedAnswerHeight: CGFloat = 10_000

    /// Fallback width until layout reports the real value: 640pt panel minus
    /// outer horizontal padding (14 leading + 14 trailing), trailing spacer
    /// minLength (40), and bubble horizontal padding (12 leading + 12 trailing).
    @State private var textWidth: CGFloat = 640 - 28 - 40 - 24

    var body: some View {
        let content = SearchAnswerFormatter.render(item.answer)
        let fittedHeight = AnswerTextSizing.height(
            for: content, width: textWidth, maxHeight: Self.unboundedAnswerHeight)

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Spacer(minLength: 80)

                Text(item.question)
                    .font(.callout)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(Color.accentColor.opacity(0.20))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.accentColor.opacity(0.30), lineWidth: 0.5)
                    )
            }

            HStack {
                agentBubble(content: content, fittedHeight: fittedHeight)
                Spacer(minLength: 40)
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

            if item.isComplete && !item.answer.isEmpty {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(content.string, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .labelStyle(.titleAndIcon)
                .buttonStyle(KeycapButtonStyle())
                .help("Copy the answer")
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
                    maxHeight: Self.unboundedAnswerHeight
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
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.primary.opacity(0.065))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5)
        )
    }
}

private struct QuickAIHistoryRow: View {
    let session: QuickAIChatSession
    let isActive: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    private var title: String {
        let trimmed = session.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Untitled chat" : trimmed
    }

    private var subtitle: String {
        let timestamp = session.updatedAt.formatted(.relative(presentation: .named))
        let count = session.messages.count
        let turnLabel = count == 1 ? "1 message" : "\(count) messages"
        return "\(turnLabel) · \(timestamp)"
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.tint)
                .opacity(isActive ? 1 : 0)
                .frame(width: 12)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(isActive ? .semibold : .regular))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button(action: onDelete) {
                Image(systemName: "trash")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
            .help("Delete chat")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isHovered || isActive ? Color.primary.opacity(0.08) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .onTapGesture(perform: onSelect)
    }
}
