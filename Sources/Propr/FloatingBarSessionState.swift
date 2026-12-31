import AppKit
import SwiftUI

@MainActor
final class FloatingBarSessionState: ObservableObject {
    @Published var isThinking = false
    @Published var isTyping = false
    @Published var errorMessage: String?
    @Published var noticeMessage: String?
    @Published private(set) var appliedTurnCount = 0
    @Published private(set) var composerRevision = 0
    @Published private(set) var latestAppliedText: String?
    /// An answer shown in the bar instead of being written into the document.
    @Published private(set) var answer: Answer?
    /// Ask mode: every request is answered in the bar. Toggled with Tab.
    @Published var isAskMode: Bool
    /// True when the bar is in Raycast-style multi-turn thread mode (either opened
    /// directly via ⌃×2 Quick AI, or auto-morphed on Turn 2+ from ⌘×2).
    @Published private(set) var isThreadMode: Bool
    /// True only when opened via ⌃×2 Quick AI; ephemeral ⌘×2 threads are never saved.
    let isSavedQuickAI: Bool
    /// Messages displayed in thread mode (oldest to newest).
    @Published private(set) var threadMessages: [QuickAIThreadItem] = []
    /// Active saved session metadata (only used when `isSavedQuickAI` is true).
    @Published var activeQuickAISessionID: UUID?
    @Published var activeQuickAISessionTitle: String?
    /// Model used for requests in this panel (defaults to the Refine model;
    /// switchable inline in thread mode).
    @Published var selectedModelID: UUID?
    /// Whether the Quick AI web search tool (Tavily) is toggled on in this panel.
    @Published var isWebSearchEnabled: Bool

    static let webSearchPreferenceKey = "quickAI.webSearchEnabled"

    /// - Parameters:
    ///   - startsInAskMode: the mode chosen in Settings for a fresh bar.
    ///   - isSavedQuickAI: true for standalone ⌃×2 Quick AI sessions that persist to disk.
    ///   - selectedModelID: initial model ID for this panel.
    init(
        startsInAskMode: Bool = false,
        isSavedQuickAI: Bool = false,
        selectedModelID: UUID? = nil
    ) {
        self.isAskMode = isSavedQuickAI ? true : startsInAskMode
        self.isSavedQuickAI = isSavedQuickAI
        self.isThreadMode = isSavedQuickAI
        self.selectedModelID = selectedModelID
        let prefOn = UserDefaults.standard.object(forKey: Self.webSearchPreferenceKey) as? Bool ?? true
        self.isWebSearchEnabled = prefOn && (KeychainManager.shared.tavilyAPIKey() != nil)
    }

    struct Answer: Equatable {
        /// The instruction that produced it, so it can be retried as an edit.
        let question: String
        var text: String
        var isComplete: Bool
    }

    var isBusy: Bool { isThinking || isTyping }
    var hasAppliedResult: Bool { appliedTurnCount > 0 }

    func startRequest() {
        isThinking = true
        isTyping = false
        errorMessage = nil
        noticeMessage = nil
        if !isThreadMode {
            answer = nil
        }
    }

    /// Starts an Ask turn. In compact mode, if an answer is already visible, this
    /// auto-morphs the bar into Ask-only thread mode and preserves the prior Q&A.
    func startAskTurn(question: String) {
        isThinking = true
        isTyping = false
        errorMessage = nil
        noticeMessage = nil

        if !isThreadMode, let previous = answer {
            isThreadMode = true
            isAskMode = true
            threadMessages = [
                QuickAIThreadItem(
                    id: UUID(),
                    question: previous.question,
                    answer: previous.text,
                    isComplete: true
                )
            ]
            answer = nil
        }

        if isThreadMode {
            threadMessages.append(
                QuickAIThreadItem(
                    id: UUID(),
                    question: question,
                    answer: "",
                    isComplete: false
                )
            )
        } else {
            answer = nil
        }
    }

    /// Updates the answer as it streams in. `isComplete` ends the request.
    func showAnswer(_ text: String, to question: String, isComplete: Bool) {
        if isThreadMode {
            if let lastIndex = threadMessages.indices.last, !threadMessages[lastIndex].isComplete {
                threadMessages[lastIndex].answer = text
                threadMessages[lastIndex].searchingQuery = nil
                threadMessages[lastIndex].isComplete = isComplete
            } else {
                threadMessages.append(
                    QuickAIThreadItem(
                        id: UUID(),
                        question: question,
                        answer: text,
                        isComplete: isComplete
                    )
                )
            }
        } else {
            answer = Answer(question: question, text: text, isComplete: isComplete)
        }
        if isComplete {
            isThinking = false
            isTyping = false
            composerRevision &+= 1
        }
    }

    func setSearchingWeb(_ query: String?) {
        guard isThreadMode, let lastIndex = threadMessages.indices.last,
              !threadMessages[lastIndex].isComplete
        else { return }
        threadMessages[lastIndex].searchingQuery = query
    }

    func setSearchSources(_ sources: [WebSearchSource]) {
        guard isThreadMode, let lastIndex = threadMessages.indices.last,
              !threadMessages[lastIndex].isComplete
        else { return }
        threadMessages[lastIndex].sources = sources
        threadMessages[lastIndex].searchingQuery = nil
    }

    /// Loads a saved Quick AI session (or clears to a blank New Chat when nil).
    func loadSavedSession(_ session: QuickAIChatSession?, fallbackModelID: UUID?) {
        activeQuickAISessionID = session?.id
        activeQuickAISessionTitle = session?.title
        threadMessages = session?.messages.map {
            QuickAIThreadItem(
                id: $0.id,
                question: $0.question,
                answer: $0.answer,
                isComplete: true,
                sources: $0.sources
            )
        } ?? []
        selectedModelID = session?.modelID ?? fallbackModelID
        isThinking = false
        isTyping = false
        errorMessage = nil
        noticeMessage = nil
        answer = nil
        composerRevision &+= 1
    }


    func startTyping() {
        isThinking = false
        isTyping = true
    }

    func finishRequest(appliedText: String? = nil) {
        isThinking = false
        isTyping = false
        settleIncompleteThreadTurn()
        if let appliedText {
            appliedTurnCount += 1
            latestAppliedText = appliedText
            composerRevision &+= 1
        }
    }

    func stopTyping() {
        isTyping = false
    }

    func fail(_ message: String) {
        isThinking = false
        isTyping = false
        errorMessage = message
        noticeMessage = nil
        answer = nil
        settleIncompleteThreadTurn()
    }

    /// Shows a valid model response that should not be written into the document.
    /// This is informational, not an app or provider failure.
    func showNotice(_ message: String) {
        isThinking = false
        isTyping = false
        errorMessage = nil
        noticeMessage = message
        answer = nil
        settleIncompleteThreadTurn()
    }

    /// Cleans up a pending streaming turn if the request was cancelled or failed:
    /// drops it when nothing arrived yet, or freezes partial text so it stays readable.
    private func settleIncompleteThreadTurn() {
        guard isThreadMode, let lastIndex = threadMessages.indices.last,
              !threadMessages[lastIndex].isComplete
        else { return }
        if threadMessages[lastIndex].answer.isEmpty {
            threadMessages.remove(at: lastIndex)
        } else {
            threadMessages[lastIndex].isComplete = true
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func clearNotice() {
        noticeMessage = nil
    }

    func rewindAppliedTurn(to previousText: String?) {
        appliedTurnCount = max(0, appliedTurnCount - 1)
        latestAppliedText = previousText
        errorMessage = nil
        noticeMessage = nil
        composerRevision &+= 1
    }
}
