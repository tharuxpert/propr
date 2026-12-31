import Foundation
import Observation

/// One question-and-answer turn persisted in a Quick AI chat session.
struct QuickAIChatMessage: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let question: String
    let answer: String
    let createdAt: Date
    let sources: [WebSearchSource]

    enum CodingKeys: String, CodingKey {
        case id, question, answer, createdAt, sources
    }

    init(
        id: UUID = UUID(),
        question: String,
        answer: String,
        createdAt: Date = Date(),
        sources: [WebSearchSource] = []
    ) {
        self.id = id
        self.question = question
        self.answer = answer
        self.createdAt = createdAt
        self.sources = sources
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        question = try container.decode(String.self, forKey: .question)
        answer = try container.decode(String.self, forKey: .answer)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        sources = try container.decodeIfPresent([WebSearchSource].self, forKey: .sources) ?? []
    }

    var refinementTurn: RefinementTurn {
        RefinementTurn(instruction: question, output: answer, kind: .answer)
    }
}

/// A saved Quick AI conversation.
struct QuickAIChatSession: Identifiable, Codable, Equatable, Sendable {
    static let maxTitleLength = 60

    let id: UUID
    var title: String
    var messages: [QuickAIChatMessage]
    let createdAt: Date
    var updatedAt: Date
    var modelID: UUID?

    init(
        id: UUID = UUID(),
        title: String,
        messages: [QuickAIChatMessage] = [],
        createdAt: Date = Date(),
        updatedAt: Date? = nil,
        modelID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.messages = messages
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.modelID = modelID
    }

    /// Derives a compact single-line title from the first question.
    static func makeTitle(from question: String) -> String {
        let collapsed = question
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
        guard !collapsed.isEmpty else {
            return "New Chat"
        }
        guard collapsed.count > maxTitleLength else {
            return collapsed
        }
        let prefix = collapsed.prefix(maxTitleLength - 1)
        let trimmed = String(prefix).trimmingCharacters(in: .whitespaces)
        return "\(trimmed)…"
    }
}

/// On-disk archive format for Quick AI chats.
struct QuickAIChatArchive: Codable, Equatable, Sendable {
    var sessions: [QuickAIChatSession] = []
    var lastOpenedSessionID: UUID?
}

/// File-based storage for Quick AI chat sessions.
/// Stored by default at ~/Library/Application Support/Propr/chats.json
@MainActor
@Observable
final class QuickAIChatStore {
    static let shared = QuickAIChatStore()

    private(set) var sessions: [QuickAIChatSession] = []
    private(set) var lastOpenedSessionID: UUID?

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        if let fileURL {
            let parentDir = fileURL.deletingLastPathComponent()
            try? FileManager.default.createDirectory(
                at: parentDir, withIntermediateDirectories: true)
            self.fileURL = fileURL
        } else {
            let appSupport = FileManager.default.urls(
                for: .applicationSupportDirectory, in: .userDomainMask
            ).first!
            let appDir = appSupport.appendingPathComponent("Propr", isDirectory: true)
            try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: appDir.path)
            self.fileURL = appDir.appendingPathComponent("chats.json")
        }

        let archive = Self.load(from: self.fileURL)
        self.sessions = archive.sessions.sorted { $0.updatedAt > $1.updatedAt }
        self.lastOpenedSessionID = archive.lastOpenedSessionID
    }

    func lastOpenedSession() -> QuickAIChatSession? {
        if let id = lastOpenedSessionID, let match = session(id: id) {
            return match
        }
        return sessions.first
    }

    func session(id: UUID) -> QuickAIChatSession? {
        sessions.first { $0.id == id }
    }

    @discardableResult
    func recordExchange(
        sessionID: UUID?,
        question: String,
        answer: String,
        modelID: UUID?,
        sources: [WebSearchSource] = []
    ) -> QuickAIChatSession {
        let now = Date()
        let message = QuickAIChatMessage(
            question: question,
            answer: answer,
            createdAt: now,
            sources: sources
        )

        let updated: QuickAIChatSession
        if let sessionID, let index = sessions.firstIndex(where: { $0.id == sessionID }) {
            var existing = sessions.remove(at: index)
            existing.messages.append(message)
            existing.updatedAt = now
            if let modelID {
                existing.modelID = modelID
            }
            sessions.insert(existing, at: 0)
            updated = existing
        } else {
            let created = QuickAIChatSession(
                title: QuickAIChatSession.makeTitle(from: question),
                messages: [message],
                createdAt: now,
                updatedAt: now,
                modelID: modelID
            )
            sessions.insert(created, at: 0)
            updated = created
        }

        lastOpenedSessionID = updated.id
        save()
        return updated
    }

    func selectSession(_ id: UUID) {
        guard session(id: id) != nil else { return }
        lastOpenedSessionID = id
        save()
    }

    func updateModel(_ modelID: UUID?, for sessionID: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else { return }
        sessions[index].modelID = modelID
        save()
    }

    func deleteSession(_ id: UUID) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions.remove(at: index)
        if lastOpenedSessionID == id {
            lastOpenedSessionID = sessions.first?.id
        }
        save()
    }

    func clearAllSessions() {
        sessions = []
        lastOpenedSessionID = nil
        save()
    }

    private static func load(from url: URL) -> QuickAIChatArchive {
        guard let data = try? Data(contentsOf: url) else {
            return QuickAIChatArchive()
        }
        do {
            return try JSONDecoder().decode(QuickAIChatArchive.self, from: data)
        } catch {
            print("[Propr] Failed to decode chats.json: \(error)")
            return QuickAIChatArchive()
        }
    }

    private func save() {
        let archive = QuickAIChatArchive(
            sessions: sessions,
            lastOpenedSessionID: lastOpenedSessionID
        )
        do {
            let data = try JSONEncoder().encode(archive)
            try data.write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        } catch {
            print("[Propr] Failed to save chats.json: \(error)")
        }
    }
}
