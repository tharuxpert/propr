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

/// Quick AI header and transcript. The floating bar owns the shared composer.
///
/// Serves both standalone saved Quick AI sessions (`⌃×2`) and ephemeral auto-morphed
/// threads (`⌘×2`).
struct QuickAIChatView: View {
    let isSavedSession: Bool
    let sourceAppName: String?
    let sourceAppPID: pid_t
    let sessionTitle: String?
    let messages: [QuickAIThreadItem]
    let savedSessions: [QuickAIChatSession]
    let activeSessionID: UUID?
    let isBusy: Bool
    let errorMessage: String?
    let noticeMessage: String?
    let onClose: () -> Void
    var onNewChat: (() -> Void)? = nil
    var onSelectSession: ((UUID) -> Void)? = nil
    var onDeleteSession: ((UUID) -> Void)? = nil
    let onClearError: () -> Void
    let onClearNotice: () -> Void

    @State private var isHistoryPresented = false
    @State private var threadContentHeight: CGFloat = 0

    private static let minThreadHeight: CGFloat = 414
    private static let maxThreadHeight: CGFloat = 560
    // Extend scrolling beneath the input. Extra editor lines grow the panel
    // normally, and any status banner needs the full space above the input.
    private var composerOverlap: CGFloat {
        errorMessage == nil && noticeMessage == nil ? 56 : 0
    }

    private static let bottomAnchorID = "quickai-thread-bottom"

    private var headerTitle: String {
        let trimmed = sessionTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "Quick AI" : trimmed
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
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Image(nsImage: sourceAppIcon)
                    .resizable()
                    .frame(width: 18, height: 18)

                Text(sourceAppName ?? "Quick AI")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text("Not saved")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color(nsColor: .labelColor).opacity(0.08)))
            }

            Spacer(minLength: 8)

            if isSavedSession {
                Button {
                    isHistoryPresented.toggle()
                } label: {
                    Image(systemName: "clock.arrow.circlepath").frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(nsColor: .labelColor))
                .help("Chat history")
                .popover(isPresented: $isHistoryPresented, arrowEdge: .bottom) {
                    historyPopover
                }

                Button {
                    onNewChat?()
                } label: {
                    Image(systemName: "square.and.pencil").frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color(nsColor: .labelColor))
                .keyboardShortcut("n", modifiers: .command)
                .disabled(messages.isEmpty && !isBusy)
                .help("New chat (⌘N)")
            }

            Button("esc", action: onClose)
                .buttonStyle(.plain)
                .foregroundStyle(Color(nsColor: .labelColor))
                .font(.system(size: 12, weight: .medium))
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
            .frame(maxWidth: .infinity, minHeight: Self.minThreadHeight, alignment: .center)
            .padding(.horizontal, 14)
        } else {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(messages) { item in
                            QuickAIThreadTurnView(item: item)
                        }

                        Color.clear
                            .frame(height: 1 + composerOverlap)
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
                .scrollIndicators(.never, axes: .vertical)
                .frame(height: min(max(threadContentHeight, Self.minThreadHeight + composerOverlap),
                                   Self.maxThreadHeight + composerOverlap))
                .overlay(alignment: .bottom) {
                    LinearGradient(
                        colors: [.clear, Color(nsColor: .windowBackgroundColor)],
                        startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: composerOverlap)
                    .allowsHitTesting(false)
                }
                .padding(.bottom, -composerOverlap)
                .onChange(of: messages.count) {
                    scrollToBottom(proxy: proxy, animated: true)
                }
                .onChange(of: messages.last?.isComplete) {
                    scrollToBottom(proxy: proxy, animated: false)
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
}
