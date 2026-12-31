import Foundation

// Ask mode — questions about the text are answered in the bar, never in the
// document — and the session's chat history.
extension FloatingBarController {
    /// Streams the model's answer into the bar. Deliberately takes no element or pid —
    /// there is nothing here that could write to the source app.
    func answerInBar(
        originalText: String,
        question: String,
        history: [RefinementTurn],
        selection: ModelSelection,
        apiKey: String
    ) async throws {
        // The ask prompt uses no markers, but the history shows earlier answers with
        // one and the model may copy it. The filter holds a possible marker back so
        // no "PROPR_ANS" fragment flashes up while it streams.
        var filter = StreamingReplyFilter()
        var passed = ""
        var collectedSources: [WebSearchSource] = []

        if sessionState.isThreadMode {
            let tavilyKey = sessionState.isWebSearchEnabled
                ? KeychainManager.shared.tavilyAPIKey()
                : nil
            for try await event in AIService.shared.quickAIStream(
                original: originalText,
                instruction: question,
                history: history,
                selection: selection,
                apiKey: apiKey,
                webSearchAPIKey: tavilyKey
            ) {
                try Task.checkCancellation()
                switch event {
                case .searchingWeb(let query):
                    sessionState.setSearchingWeb(query)
                case .searchCompleted(let sources):
                    for source in sources where !collectedSources.contains(where: { $0.url == source.url }) {
                        collectedSources.append(source)
                    }
                    sessionState.setSearchSources(collectedSources)
                case .textDelta(let token):
                    passed += filter.receive(token)
                    let partial = filter.partialAnswer
                        ?? passed.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !partial.isEmpty {
                        sessionState.showAnswer(partial, to: question, isComplete: false)
                    }
                }
            }
        } else {
            for try await token in AIService.shared.refineStream(
                original: originalText,
                instruction: question,
                history: history,
                selection: selection,
                apiKey: apiKey,
                intent: .ask
            ) {
                try Task.checkCancellation()
                passed += filter.receive(token)
                let partial = filter.partialAnswer
                    ?? passed.trimmingCharacters(in: .whitespacesAndNewlines)
                if !partial.isEmpty {
                    sessionState.showAnswer(partial, to: question, isComplete: false)
                }
            }
        }
        try Task.checkCancellation()

        let answer: String
        switch filter.finish() {
        case .answer(let text): answer = text
        case .cannot(let reason): answer = reason
        case .text(let rest): answer = Self.askAnswer(from: passed + rest)
        }
        guard !answer.isEmpty else {
            sessionState.fail("The model returned an empty response.")
            return
        }
        recordAnswer(answer, to: question, modelID: selection.id, sources: collectedSources)
    }

    // MARK: - Session history

    /// An edit written into the document: a turn in the chat and a step for Undo.
    func recordEdit(_ revision: AppliedRevision) {
        appliedRevisions.append(revision)
        conversation.append(revision.turn)
    }

    /// Shows a finished answer and keeps it in the chat, so the next instruction can
    /// build on it ("use that word"). Saved Quick AI sessions (⌃×2) also persist
    /// the exchange to disk; ephemeral ⌘×2 threads never do.
    func recordAnswer(
        _ answer: String, to question: String, modelID: UUID, sources: [WebSearchSource] = []
    ) {
        sessionState.showAnswer(answer, to: question, isComplete: true)
        conversation.append(RefinementTurn(instruction: question, output: answer, kind: .answer))
        if sessionState.isSavedQuickAI {
            let saved = QuickAIChatStore.shared.recordExchange(
                sessionID: sessionState.activeQuickAISessionID,
                question: question,
                answer: answer,
                modelID: modelID,
                sources: sources
            )
            sessionState.activeQuickAISessionID = saved.id
            sessionState.activeQuickAISessionTitle = saved.title
        }
        localSessionEvents?.onAnswer(sessionState.isAskMode)
    }

    /// Shows the model's reason for not acting and keeps it in the chat, so a reply
    /// such as "Spanish" to "Which language?" is understood.
    func recordCannot(_ reason: String, to instruction: String) {
        sessionState.showNotice(reason)
        conversation.append(RefinementTurn(instruction: instruction, output: reason, kind: .cannot))
    }

    /// The ask prompt does not use markers, but a model carrying habits over from
    /// earlier turns may still add one; it must not show up in the answer.
    static func askAnswer(from reply: String) -> String {
        switch ModelReply.parse(reply) {
        case .answer(let text): text
        case .cannot(let reason): reason
        case .text(let text): text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
