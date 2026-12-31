import Foundation

/// Events emitted while streaming a Quick AI answer, including optional web-search rounds.
enum QuickAIStreamEvent: Sendable {
    case textDelta(String)
    case searchingWeb(query: String)
    case searchCompleted(sources: [WebSearchSource])
}

/// Client for OpenAI-compatible chat completion APIs.
///
/// Request building lives in `ChatCompletionRequest` and response parsing in
/// `ChatCompletionResponse`, so this type is only responsible for the networking.
@MainActor
final class AIService {
    static let shared = AIService()

    /// How much of an error body to read before giving up, so a runaway response
    /// cannot be drained into memory.
    private static let maxErrorBodyBytes = 8_192

    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 90
        self.session = URLSession(configuration: config)
    }

    /// Sends the original text + user instruction to the selected model and returns
    /// the refined text.
    func refine(
        original: String,
        instruction: String,
        history: [RefinementTurn] = [],
        selection: ModelSelection,
        apiKey: String,
        intent: RefineIntent = .auto
    ) async throws -> String {
        let request = try ChatCompletionRequest(
            original: original,
            instruction: instruction,
            history: history,
            selection: selection,
            apiKey: apiKey,
            stream: false,
            intent: intent,
            customInstructions: RefinePreferences.customInstructions
        ).makeURLRequest()

        let (data, response) = try await session.data(for: request)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw AIError.networkError
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            throw AIError.apiError(
                statusCode: httpResponse.statusCode,
                message: AIError.message(fromResponseBody: data)
            )
        }

        guard let content = ChatCompletionResponse.content(from: data) else {
            throw AIError.invalidResponse
        }

        return content
    }

    /// Streaming version. Yields incremental text deltas as they arrive.
    func refineStream(
        original: String,
        instruction: String,
        history: [RefinementTurn] = [],
        selection: ModelSelection,
        apiKey: String,
        intent: RefineIntent = .auto
    ) -> AsyncThrowingStream<String, Error> {
        let customInstructions = RefinePreferences.customInstructions
        return AsyncThrowingStream { continuation in
            let requestTask = Task {
                do {
                    let request = try ChatCompletionRequest(
                        original: original,
                        instruction: instruction,
                        history: history,
                        selection: selection,
                        apiKey: apiKey,
                        stream: true,
                        intent: intent,
                        customInstructions: customInstructions
                    ).makeURLRequest()

                    let (bytes, response) = try await session.bytes(for: request)

                    guard let httpResponse = response as? HTTPURLResponse else {
                        continuation.finish(throwing: AIError.networkError)
                        return
                    }

                    guard (200...299).contains(httpResponse.statusCode) else {
                        let body = try await Self.readErrorBody(from: bytes)
                        continuation.finish(
                            throwing: AIError.apiError(
                                statusCode: httpResponse.statusCode,
                                message: AIError.message(fromResponseBody: body)
                            )
                        )
                        return
                    }

                    var yieldedText = false
                    var truncated = false
                    streamLoop: for try await line in bytes.lines {
                        switch ChatCompletionResponse.streamEvent(from: line) {
                        case .delta(let content):
                            if !content.isEmpty { yieldedText = true }
                            continuation.yield(content)
                        case .truncated(let content):
                            if !content.isEmpty { yieldedText = true }
                            continuation.yield(content)
                            truncated = true
                        case .failed(let message):
                            continuation.finish(throwing: AIError.responseIssue(message))
                            return
                        case .done:
                            break streamLoop
                        case .ignored, .toolCallDelta:
                            continue
                        }
                    }

                    if truncated {
                        continuation.finish(throwing: AIError.responseIssue(yieldedText
                            ? "The reply was cut off at the model's output limit."
                            : "The reply ran out of room before any text came back. Try again, or ask for something shorter."))
                        return
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                requestTask.cancel()
            }
        }
    }

    /// Streaming Quick AI answer with optional OpenAI-compatible `web_search`
    /// tool-calling backed by Tavily. Automatically retries once without tools
    /// if the provider rejects `tools` with HTTP 400 on the first round.
    func quickAIStream(
        original: String,
        instruction: String,
        history: [RefinementTurn] = [],
        selection: ModelSelection,
        apiKey: String,
        webSearchAPIKey: String?
    ) -> AsyncThrowingStream<QuickAIStreamEvent, Error> {
        let customInstructions = RefinePreferences.customInstructions
        let maxSearchRounds = 2
        return AsyncThrowingStream { continuation in
            let requestTask = Task {
                do {
                    var extraToolMessages: [[String: Any]] = []
                    var allowTools = webSearchAPIKey.map { !$0.isEmpty } ?? false
                    var searchRounds = 0
                    var retriedWithoutTools = false

                    while true {
                        let useWebSearchTool = allowTools && searchRounds < maxSearchRounds
                        let request = try ChatCompletionRequest(
                            original: original,
                            instruction: instruction,
                            history: history,
                            selection: selection,
                            apiKey: apiKey,
                            stream: true,
                            intent: .ask,
                            isExpandedQuickAI: true,
                            customInstructions: customInstructions,
                            enableWebSearchTool: useWebSearchTool,
                            extraToolMessages: extraToolMessages
                        ).makeURLRequest()

                        let (bytes, response) = try await session.bytes(for: request)

                        guard let httpResponse = response as? HTTPURLResponse else {
                            continuation.finish(throwing: AIError.networkError)
                            return
                        }

                        if httpResponse.statusCode == 400,
                           searchRounds == 0,
                           useWebSearchTool,
                           !retriedWithoutTools {
                            allowTools = false
                            retriedWithoutTools = true
                            continue
                        }

                        guard (200...299).contains(httpResponse.statusCode) else {
                            let body = try await Self.readErrorBody(from: bytes)
                            continuation.finish(
                                throwing: AIError.apiError(
                                    statusCode: httpResponse.statusCode,
                                    message: AIError.message(fromResponseBody: body)
                                )
                            )
                            return
                        }

                        var yieldedText = false
                        var truncated = false
                        var pendingToolCalls: [Int: (id: String, name: String, arguments: String)] = [:]

                        streamLoop: for try await line in bytes.lines {
                            for event in ChatCompletionResponse.streamEvents(from: line) {
                                switch event {
                                case .delta(let content):
                                    if !content.isEmpty { yieldedText = true }
                                    continuation.yield(.textDelta(content))
                                case .toolCallDelta(let index, let id, let name, let argumentsChunk):
                                    var entry = pendingToolCalls[index] ?? (id: "", name: "", arguments: "")
                                    if let id, !id.isEmpty { entry.id = id }
                                    if let name, !name.isEmpty { entry.name = name }
                                    if let argumentsChunk { entry.arguments += argumentsChunk }
                                    pendingToolCalls[index] = entry
                                case .truncated(let content):
                                    if !content.isEmpty { yieldedText = true }
                                    continuation.yield(.textDelta(content))
                                    truncated = true
                                case .failed(let message):
                                    continuation.finish(throwing: AIError.responseIssue(message))
                                    return
                                case .done:
                                    break streamLoop
                                case .ignored:
                                    continue
                                }
                            }
                        }

                        let webSearchCalls = pendingToolCalls
                            .sorted { $0.key < $1.key }
                            .filter { $0.value.name == "web_search" }

                        if !webSearchCalls.isEmpty,
                           let tavilyKey = webSearchAPIKey,
                           !tavilyKey.isEmpty,
                           searchRounds < maxSearchRounds {
                            let assistantToolCalls: [[String: Any]] = webSearchCalls.map { index, call in
                                [
                                    "id": call.id.isEmpty ? "call_\(index)" : call.id,
                                    "type": "function",
                                    "function": [
                                        "name": "web_search",
                                        "arguments": call.arguments,
                                    ],
                                ]
                            }
                            extraToolMessages.append([
                                "role": "assistant",
                                "content": NSNull(),
                                "tool_calls": assistantToolCalls,
                            ])

                            for (index, call) in webSearchCalls {
                                let callID = call.id.isEmpty ? "call_\(index)" : call.id
                                let searchArgs = Self.parseSearchArguments(
                                    from: call.arguments,
                                    fallbackQuery: instruction
                                )
                                continuation.yield(.searchingWeb(query: searchArgs.query))
                                let sources = try await TavilySearchService.search(
                                    query: searchArgs.query,
                                    apiKey: tavilyKey,
                                    topic: searchArgs.topic,
                                    timeRange: searchArgs.timeRange
                                )
                                continuation.yield(.searchCompleted(sources: sources))
                                extraToolMessages.append([
                                    "role": "tool",
                                    "tool_call_id": callID,
                                    "name": "web_search",
                                    "content": TavilySearchService.formatToolOutput(
                                        query: searchArgs.query,
                                        sources: sources
                                    ),
                                ])
                            }

                            searchRounds += 1
                            continue
                        }

                        if truncated {
                            continuation.finish(throwing: AIError.responseIssue(yieldedText
                                ? "The reply was cut off at the model's output limit."
                                : "The reply ran out of room before any text came back. Try again, or ask for something shorter."))
                            return
                        }
                        continuation.finish()
                        return
                    }
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { @Sendable _ in
                requestTask.cancel()
            }
        }
    }

    private static func parseSearchArguments(
        from arguments: String,
        fallbackQuery: String
    ) -> (query: String, topic: String?, timeRange: String?) {
        guard
            let data = arguments.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return (fallbackQuery, nil, nil)
        }
        let rawQuery = (json["query"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let query = rawQuery.isEmpty ? fallbackQuery : rawQuery
        let topic = (json["topic"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let timeRange = (json["time_range"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            query: query,
            topic: topic?.isEmpty == false ? topic : nil,
            timeRange: timeRange?.isEmpty == false ? timeRange : nil
        )
    }

    /// Reads an error response body so the user sees the provider's own message
    /// rather than a generic failure.
    private static func readErrorBody(from bytes: URLSession.AsyncBytes) async throws -> Data {
        var body = Data()
        for try await byte in bytes {
            body.append(byte)
            if body.count >= maxErrorBodyBytes { break }
        }
        return body
    }
}
