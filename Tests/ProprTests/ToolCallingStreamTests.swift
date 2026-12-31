import Foundation
import Testing

@testable import Propr

struct ToolCallingStreamTests {

    private func makeRequest(
        intent: RefineIntent = .ask,
        enableWebSearchTool: Bool = false,
        extraToolMessages: [[String: Any]] = []
    ) -> ChatCompletionRequest {
        ChatCompletionRequest(
            original: "",
            instruction: "What is the latest Swift release?",
            selection: ModelSelection(
                id: UUID(),
                displayName: "gpt-4o",
                endpointID: UUID(),
                modelName: "gpt-4o",
                baseURL: "https://api.example.com/v1"
            ),
            apiKey: "sk-test",
            stream: true,
            intent: intent,
            enableWebSearchTool: enableWebSearchTool,
            extraToolMessages: extraToolMessages
        )
    }

    @Test("streamEvents parses tool_call deltas across multiple SSE chunks")
    func parsesToolCallDeltaChunks() {
        let chunk1 = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_abc","type":"function","function":{"name":"web_search","arguments":""}}]}}]}"#
        let chunk2 = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"{\"query\":\"Swift "}}]}}]}"#
        let chunk3 = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"function":{"arguments":"6.1 release\"}"}}]}}]}"#

        let events1 = ChatCompletionResponse.streamEvents(from: chunk1)
        let events2 = ChatCompletionResponse.streamEvents(from: chunk2)
        let events3 = ChatCompletionResponse.streamEvents(from: chunk3)

        #expect(events1 == [.toolCallDelta(index: 0, id: "call_abc", name: "web_search", argumentsChunk: "")])
        #expect(events2 == [.toolCallDelta(index: 0, id: nil, name: nil, argumentsChunk: "{\"query\":\"Swift ")])
        #expect(events3 == [.toolCallDelta(index: 0, id: nil, name: nil, argumentsChunk: "6.1 release\"}")])

        // Existing single-event API stays consistent with the first event.
        #expect(ChatCompletionResponse.streamEvent(from: chunk1) == events1.first)
    }

    @Test("streamEvents parses multiple tool_call deltas in a single SSE line")
    func parsesMultipleToolCallsInOneLine() {
        let line = #"data: {"choices":[{"delta":{"tool_calls":[{"index":0,"id":"call_1","function":{"name":"web_search","arguments":"{\"query\":\"a\"}"}},{"index":1,"id":"call_2","function":{"name":"web_search","arguments":"{\"query\":\"b\"}"}}]}}]}"#

        let events = ChatCompletionResponse.streamEvents(from: line)
        #expect(events.count == 2)
        #expect(events[0] == .toolCallDelta(index: 0, id: "call_1", name: "web_search", argumentsChunk: "{\"query\":\"a\"}"))
        #expect(events[1] == .toolCallDelta(index: 1, id: "call_2", name: "web_search", argumentsChunk: "{\"query\":\"b\"}"))
    }

    @Test("payload includes web_search tool only when enabled in ask mode")
    func payloadToolsFlag() {
        let enabledAsk = makeRequest(intent: .ask, enableWebSearchTool: true)
        let tools = enabledAsk.payload["tools"] as? [[String: Any]]
        #expect(tools?.count == 1)
        let firstTool = tools?.first
        #expect(firstTool?["type"] as? String == "function")
        let function = firstTool?["function"] as? [String: Any]
        #expect(function?["name"] as? String == "web_search")
        #expect(enabledAsk.systemPrompt.contains("web_search"))

        let disabledAsk = makeRequest(intent: .ask, enableWebSearchTool: false)
        #expect(disabledAsk.payload["tools"] == nil)
        #expect(!disabledAsk.systemPrompt.contains("web_search"))

        let enabledAuto = makeRequest(intent: .auto, enableWebSearchTool: true)
        #expect(enabledAuto.payload["tools"] == nil)
    }

    @Test("payload appends extraToolMessages cleanly")
    func payloadAppendsExtraToolMessages() throws {
        let extra: [[String: Any]] = [
            [
                "role": "assistant",
                "content": NSNull(),
                "tool_calls": [[
                    "id": "call_1",
                    "type": "function",
                    "function": [
                        "name": "web_search",
                        "arguments": #"{"query":"latest Swift"}"#,
                    ],
                ]],
            ],
            [
                "role": "tool",
                "tool_call_id": "call_1",
                "name": "web_search",
                "content": "Search results for latest Swift",
            ],
        ]

        let req = makeRequest(intent: .ask, enableWebSearchTool: true, extraToolMessages: extra)
        let messages = try #require(req.payload["messages"] as? [Any])
        #expect(messages.count == 4)

        let assistantMsg = try #require(messages[2] as? [String: Any])
        #expect(assistantMsg["role"] as? String == "assistant")
        #expect((assistantMsg["tool_calls"] as? [[String: Any]])?.count == 1)

        let toolMsg = try #require(messages[3] as? [String: Any])
        #expect(toolMsg["role"] as? String == "tool")
        #expect(toolMsg["tool_call_id"] as? String == "call_1")
        #expect(toolMsg["name"] as? String == "web_search")

        // Verify the entire payload serializes cleanly as valid JSON.
        _ = try JSONSerialization.data(withJSONObject: req.payload)
    }

    @Test("ask system prompt includes the current date")
    func askSystemPromptIncludesCurrentDate() {
        var req = makeRequest(intent: .ask, enableWebSearchTool: true)
        req.currentDate = Date(timeIntervalSince1970: 1_797_811_200)  // 2026-12-21 UTC
        let expectedDate = req.currentDate.formatted(date: .complete, time: .omitted)

        #expect(req.systemPrompt.contains("Today is \(expectedDate)."))
        #expect(req.systemPrompt.contains("Never ask the user for today's date"))
    }
}
