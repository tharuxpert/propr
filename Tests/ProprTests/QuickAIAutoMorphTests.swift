import Foundation
import Testing
@testable import Propr

@MainActor
@Suite("Quick AI auto-morph and session state")
struct QuickAIAutoMorphTests {
    @Test("Compact model labels keep the variant and leave short aliases alone")
    func compactModelLabel() {
        #expect(QuickAIComposerControls.compactName("DeepSeek V4.1 Flash 1214") == "DeepSeek Flash")
        #expect(QuickAIComposerControls.compactName("Local V2") == "Local V2")
        #expect(QuickAIComposerControls.compactName("My custom writing model") == "My custom writing model")
    }

    @Test("Turn 1 Ask stays compact, Turn 2 Ask auto-morphs to ephemeral thread")
    func autoMorphsOnSecondAskTurn() {
        let state = FloatingBarSessionState(startsInAskMode: true, isSavedQuickAI: false)
        #expect(!state.isThreadMode)
        #expect(!state.isSavedQuickAI)

        state.startAskTurn(question: "Why is it 1.0?")
        #expect(!state.isThreadMode)
        #expect(state.threadMessages.isEmpty)

        state.showAnswer("One full point for a win.", to: "Why is it 1.0?", isComplete: true)
        #expect(!state.isThreadMode)
        #expect(state.answer?.question == "Why is it 1.0?")
        #expect(state.answer?.text == "One full point for a win.")

        // Turn 2: continuing the conversation auto-morphs into Ask-only thread mode
        state.startAskTurn(question: "What about Armageddon?")
        #expect(state.isThreadMode)
        #expect(state.isAskMode)
        #expect(!state.isSavedQuickAI)
        #expect(state.answer == nil)
        #expect(state.threadMessages.count == 2)
        #expect(state.threadMessages[0].question == "Why is it 1.0?")
        #expect(state.threadMessages[0].answer == "One full point for a win.")
        #expect(state.threadMessages[0].isComplete)
        #expect(state.threadMessages[1].question == "What about Armageddon?")
        #expect(state.threadMessages[1].answer.isEmpty)
        #expect(!state.threadMessages[1].isComplete)

        state.showAnswer("Black wins on a draw.", to: "What about Armageddon?", isComplete: true)
        #expect(state.threadMessages.count == 2)
        #expect(state.threadMessages[1].answer == "Black wins on a draw.")
        #expect(state.threadMessages[1].isComplete)
    }

    @Test("Cancelling an empty pending turn removes it; cancelling partial text keeps it")
    func settleIncompleteThreadTurn() {
        let state = FloatingBarSessionState(startsInAskMode: true, isSavedQuickAI: true)
        #expect(state.isThreadMode)
        #expect(state.isSavedQuickAI)

        state.startAskTurn(question: "Empty cancel")
        #expect(state.threadMessages.count == 1)
        state.finishRequest()
        #expect(state.threadMessages.isEmpty)

        state.startAskTurn(question: "Partial cancel")
        state.showAnswer("Partial reply...", to: "Partial cancel", isComplete: false)
        state.finishRequest()
        #expect(state.threadMessages.count == 1)
        #expect(state.threadMessages[0].answer == "Partial reply...")
        #expect(state.threadMessages[0].isComplete)
    }

    @Test("Loading a saved session restores messages, title, and model ID")
    func loadSavedSession() {
        let modelID = UUID()
        let session = QuickAIChatSession(
            title: "Chess rules",
            messages: [
                QuickAIChatMessage(question: "Q1", answer: "A1"),
                QuickAIChatMessage(question: "Q2", answer: "A2"),
            ],
            modelID: modelID
        )

        let state = FloatingBarSessionState(startsInAskMode: true, isSavedQuickAI: true)
        state.loadSavedSession(session, fallbackModelID: UUID())

        #expect(state.activeQuickAISessionID == session.id)
        #expect(state.activeQuickAISessionTitle == "Chess rules")
        #expect(state.selectedModelID == modelID)
        #expect(state.threadMessages.count == 2)
        #expect(state.threadMessages[0].question == "Q1")
        #expect(state.threadMessages[1].answer == "A2")
    }
}
