import AppKit

/// Renders the small amount of Markdown a lookup model may return without
/// flattening paragraphs or showing markup characters in the answer panel.
@MainActor
enum SearchAnswerFormatter {
    private static let bodyFont = NSFont.systemFont(ofSize: 14)

    static func render(_ answer: String) -> NSAttributedString {
        let output = NSMutableAttributedString(string: "")
        let lines = answer.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var fence: String?
        var index = 0
        var needsNewline = false
        var previousStyle: NSParagraphStyle = paragraphStyle()

        func append(_ part: NSAttributedString, indent: CGFloat = 0) {
            if needsNewline {
                output.append(NSAttributedString(
                    string: "\n", attributes: [.paragraphStyle: previousStyle, .font: bodyFont]))
            }
            needsNewline = true
            let start = output.length
            output.append(part)
            // Tables supply their own paragraph style for each cell.
            if part.length > 0,
               let style = part.attribute(.paragraphStyle, at: part.length - 1, effectiveRange: nil)
                   as? NSParagraphStyle {
                previousStyle = style
            } else {
                previousStyle = paragraphStyle(indent: indent)
                output.addAttribute(.paragraphStyle, value: previousStyle,
                                    range: NSRange(location: start, length: part.length))
            }
        }

        while index < lines.count {
            let originalLine = lines[index]
            index += 1
            let trimmed = originalLine.trimmingCharacters(in: .whitespaces)
            if let marker = fence {
                if trimmed.hasPrefix(marker), trimmed.allSatisfy({ $0 == marker.first }) {
                    fence = nil
                    continue
                }
                append(NSAttributedString(
                    string: originalLine,
                    attributes: [.font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular),
                                 .foregroundColor: NSColor.labelColor,
                                 .proprCode: true]))
            } else if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = trimmed.prefix { $0 == trimmed.first }
                // A backtick in the info string makes this an inline span, not a fence.
                if marker.first == "`", trimmed.dropFirst(marker.count).contains("`") {
                    append(inline(originalLine, baseFont: bodyFont))
                } else {
                    fence = String(marker)
                }
            } else if let table = AnswerMarkdownTable.render(lines: lines, at: index - 1) {
                append(table.text)
                index = table.next
            } else {
                var line = originalLine
                let font = bodyFont
                if line.range(
                    of: #"^\s{0,3}(-{3,}|_{3,}|\*{3,})\s*$"#,
                    options: .regularExpression
                ) != nil {
                    append(NSAttributedString(
                        string: String(repeating: "─", count: 16),
                        attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
                } else if let heading = line.range(of: #"^\s{0,3}#{1,6}\s+"#, options: .regularExpression) {
                    let level = line[heading].filter { $0 == "#" }.count
                    line.removeSubrange(heading)
                    let size = max(15, 21 - level * 2)
                    append(inline(line, baseFont: .systemFont(ofSize: CGFloat(size), weight: .semibold)))
                } else if let task = line.range(
                    of: #"^\s*[-*+]\s+\[[ xX]\]\s+"#, options: .regularExpression
                ) {
                    let box = line[task].contains("x") || line[task].contains("X") ? "☑ " : "☐ "
                    let prefix = indent(of: line, in: task) + box
                    line.replaceSubrange(task, with: prefix)
                    append(inline(line, baseFont: font), indent: width(of: prefix))
                } else if let bullet = line.range(of: #"^\s*[-*+]\s+"#, options: .regularExpression) {
                    let prefix = indent(of: line, in: bullet) + "• "
                    line.replaceSubrange(bullet, with: prefix)
                    append(inline(line, baseFont: font), indent: width(of: prefix))
                } else if let quote = line.range(of: #"^\s{0,3}>\s?"#, options: .regularExpression) {
                    line.removeSubrange(quote)
                    let quoted = NSMutableAttributedString(string: "│ ", attributes: [
                        .font: font, .foregroundColor: NSColor.secondaryLabelColor])
                    quoted.append(inline(line, baseFont: font))
                    append(quoted, indent: width(of: "│ "))
                } else if let number = line.range(of: #"^\s*\d+[.)]\s+"#, options: .regularExpression) {
                    append(inline(line, baseFont: font), indent: width(of: String(line[number])))
                } else {
                    append(inline(line, baseFont: font))
                }
            }
        }

        return output
    }

    private static func width(of prefix: String) -> CGFloat {
        (prefix as NSString).size(withAttributes: [.font: bodyFont]).width
    }

    private static func paragraphStyle(indent: CGFloat = 0) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3
        style.headIndent = indent
        return style
    }

    static func inline(_ line: String, baseFont: NSFont) -> NSAttributedString {
        guard let parsed = try? AttributedString(
            markdown: line,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
        else {
            return NSAttributedString(
                string: line,
                attributes: [.font: baseFont, .foregroundColor: NSColor.labelColor])
        }

        let output = NSMutableAttributedString(string: "")
        for run in parsed.runs {
            var font = baseFont
            if let intent = run.inlinePresentationIntent {
                if intent.contains(.stronglyEmphasized) {
                    font = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
                }
                if intent.contains(.emphasized) {
                    font = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
                }
                if intent.contains(.code) {
                    font = .monospacedSystemFont(ofSize: 13, weight: .regular)
                }
            }
            var attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: NSColor.labelColor
            ]
            if let intent = run.inlinePresentationIntent, intent.contains(.code) {
                attributes[.proprCode] = false
            }
            if let intent = run.inlinePresentationIntent, intent.contains(.strikethrough) {
                attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            }
            if let url = run.link, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                attributes[.link] = url
                attributes[.foregroundColor] = NSColor.linkColor
            }
            let text = String(parsed[run.range].characters)
            let isCode = run.inlinePresentationIntent?.contains(.code) == true
            output.append(NSAttributedString(
                string: isCode || !text.contains("<") ? text : normalizeBreaks(text),
                attributes: attributes))
        }
        return output
    }

    private static func normalizeBreaks(_ text: String) -> String {
        text.replacingOccurrences(
            of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
    }

    /// Leading whitespace of a matched list marker, so nested items keep their
    /// depth instead of flattening to the left edge.
    private static func indent(of line: String, in match: Range<String.Index>) -> String {
        String(line[match].prefix(while: { $0 == " " || $0 == "\t" }))
    }
}
