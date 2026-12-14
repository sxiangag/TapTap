import Foundation
import SQLite3

struct Entry {
    let word: String
    let phonetic: String
    let lines: [String]
    let academic: String?
}

/// Used on the serial processing queue. No full dictionary load or network access.
final class Lexicon {
    private var database: OpaquePointer?
    private let academic: [String: String]

    init(directory: URL) throws {
        let glossary = try String(contentsOf: directory.appendingPathComponent("academic.tsv"), encoding: .utf8)
        academic = glossary.split(separator: "\n").reduce(into: [:]) { result, line in
            let fields = line.split(separator: "\t")
            if fields.count == 2 { result[String(fields[0])] = String(fields[1]) }
        }
        let path = directory.appendingPathComponent("words.sqlite").path
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              row("paper") != nil else {
            sqlite3_close(database)
            database = nil
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    deinit { sqlite3_close(database) }

    private func row(_ key: String) -> (sound: String, text: String, lemma: String)? {
        var stmt: OpaquePointer?
        let sql = "SELECT phonetic, meaning, lemma FROM words WHERE word=?"
        guard sqlite3_prepare_v2(database, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        func column(_ i: Int32) -> String { String(cString: sqlite3_column_text(stmt, i)) }
        return (column(0), column(1), column(2))
    }

    static func forms(_ word: String) -> [String] {
        var candidates = [word]
        if word.hasSuffix("'s") { candidates.append(String(word.dropLast(2))) }
        guard word.count >= 4 else { return candidates }
        if word.hasSuffix("ies") || word.hasSuffix("ied") { candidates.append(word.dropLast(3) + "y") }
        if word.hasSuffix("s") { candidates.append(String(word.dropLast())) }
        if word.hasSuffix("es") { candidates.append(String(word.dropLast(2))) }
        for (suffix, n) in [("ing", 3), ("ed", 2)] where word.hasSuffix(suffix) && word.count > n + 2 {
            let stem = String(word.dropLast(n))
            candidates += [stem, stem + "e"]
            if stem.last == stem.dropLast().last { candidates.append(String(stem.dropLast())) }
        }
        return candidates
    }

    func contains(_ word: String) -> Bool { academic[word] != nil || row(word) != nil }

    func lookup(_ word: String) -> Entry? {
        let forms = Self.forms(word.lowercased())
        for key in forms {
            let match = row(key)
            let lemma = match?.lemma ?? ""
            let useLemma = match?.sound.isEmpty == true && !lemma.isEmpty && lemma != key
            let base = useLemma ? row(lemma) : nil
            let sense = academic[key] ?? academic[lemma]
            let meaning = (base?.text.isEmpty == false ? base?.text : match?.text) ?? ""
            guard !meaning.isEmpty || sense != nil else { continue }
            let lines = meaning.split(separator: "\n").map {
                $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ", ", with: "，")
            }.filter { !$0.isEmpty }
            return Entry(word: base != nil ? lemma : key, phonetic: base?.sound ?? match?.sound ?? "",
                         lines: lines, academic: sense)
        }
        return nil
    }
}
