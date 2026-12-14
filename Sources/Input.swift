import Foundation

/// A tap must start and end with no other key involved. Ignore auto-repeat and chords.
struct TapSequence {
    private var pressedAt: TimeInterval?
    private var releasedAt: TimeInterval?
    private var down = false
    var awaitingSecondTap: Bool { releasedAt != nil }

    mutating func cancel() {
        pressedAt = nil
        releasedAt = nil
    }

    mutating func command(down newValue: Bool, at time: TimeInterval, alone: Bool = true) -> Bool {
        defer { down = newValue }
        guard newValue != down, alone else { cancel(); return false }
        if newValue {
            pressedAt = time
            return false
        }
        defer { pressedAt = nil }
        guard let start = pressedAt, (0...0.35).contains(time - start) else {
            cancel()
            return false
        }
        if let last = releasedAt, (0...0.45).contains(time - last) {
            releasedAt = nil
            return true
        }
        releasedAt = time
        return false
    }
}

enum Selection {
    static func word(_ raw: String, cleaner: PaperCleaner? = nil) -> String? {
        guard raw.utf8.count <= 256 else { return nil }
        var text = raw.precomposedStringWithCompatibilityMapping
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‐", with: "-")
            .replacingOccurrences(of: #"[\u200B\uFEFF\u2060]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{00ad}", with: "")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
        if let cleaner, text.contains(where: { $0.isNewline }) {
            text = cleaner.clean(text)
        }
        text = text.replacingOccurrences(of: #"-\h*\R\s*"#, with: "", options: .regularExpression)
        guard text.count <= 64, text.range(of: #"^[A-Za-z]+(?:[-'][A-Za-z]+)*$"#, options: .regularExpression) != nil else { return nil }
        return text
    }
}

extension Selection {
    enum Lookup: Equatable {
        case word(String), sentence(String), invalid, tooLong
    }

    static let sentenceLimit = 800

    /// Use the original word rules first, including hyphenated words split by PDF wrapping.
    static func lookup(_ raw: String, cleaner: PaperCleaner) -> Lookup {
        guard raw.utf8.count <= 8192 else { return .tooLong }
        if let word = word(raw, cleaner: cleaner) { return .word(word) }
        guard !raw.contains("\0") else { return .invalid }
        // Keep math symbols and superscripts intact. Expand only common PDF ligatures.
        var text = raw.replacingOccurrences(of: #"[\u2060\u200B\uFEFF]"#, with: "", options: .regularExpression)
        for (glyph, spelling) in [("ﬀ","ff"), ("ﬁ","fi"), ("ﬂ","fl"), ("ﬃ","ffi"), ("ﬄ","ffl")] {
            text = text.replacingOccurrences(of: glyph, with: spelling)
        }
        text = cleaner.clean(text)
        guard text.count <= sentenceLimit else { return .tooLong }
        let words = text.split(whereSeparator: \.isWhitespace).lazy.filter { token in
            token.contains { $0.isASCII && $0.isLetter }
        }
        guard words.prefix(2).count == 2 else { return .invalid }
        return .sentence(text)
    }
}
