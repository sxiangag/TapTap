import Foundation

extension PaperCleaner {
    // Only change copied content with evidence of wrapping. Returning nil also
    // preserves all the original pasteboard representations, including rich text.
    func cleanCopiedText(_ raw: String) -> String? {
        guard raw.utf8.count <= 256_000, raw.contains(where: \.isNewline),
              !raw.contains("\0"), !raw.contains("\t"), !Self.structured.matches(raw) else { return nil }

        let rows = raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard rows.count <= 5000 else { return nil }
        let lines = rows.map { $0.trimmingCharacters(in: .whitespaces) }

        // Repeated fields separated by runs of spaces or commas suggest tabular data.
        var spaced = 0, csv = 0
        for line in lines where !line.isEmpty {
            if line.contains("  ") { spaced += 1 }
            if line.contains(",") && !line.contains(", ") { csv += 1 }
            if spaced >= 2 || csv >= 2 { return nil }
        }

        var result: [String] = []
        var start = 0
        var previous: Int?
        var changed = false
        func appendGroup(through end: Int) {
            if start == end {
                result.append(String(rows[start]))
            } else {
                result.append(clean(lines[start...end].joined(separator: "\n")))
                changed = true
            }
        }
        for i in lines.indices where !lines[i].isEmpty {
            if let last = previous {
                let gap = i - last
                if gap > 2 || !Self.wraps(lines[last], lines[i], blank: gap == 2) {
                    appendGroup(through: last)
                    result.append(contentsOf: rows[(last + 1)..<i].map(String.init))
                    start = i
                }
            } else {
                result.append(contentsOf: rows[..<i].map(String.init))
                start = i
            }
            previous = i
        }
        guard let last = previous else { return nil }
        appendGroup(through: last)
        guard changed else { return nil }
        result.append(contentsOf: rows[(last + 1)...].map(String.init))
        let output = result.joined(separator: "\n")
        return output.isEmpty || output == raw ? nil : output
    }

    private static func wraps(_ left: String, _ right: String, blank: Bool) -> Bool {
        guard let end = left.last, let next = right.first else { return false }
        if "-‐\u{00ad}".contains(end), left.dropLast().last?.isLetter == true, next.isLetter {
            return true
        }
        if ".!?。！？:：;；…".contains(end) { return false }
        if next.isLowercase || ",.;，。；".contains(next) {
            // Short lines often represent separate messages, names or headings.
            let words = left.split(separator: " ")
            return (left.count >= 22 && words.count >= 3) ||
                (words.count >= 4 && right.count >= 12 && !blank)
        }
        if !blank, end.isCJK && next.isCJK { return left.count >= 16 }
        return !blank && left.count >= 45 && left.split(separator: " ").count >= 6 &&
               (next.isUppercase || next.isNumber)
    }

    // Reject the whole selection if any line looks like code, a formula, a list,
    // a log entry, a quoted message or a Markdown/table delimiter.
    private static let structured = try! NSRegularExpression(pattern: #"""
    (?imx)
    ^(?:
        \x20{2,}\S |
        \h*(?:
            [\x23>*•▪‣●○◦▶◆–—+\-]\h* |
            (?:\(?\d{1,4}[.)、]|[a-z][.)]|[一二三四五六七八九十]+、)\h+ |
            \[?\d{1,2}:\d\d | [^:\r\n]{1,22}[:：]\h |
            (?:def|class|func|let|var|const|import|from\h+\S+\h+import|return|select|insert|update|delete|create|async|function|public|private|package|export|sudo|git|pip|npm|python3?)\b |
            (?:https?://|www\.|//|/\*|\$\h|~?/)
        )
    )
    | [\{\}\|=`\\$] | </?[a-z][^>\r\n]*> | \w\( | -> | :: | ;\h*$
    """#)
}

private extension NSRegularExpression {
    func matches(_ text: String) -> Bool {
        firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }
}
