import Foundation
import Testing

@testable import Propr

@MainActor
struct QuickAIChatStoreTests {
    private func makeTempDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("QuickAIChatStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test("Recording an exchange creates a new session at index 0")
    func recordExchangeCreatesSession() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let modelID = UUID()
        let store = QuickAIChatStore(fileURL: fileURL)
        let session = store.recordExchange(
            sessionID: nil,
            question: "What is Swift 6?",
            answer: "Swift 6 adds strict data-race safety.",
            modelID: modelID
        )

        #expect(store.sessions.count == 1)
        #expect(store.sessions.first?.id == session.id)
        #expect(store.lastOpenedSessionID == session.id)
        #expect(session.title == "What is Swift 6?")
        #expect(session.modelID == modelID)
        #expect(session.messages.count == 1)
        #expect(
            session.messages.first?.refinementTurn
                == RefinementTurn(
                    instruction: "What is Swift 6?",
                    output: "Swift 6 adds strict data-race safety.",
                    kind: .answer
                )
        )
    }

    @Test("Appending a turn moves the session to index 0 and preserves model when nil")
    func appendTurnReordersAndUpdatesModel() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let modelA = UUID()
        let modelB = UUID()
        let store = QuickAIChatStore(fileURL: fileURL)
        let first = store.recordExchange(
            sessionID: nil, question: "First", answer: "Answer 1", modelID: modelA)
        let second = store.recordExchange(
            sessionID: nil, question: "Second", answer: "Answer 2", modelID: modelB)

        #expect(store.sessions.map(\.id) == [second.id, first.id])

        let updated = store.recordExchange(
            sessionID: first.id, question: "Follow-up", answer: "Answer 1b", modelID: nil)

        #expect(store.sessions.map(\.id) == [first.id, second.id])
        #expect(store.lastOpenedSessionID == first.id)
        #expect(updated.messages.count == 2)
        #expect(updated.modelID == modelA)
        #expect(updated.updatedAt >= first.updatedAt)

        let updatedWithNewModel = store.recordExchange(
            sessionID: first.id, question: "Third", answer: "Answer 1c", modelID: modelB)
        #expect(updatedWithNewModel.modelID == modelB)
    }

    @Test("Title formatting trims, collapses whitespace, truncates, and falls back")
    func makeTitleFormatting() {
        #expect(QuickAIChatSession.makeTitle(from: "") == "New Chat")
        #expect(QuickAIChatSession.makeTitle(from: "   \n\t  ") == "New Chat")
        #expect(QuickAIChatSession.makeTitle(from: "  Hello\n  world\t\t!  ") == "Hello world !")

        let exact60 = String(repeating: "a", count: 60)
        #expect(QuickAIChatSession.makeTitle(from: exact60) == exact60)

        let long = String(repeating: "b", count: 80)
        let truncated = QuickAIChatSession.makeTitle(from: long)
        #expect(truncated.count == 60)
        #expect(truncated.hasSuffix("…"))
        #expect(truncated == String(repeating: "b", count: 59) + "…")
    }

    @Test("Sessions and last opened ID persist across reloads")
    func reloadPersistence() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let modelID = UUID()
        let firstStore = QuickAIChatStore(fileURL: fileURL)
        let created = firstStore.recordExchange(
            sessionID: nil, question: "Saved question", answer: "Saved answer", modelID: modelID)

        let attrs = try FileManager.default.attributesOfItem(atPath: fileURL.path)
        let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o600)

        let reloaded = QuickAIChatStore(fileURL: fileURL)
        #expect(reloaded.sessions == [created])
        #expect(reloaded.lastOpenedSessionID == created.id)
        #expect(reloaded.lastOpenedSession()?.id == created.id)
    }

    @Test("Corrupt archive falls back to empty state")
    func corruptArchiveFallsBack() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")
        try Data("{not valid json".utf8).write(to: fileURL)

        let store = QuickAIChatStore(fileURL: fileURL)
        #expect(store.sessions.isEmpty)
        #expect(store.lastOpenedSessionID == nil)
        #expect(store.lastOpenedSession() == nil)
    }

    @Test("selectSession updates lastOpenedSession and ignores unknown IDs")
    func selectSessionBehavior() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let store = QuickAIChatStore(fileURL: fileURL)
        let first = store.recordExchange(
            sessionID: nil, question: "One", answer: "A1", modelID: nil)
        let second = store.recordExchange(
            sessionID: nil, question: "Two", answer: "A2", modelID: nil)

        #expect(store.lastOpenedSession()?.id == second.id)

        store.selectSession(first.id)
        #expect(store.lastOpenedSession()?.id == first.id)

        store.selectSession(UUID())
        #expect(store.lastOpenedSession()?.id == first.id)

        let reloaded = QuickAIChatStore(fileURL: fileURL)
        #expect(reloaded.lastOpenedSession()?.id == first.id)
    }

    @Test("deleteSession repairs lastOpenedSessionID and persists")
    func deleteSessionRepairsLastOpened() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let store = QuickAIChatStore(fileURL: fileURL)
        let first = store.recordExchange(
            sessionID: nil, question: "One", answer: "A1", modelID: nil)
        let second = store.recordExchange(
            sessionID: nil, question: "Two", answer: "A2", modelID: nil)

        store.deleteSession(second.id)
        #expect(store.sessions.map(\.id) == [first.id])
        #expect(store.lastOpenedSessionID == first.id)

        store.deleteSession(first.id)
        #expect(store.sessions.isEmpty)
        #expect(store.lastOpenedSessionID == nil)

        let reloaded = QuickAIChatStore(fileURL: fileURL)
        #expect(reloaded.sessions.isEmpty)
        #expect(reloaded.lastOpenedSessionID == nil)
    }

    @Test("Saved chat records the last model used for an exchange")
    func lastExchangeModelPersists() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("chats.json")

        let modelA = UUID()
        let modelB = UUID()
        let store = QuickAIChatStore(fileURL: fileURL)
        let created = store.recordExchange(
            sessionID: nil, question: "Q", answer: "A", modelID: modelA)

        _ = store.recordExchange(
            sessionID: created.id, question: "Follow-up", answer: "Next", modelID: modelB)
        #expect(store.session(id: created.id)?.modelID == modelB)

        let reloaded = QuickAIChatStore(fileURL: fileURL)
        #expect(reloaded.session(id: created.id)?.modelID == modelB)
        #expect(reloaded.session(id: created.id)?.messages.count == 2)
    }
}
