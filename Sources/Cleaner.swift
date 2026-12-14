import Foundation

struct PaperCleaner {
    private let known: (String) -> Bool
    init(known: @escaping (String) -> Bool) { self.known = known }

    // Keep meaningful compound hyphens when the combined form is not a known word.
    private func join(_ left: String, _ right: String) -> Bool {
        let a = left.dropLast().reversed().prefix(while: { $0.isLetter }).reversed()
        let b = right.prefix(while: { $0.isLetter })
        guard !a.isEmpty, let first = b.first, first.isLowercase else { return false }
        let prefix = String(a).lowercased()
        // A line break in an existing chain such as "state-of- / the-art".
        let before = left.dropLast(a.count + 1).last
        if before == "-" || right.dropFirst(b.count).first == "-" { return false }
        // ECDICT also lists many unhyphenated web spellings such as "finegrained".
        if ["fine", "high", "low", "cross", "long", "short", "well", "end", "self", "state",
            "real", "zero", "few", "non", "task", "query", "decision", "multi"].contains(prefix),
           known(prefix + "-" + b.lowercased()) { return false }
        let term = prefix + b.lowercased()
        return Lexicon.forms(term).contains(where: known)
    }

    private func boundary(_ left: String, _ right: String, blank: Bool) -> String {
        let item = #"^(?:[•▪‣–*-]|\(?\d{1,3}[.)])\s+"#
        if right.range(of: item, options: .regularExpression) != nil { return "\n" }
        if blank, let last = left.last, ".!?。！？:：”’)]".contains(last),
           right.first?.isLowercase != true { return "\n\n" }
        if let first = right.first, ",.;:!?，。；：！？、)]}".contains(first) { return "" }
        if let last = left.last, "([{".contains(last) { return "" }
        if let last = left.last, let first = right.first,
           last.isCJK && first.isCJK { return "" }
        return " "
    }

    func clean(_ raw: String) -> String {
        guard raw.utf8.count <= 256_000, !raw.contains("\0") else { return raw }
        let normalized = raw.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: #"[\r\x{2028}\x{2029}\f]"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"[\u200B\uFEFF]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\h+"#, with: " ", options: .regularExpression)
        var result = "", previous = ""
        var blank = false
        for row in normalized.components(separatedBy: "\n") {
            let line = row.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { blank = true; continue }
            if !previous.isEmpty {
                if previous.hasSuffix("\u{00AD}") {
                    result.removeLast()
                } else if previous.hasSuffix("-") || previous.hasSuffix("‐") {
                    if join(previous, line) { result.removeLast() }
                    else if previous.dropLast().last?.isWhitespace == true { result += " " }
                } else {
                    result += boundary(previous, line, blank: blank)
                }
            }
            result += line
            previous = line
            blank = false
        }
        return result.replacingOccurrences(of: "\u{00ad}", with: "")
    }
}

extension Character {
    var isCJK: Bool {
        guard let code = unicodeScalars.first?.value else { return false }
        return (0x3400...0x9FFF).contains(code) || (0x3000...0x303F).contains(code) || "，。；：！？".contains(self)
    }
}
