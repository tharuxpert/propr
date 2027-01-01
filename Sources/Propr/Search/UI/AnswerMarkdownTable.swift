import AppKit

/// Each cell is an attributed paragraph. TextKit wraps and measures it in the
/// same container as the surrounding answer, including when the panel resizes.
@MainActor
enum AnswerMarkdownTable {
    static func render(lines: [String], at index: Int) -> (text: NSAttributedString, next: Int)? {
        guard index + 1 < lines.count, let header = cells(lines[index]),
              let divider = cells(lines[index + 1]), divider.count == header.count,
              divider.allSatisfy({ $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil })
        else { return nil }

        let table = NSTextTable()
        table.numberOfColumns = header.count
        table.layoutAlgorithm = .fixedLayoutAlgorithm
        table.collapsesBorders = true
        table.setContentWidth(100, type: .percentageValueType)
        let output = NSMutableAttributedString()
        let alignments = divider.map { marker -> NSTextAlignment in
            if marker.hasSuffix(":") { return marker.hasPrefix(":") ? .center : .right }
            return marker.hasPrefix(":") ? .left : .natural
        }

        func append(_ values: [String], row: Int) {
            let font = NSFont.systemFont(ofSize: 14, weight: row == 0 ? .semibold : .regular)
            for column in header.indices {
                let block = NSTextTableBlock(
                    table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                block.setWidth(5, type: .absoluteValueType, for: .padding)
                block.setWidth(0.5, type: .absoluteValueType, for: .border)
                block.setBorderColor(.separatorColor)
                if row == 0 { block.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07) }
                let paragraph = NSMutableParagraphStyle()
                paragraph.textBlocks = [block]
                paragraph.alignment = alignments[column]
                paragraph.lineSpacing = 2

                // Keep an empty cell addressable even at the end of a streamed row.
                let start = output.length
                let value = column < values.count ? values[column] : ""
                output.append(SearchAnswerFormatter.inline(value, baseFont: font))
                if output.length == start { output.append(NSAttributedString(string: " ", attributes: [.font: font])) }
                output.append(NSAttributedString(string: "\n", attributes: [.font: font]))
                output.addAttribute(.paragraphStyle, value: paragraph,
                                    range: NSRange(location: start, length: output.length - start))
            }
        }

        append(header, row: 0)
        var next = index + 2
        while next < lines.count, let values = cells(lines[next]), values.count <= header.count {
            append(values, row: next - index - 1)
            next += 1
        }
        output.deleteCharacters(in: NSRange(location: output.length - 1, length: 1))
        return (output, next)
    }

    /// TextKit separates all cells with paragraph breaks. Copy columns with
    /// tabs instead so a plain-text paste still distinguishes rows from cells.
    static func plainText(_ content: NSAttributedString) -> String {
        let text = NSMutableString(string: content.string)
        content.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: content.length)) {
            value, range, _ in
            guard let style = value as? NSParagraphStyle,
                  let cell = style.textBlocks.first as? NSTextTableBlock,
                  cell.startingColumn + 1 < cell.table.numberOfColumns,
                  text.character(at: range.upperBound - 1) == 10 else { return }
            text.replaceCharacters(in: NSRange(location: range.upperBound - 1, length: 1), with: "\t")
        }
        return text as String
    }

    /// Optional outer pipes delimit the row. Pipes inside code spans or
    /// escaped with a backslash belong to the cell, not the table structure.
    private static func cells(_ line: String) -> [String]? {
        guard line.contains("|") else { return nil }
        let text = line.trimmingCharacters(in: .whitespaces)
        var remainder = text[...]
        var result: [String] = []
        var value = ""
        var ticks = 0
        while let character = remainder.popFirst() {
            if character == "\\", let escaped = remainder.first, escaped == "|" || escaped == "\\" {
                value.append(escaped)
                remainder.removeFirst()
            } else if character == "`" {
                let run = remainder.prefix(while: { $0 == "`" })
                let count = run.count + 1
                if ticks == 0 { ticks = count } else if ticks == count { ticks = 0 }
                value.append(character)
                value.append(contentsOf: run)
                remainder.removeFirst(count - 1)
            } else if character == "|", ticks == 0 {
                result.append(value.trimmingCharacters(in: .whitespaces))
                value = ""
            } else {
                value.append(character)
            }
        }
        guard !result.isEmpty else { return nil }
        if text.hasPrefix("|") { result.removeFirst() }
        if !value.isEmpty { result.append(value.trimmingCharacters(in: .whitespaces)) }
        return result.isEmpty ? nil : result
    }
}
