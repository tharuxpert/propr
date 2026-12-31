import Foundation

struct WebSearchSource: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let title: String
    let url: String
    let snippet: String
    let publishedDate: String?

    init(
        id: UUID = UUID(),
        title: String,
        url: String,
        snippet: String,
        publishedDate: String? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.snippet = snippet
        self.publishedDate = publishedDate
    }

    var displayHost: String {
        guard let host = URL(string: url)?.host, !host.isEmpty else {
            return url
        }
        if host.lowercased().hasPrefix("www.") {
            return String(host.dropFirst(4))
        }
        return host
    }
}

enum TavilySearchError: LocalizedError, Sendable {
    case missingAPIKey
    case invalidResponse
    case apiError(statusCode: Int, message: String)

    var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "Tavily API key is missing."
        case .invalidResponse:
            return "Received an invalid response from Tavily."
        case .apiError(let statusCode, let message):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                return "Tavily search failed with status \(statusCode)."
            }
            return "Tavily search failed (\(statusCode)): \(trimmed)"
        }
    }
}

enum TavilySearchService {
    static let endpointURL = URL(string: "https://api.tavily.com/search")!
    private static let maxSnippetLength = 800
    private static let allowedTopics: Set<String> = ["general", "news"]
    private static let allowedTimeRanges: Set<String> = ["day", "week", "month", "year"]

    private struct SearchRequest: Encodable {
        let api_key: String
        let query: String
        let search_depth: String
        let max_results: Int
        let include_answer: Bool
        let topic: String?
        let time_range: String?
    }

    private struct SearchResponse: Decodable {
        let results: [RawResult]?

        struct RawResult: Decodable {
            let title: String?
            let url: String?
            let content: String?
            let published_date: String?
        }
    }

    static func search(
        query: String,
        apiKey: String,
        topic: String? = nil,
        timeRange: String? = nil,
        maxResults: Int = 7
    ) async throws -> [WebSearchSource] {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw TavilySearchError.missingAPIKey
        }

        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitizedTopic = sanitizeOption(topic, allowed: allowedTopics)
        let sanitizedTimeRange = sanitizeOption(timeRange, allowed: allowedTimeRanges)

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(
            SearchRequest(
                api_key: trimmedKey,
                query: trimmedQuery,
                search_depth: "basic",
                max_results: maxResults,
                include_answer: false,
                topic: sanitizedTopic,
                time_range: sanitizedTimeRange
            )
        )

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        configuration.timeoutIntervalForResource = 20
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TavilySearchError.invalidResponse
        }

        guard (200...299).contains(httpResponse.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? ""
            throw TavilySearchError.apiError(statusCode: httpResponse.statusCode, message: message)
        }

        return try parseResults(from: data)
    }

    static func parseResults(from data: Data) throws -> [WebSearchSource] {
        let decoded = try JSONDecoder().decode(SearchResponse.self, from: data)
        guard let results = decoded.results else { return [] }

        return results.compactMap { item in
            let url = (item.url ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty else { return nil }

            let title = (item.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawSnippet = (item.content ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let snippet = truncateSnippet(rawSnippet, limit: maxSnippetLength)
            let rawPublishedDate = (item.published_date ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let publishedDate = rawPublishedDate.isEmpty ? nil : rawPublishedDate

            return WebSearchSource(
                title: title,
                url: url,
                snippet: snippet,
                publishedDate: publishedDate
            )
        }
    }

    static func formatToolOutput(query: String, sources: [WebSearchSource]) -> String {
        guard !sources.isEmpty else {
            return "No web results found for: \(query)"
        }

        var lines: [String] = []
        lines.reserveCapacity(sources.count * 5)

        for (index, source) in sources.enumerated() {
            var entry = "\(index + 1). \(source.title.isEmpty ? source.displayHost : source.title)\n"
            entry += "URL: \(source.url)"
            if let publishedDate = source.publishedDate, !publishedDate.isEmpty {
                entry += "\nPublished: \(publishedDate)"
            }
            if !source.snippet.isEmpty {
                entry += "\nSnippet: \(source.snippet)"
            }
            lines.append(entry)
        }

        return lines.joined(separator: "\n\n")
    }

    private static func sanitizeOption(_ value: String?, allowed: Set<String>) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              allowed.contains(trimmed) else {
            return nil
        }
        return trimmed
    }

    private static func truncateSnippet(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        let cutoff = text.index(text.startIndex, offsetBy: max(0, limit - 1))
        let prefix = text[..<cutoff].trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(prefix)…"
    }
}
