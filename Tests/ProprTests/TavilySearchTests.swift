import Foundation
import Testing
@testable import Propr

@Suite("Tavily web search")
struct TavilySearchTests {
    @Test("parseResults decodes valid JSON, skips empty URLs, and caps long snippets")
    func parseResultsValidSkipsEmptyAndTruncates() throws {
        let longContent = String(repeating: "a", count: 860)
        let json = """
        {
          "results": [
            {
              "title": "  Swift Concurrency  ",
              "url": "  https://www.swift.org/documentation/  ",
              "content": "  Structured concurrency overview.  ",
              "published_date": "  2026-12-18  "
            },
            {
              "title": "Missing URL",
              "url": "   ",
              "content": "Should be skipped"
            },
            {
              "title": "Long Snippet",
              "url": "https://example.com/long",
              "content": "\(longContent)",
              "published_date": "   "
            }
          ]
        }
        """

        let sources = try TavilySearchService.parseResults(from: Data(json.utf8))
        #expect(sources.count == 2)

        #expect(sources[0].title == "Swift Concurrency")
        #expect(sources[0].url == "https://www.swift.org/documentation/")
        #expect(sources[0].snippet == "Structured concurrency overview.")
        #expect(sources[0].publishedDate == "2026-12-18")

        #expect(sources[1].title == "Long Snippet")
        #expect(sources[1].url == "https://example.com/long")
        #expect(sources[1].snippet.count == 800)
        #expect(sources[1].snippet.hasSuffix("…"))
        #expect(sources[1].publishedDate == nil)
    }

    @Test("formatToolOutput handles empty and populated results")
    func formatToolOutputCases() {
        let empty = TavilySearchService.formatToolOutput(query: "swift 6", sources: [])
        #expect(empty == "No web results found for: swift 6")

        let sources = [
            WebSearchSource(
                title: "Swift.org",
                url: "https://www.swift.org/",
                snippet: "The Swift Programming Language.",
                publishedDate: "2026-12-20"
            ),
            WebSearchSource(
                title: "Apple Developer",
                url: "https://developer.apple.com/swift/",
                snippet: "Build apps with Swift."
            )
        ]

        let output = TavilySearchService.formatToolOutput(query: "swift", sources: sources)
        #expect(output.contains("1. Swift.org"))
        #expect(output.contains("URL: https://www.swift.org/"))
        #expect(output.contains("Published: 2026-12-20"))
        #expect(output.contains("Snippet: The Swift Programming Language."))
        #expect(output.contains("2. Apple Developer"))
        #expect(output.contains("URL: https://developer.apple.com/swift/"))
        #expect(output.contains("Snippet: Build apps with Swift."))
        #expect(output.components(separatedBy: "Published:").count == 2)
    }

    @Test("WebSearchSource displayHost strips leading www. and falls back to url")
    func displayHostBehavior() {
        let withWWW = WebSearchSource(
            title: "Example",
            url: "https://www.example.com/path?q=1",
            snippet: ""
        )
        #expect(withWWW.displayHost == "example.com")

        let withoutWWW = WebSearchSource(
            title: "Sub",
            url: "https://docs.example.com/guide",
            snippet: ""
        )
        #expect(withoutWWW.displayHost == "docs.example.com")

        let invalid = WebSearchSource(
            title: "Invalid",
            url: "not-a-valid-url",
            snippet: ""
        )
        #expect(invalid.displayHost == "not-a-valid-url")
    }
}
