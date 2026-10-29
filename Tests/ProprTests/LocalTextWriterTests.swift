import AppKit
import Testing

@testable import Propr

@MainActor
struct LocalTextWriterTests {
    private func makeView(_ text: String, selecting range: NSRange) -> NSTextView {
        let view = NSTextView()
        view.string = text
        view.setSelectedRange(range)
        return view
    }

    @Test("Streamed tokens replace the selection and leave the caret after them")
    func replacesSelection() async throws {
        let view = makeView("hey u there", selecting: NSRange(location: 4, length: 1))
        let writer = LocalTextWriter(textView: view)

        try writer.prepareForReplacement(replacingWholeValue: false)
        try await writer.append("are ")
        try await writer.append("you")

        #expect(view.string == "hey are you there")
        #expect(view.selectedRange() == NSRange(location: 11, length: 0))
    }

    @Test("Replacing the whole value clears everything before writing")
    func replacesWholeValue() async throws {
        let view = makeView("draft", selecting: NSRange(location: 5, length: 0))
        let writer = LocalTextWriter(textView: view)

        try writer.prepareForReplacement(replacingWholeValue: true)
        try await writer.append("Final")

        #expect(view.string == "Final")
    }

    @Test("Written text keeps the view's font and colour after the field is cleared")
    func keepsViewStyle() async throws {
        let view = makeView("draft", selecting: NSRange(location: 5, length: 0))
        view.font = .systemFont(ofSize: 14)
        view.textColor = .labelColor
        let writer = LocalTextWriter(textView: view)

        try writer.prepareForReplacement(replacingWholeValue: true)
        try await writer.append("Final")

        let attributes = try #require(view.textStorage).attributes(at: 0, effectiveRange: nil)
        #expect(attributes[.foregroundColor] as? NSColor == .labelColor)
        #expect(attributes[.font] as? NSFont == .systemFont(ofSize: 14))
    }

    @Test("Restore puts back the value and the selection")
    func restores() async throws {
        let view = makeView("one two", selecting: NSRange(location: 4, length: 3))
        let writer = LocalTextWriter(textView: view)
        let before = try #require(writer.currentState())

        try writer.prepareForReplacement(replacingWholeValue: false)
        try await writer.append("three")
        writer.restore(before)

        #expect(view.string == "one two")
        #expect(view.selectedRange() == NSRange(location: 4, length: 3))
    }

    @Test("A follow-up refuses to select text the user has since changed")
    func refusesChangedText() {
        let view = makeView("Hello there", selecting: NSRange(location: 0, length: 0))
        let writer = LocalTextWriter(textView: view)

        #expect(throws: TextApplyError.self) {
            try writer.selectPreviouslyAppliedText("Howdy", range: CFRange(location: 0, length: 5))
        }
    }
}
