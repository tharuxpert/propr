import AppKit
import Testing
@testable import Propr

@MainActor
struct AnswerMarkdownTests {
    @Test("Fences shield literal Markdown, line breaks and shorter fences")
    func literalCode() {
        let code = "    <br>\n```\n| x | y |\n| --- | --- |\n| a | b |\n\n**literal**"
        for marker in ["````", "~~~"] {
            let rendered = SearchAnswerFormatter.render("\(marker)html\n\(code)\n\(marker)")
            #expect(rendered.string == code)
        }
        #expect(SearchAnswerFormatter.render("```x + y```").string == "x + y")
        #expect(SearchAnswerFormatter.render("a<br>b `<br>`").string == "a\nb <br>")
    }

    @Test("An unfinished streamed fence preserves whitespace and Markdown")
    func partialFence() {
        let rendered = SearchAnswerFormatter.render("Intro\r\n```swift\r\n    # literal\r\n\r\n  return")
        #expect(rendered.string == "Intro\n    # literal\n\n  return")
    }

    @Test("Table cells retain escaped pipes, inline code, alignment and incomplete rows")
    func tableCells() throws {
        let text = SearchAnswerFormatter.render(
            "Name | Value\n:--- | ---:\nA\\|B | `x|y`\n| More |\n\nAfter")
        #expect(AnswerMarkdownTable.plainText(text) == "Name\tValue\nA|B\tx|y\nMore\t \n\nAfter")
        let index = (text.string as NSString).range(of: "x|y").location
        let style = try #require(text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)
        #expect(style.alignment == .right)
        #expect(text.attribute(.proprCode, at: index, effectiveRange: nil) as? Bool == false)
        #expect(AnswerTextSizing.height(for: text, width: 380, maxHeight: 1000) > 80)
    }

    @Test("Heading hierarchy and wrapped list indentation survive rendering")
    func hierarchy() throws {
        let text = SearchAnswerFormatter.render("# Title\n## Section\n### Topic\n  - list\n10. ordered")
        func size(_ word: String) throws -> CGFloat {
            let index = (text.string as NSString).range(of: word).location
            let font = try #require(text.attribute(.font, at: index, effectiveRange: nil) as? NSFont)
            return font.pointSize
        }
        let sizes = try ["Title", "Section", "Topic", "list"].map(size)
        #expect(sizes == sizes.sorted(by: >))
        #expect(Set(sizes).count == 4)
        for word in ["list", "ordered"] {
            let index = (text.string as NSString).range(of: word).location
            let style = try #require(text.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle)
            #expect(style.headIndent > 0)
        }
    }
}
