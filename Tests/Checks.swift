import AppKit

private final class TestBoard: Clipboard {
    var changeCount = 0
    var pasteboardItems: [NSPasteboardItem]? = []
    var types: [NSPasteboard.PasteboardType]?
    var failWrite = false
    @discardableResult func replace(with items: [NSPasteboardItem]) -> Bool {
        if failWrite { return false }
        changeCount += 1
        pasteboardItems = items
        return true
    }
}

@main
struct Checks {
    static var total = 0
    static var failures = 0

    static func check(_ condition: Bool, _ name: String) {
        total += 1
        if !condition {
            print("FAIL", name)
            failures += 1
        }
    }

    static func main() throws {
        let root = URL(fileURLWithPath: "dist/TapTap.app/Contents/Resources")
        let lex = try Lexicon(directory: root)
        let cleaner = PaperCleaner(known: lex.contains)
        for (input, expected) in [
            (" Agent systems  increasingly\n\nuse textual skills. ", "Agent systems increasingly use textual skills."),
            ("context over-\n\nhead and a hypernet-\nwork.", "context overhead and a hypernetwork."),
            ("We pro-\r\npose a frame-\nwork.", "We propose a framework."),
            ("contex\u{ad}\ntual", "contextual"),
            ("meta-\nlearning", "meta-learning"),
            ("state-of-\nthe-art", "state-of-the-art"),
            ("state-\nof-the-art", "state-of-the-art"),
            ("state-of-the-\nart", "state-of-the-art"),
            ("up-to-\nthe-minute", "up-to-the-minute"),
            ("plug-\nand-play", "plug-and-play"),
            ("fine-\ngrained", "fine-grained"),
            ("well-\nknown", "well-known"),
            ("high-\nquality", "high-quality"),
            ("long-\nterm", "long-term"),
            ("end-\nto-end", "end-to-end"),
            ("multi-\nmodal", "multi-modal"),
            ("Token-\nLevel", "Token-Level"),
            ("first.\n\nSecond.", "first.\n\nSecond."),
            ("model\n, methods\n.", "model, methods."),
            ("中文段\n落。", "中文段落。"),
            ("  A\t\tB\u{00a0} C\u{200B}D", "A B CD"),
            ("1. One\n2. Two", "1. One\n2. Two"),
            ("A -\nB", "A - B"),
            ("a simple sentence", "a simple sentence"),
            ("", "")
        ] {
            let output = cleaner.clean(input)
            check(output == expected, "clean \(input.debugDescription) -> \(output.debugDescription)")
            check(cleaner.clean(output) == output, "not idempotent: \(output)")
        }

        check(Selection.word("fine-\ngrained", cleaner: cleaner) == "fine-grained", "compound selection")
        check(Selection.word("over-\nhead", cleaner: cleaner) == "overhead", "selection split over lines")
        for (raw, expected) in [
            ("“Attention,”", "Attention"), (" (retrieval). ", "retrieval"), ("don’t", "don't"),
            ("fine-grained", "fine-grained"), ("over-\nhead", "overhead"), ("ﬁdelity", "fidelity")
        ] { check(Selection.word(raw) == expected, "word \(raw)") }
        for text in ["", " ", "two words", "two\nwords", "中文", "page123", "a@b", String(repeating: "a", count: 65)] {
            check(Selection.word(text) == nil, "invalid selection \(text.prefix(20))")
        }
        for key in ["ablation", "retrieval", "inference", "agent", "transformers", "multimodal", "embeddings", "overhead"] {
            check(lex.lookup(key)?.academic != nil, "academic \(key)")
        }
        for key in ["ephemeral", "salient", "context", "generalization", "robust", "intricate", "abandoning"] {
            let entry = lex.lookup(key)
            check(entry?.lines.isEmpty == false && entry?.phonetic.isEmpty == false, "definition \(key)")
        }
        check(lex.lookup("zzzxqffxz") == nil, "unknown word")
        check(lex.lookup("ablations")?.word == "ablation", "lemma")
        check(lex.lookup("EPHEMERAL")?.lines.first?.contains("短暂") == true, "case insensitive")

        for (raw, expected): (String, Selection.Lookup) in [
            ("retrieval", .word("retrieval")), ("ephemeral.", .word("ephemeral")),
            ("hypernet-\nwork", .word("hypernetwork")), ("fine-\ngrained", .word("fine-grained")),
            ("in light of", .sentence("in light of")),
            ("This approach reduces context over-\nhead.", .sentence("This approach reduces context overhead.")),
            ("  We   propose a new\r\napproach.  ", .sentence("We propose a new approach.")),
            ("Do you agree?", .sentence("Do you agree?")),
            ("We use a ﬁne-grained model.", .sentence("We use a fine-grained model.")),
            ("This costs O(n²).", .sentence("This costs O(n²).")),
            ("The ﬁrst sentence.\n\nThe second.", .sentence("The first sentence.\n\nThe second.")),
            ("", .invalid), ("42", .invalid), ("abc@example.com", .invalid), ("你好，世界。", .invalid),
            ("a\u{0} b", .invalid), ("\n  ", .invalid), ("!?...", .invalid),
            (String(repeating: "a ", count: 402), .tooLong),
            (String(repeating: "x", count: 9000), .tooLong)
        ] {
            check(Selection.lookup(raw, cleaner: cleaner) == expected, "lookup route \(raw.prefix(50))")
        }
        let long = String(repeating: "Reading papers is easier. ", count: 20)
        check(Selection.lookup(long, cleaner: cleaner) == .sentence(String(long.dropLast())), "sentence over 256 bytes")

        var seq = TapSequence()
        func press(_ t: Double, _ held: Double = 0.04) -> Bool {
            _ = seq.command(down: true, at: t)
            return seq.command(down: false, at: t + held)
        }
        check(!press(0) && press(0.24), "double tap")
        check(!press(0.3), "triple tap")
        check(!press(1) && !press(1.5), "slow")
        seq.cancel()
        _ = seq.command(down: true, at: 2)
        seq.cancel()
        check(!seq.command(down: false, at: 2.1) && !press(2.2), "copy then command")
        _ = seq.command(down: true, at: 2.3)
        seq.cancel()
        check(!seq.command(down: false, at: 2.4), "command then copy")
        check(!press(3, 0.4) && !press(3.5), "long press")
        seq.cancel()
        check(!press(4) && press(4.30), "valid after cancellation")
        seq = TapSequence()
        check(!press(6) && seq.awaitingSecondTap && press(6.42) && !seq.awaitingSecondTap, "relaxed double tap")
        check(!press(7) && seq.awaitingSecondTap, "single command status")
        seq.cancel()
        check(!seq.awaitingSecondTap, "cancel command status")
        checkProse(cleaner)
        checkSmartCopy(cleaner)
        check(Selection.word("re\u{200B}trieval") == "retrieval", "web zero width space")
        check(Selection.word("fine‑grained") == "fine-grained", "web non-breaking hyphen")
        check(Selection.word("text\u{00a0}book") == nil, "web phrase still rejected")
        checkSelectionCopy()
        check(!ClipboardContent.safeTypes([.string, .fileURL]), "files")
        check(!ClipboardContent.safeTypes([.string, .init("org.nspasteboard.ConcealedType")]), "sensitive")
        check(ClipboardContent.safeTypes([.string, .rtf]), "rich text")
        for type in [NSPasteboard.PasteboardType.tiff, .png, .URL, .rtfd, .init("org.nspasteboard.TransientType")] {
            check(!ClipboardContent.safeTypes([.string, type]), "protected representation \(type)")
        }
        func stays(_ type: NSEvent.EventType, key: UInt16 = 0, inside: Bool = true,
                   sentence: Bool = true, focused: Bool = false) -> Bool {
            DefinitionPanel.handles(type: type, keyCode: key, inside: inside,
                                    interactive: sentence, focused: focused)
        }
        check(stays(.leftMouseDown), "first drag can start in sentence")
        check(stays(.rightMouseDown), "context click in sentence")
        check(stays(.scrollWheel), "scroll over translation")
        check(!stays(.leftMouseDown, inside: false, focused: true), "outside click closes translation")
        check(!stays(.scrollWheel, inside: false), "outside scroll closes translation")
        check(!stays(.leftMouseDown, sentence: false), "word popup stays click-through")
        check(stays(.flagsChanged, focused: true), "panel modifier does not start lookup")
        check(stays(.keyDown, key: 8, inside: false, focused: true), "copy selected translation")
        check(stays(.keyDown, key: 0, focused: true), "select all translation")
        check(!stays(.keyDown, key: 53, focused: true), "Escape closes translation")
        check(!stays(.keyDown, key: 8), "source app retains copy until focus")
        for bounds in [CGRect(x: 0, y: 0, width: 1024, height: 700), CGRect(x: -1200, y: -200, width: 1200, height: 960)] {
            for point in [CGPoint(x: bounds.minX, y: bounds.minY), CGPoint(x: bounds.maxX, y: bounds.maxY)] {
                check(bounds.contains(DefinitionPanel.position(CGSize(width: 330, height: 200), mouse: point, bounds: bounds)), "window clamped")
            }
        }
        print("\(total - failures)/\(total) checks passed")
        if failures != 0 { exit(1) }
    }

    static func checkProse(_ cleaner: PaperCleaner) {
        for (input, expected) in [
            ("Agent systems increasingly use textual skills to encode\n\nreusable task procedures.",
             "Agent systems increasingly use textual skills to encode reusable task procedures."),
            ("We propose an efficient framework for\r\nlong document understanding.",
             "We propose an efficient framework for long document understanding."),
            ("This approach reduces context over-\nhead and improves retrieval.",
             "This approach reduces context overhead and improves retrieval."),
            ("The method computes a fine-\ngrained relevance score.",
             "The method computes a fine-grained relevance score."),
            ("retriev-\nal", "retrieval"),
            ("这里是一段关于长文档理解以及智能体记忆\n的研究介绍。", "这里是一段关于长文档理解以及智能体记忆的研究介绍。"),
            ("Introduction\nWe propose a new approach to\nlong document understanding.\n\nNext paragraph.",
             "Introduction\nWe propose a new approach to long document understanding.\n\nNext paragraph."),
            ("We evaluate our framework using several\ndatasets in two languages.\nThe results demonstrate that our system\nconsistently outperforms the baseline.",
             "We evaluate our framework using several datasets in two languages.\nThe results demonstrate that our system consistently outperforms the baseline.")
        ] {
            let result = cleaner.cleanCopiedText(input)
            check(result == expected, "prose \\(input.debugDescription) => \\(String(describing: result))")
            check(cleaner.cleanCopiedText(expected) == nil, "do not rewrite clean prose")
        }
        let wrap = "This would otherwise look like wrapped\nprose in two lines"
        for text in [
            "", "\n\n", "  A single  line.  ", "hello\nworld", "你到了吗\n我快到了",
            "Can we meet tomorrow afternoon?\nlet me know.", "A full sentence.\n\nA separate paragraph.",
            "Best regards,\nSiqi", "Alice: " + wrap, "12:00 " + wrap,
            "def test():\n    " + wrap, "const x = 42\n" + wrap, "if (ready) {\n" + wrap + "\n}",
            "print('hello')\n" + wrap, "SELECT name FROM users\n" + wrap,
            "  " + wrap, "// " + wrap, "# " + wrap, "> " + wrap, "• " + wrap,
            "1. " + wrap, "- " + wrap, "a) " + wrap, "1) " + wrap, "一、 " + wrap,
            "Name\tScore\n" + wrap, "Name    Score\nTest    12\n" + wrap,
            "Name,Score\nTest,12\n" + wrap, "| Name | Value |\n" + wrap,
            "https://example.com/\n" + wrap, "<div>\n" + wrap,
            "x = y + z\n" + wrap, "\\begin{align}\n" + wrap, "abc\u{0}" + wrap,
            String(repeating: "x", count: 256001) + "\n" + wrap
        ] {
            check(cleaner.cleanCopiedText(text) == nil, "preserve \\(text.prefix(55).debugDescription)")
        }
    }

    static func checkSmartCopy(_ cleaner: PaperCleaner) {
        let board = TestBoard()
        let queue = DispatchQueue(label: "TapTap.tests")
        let copy = SmartCopy(queue: queue, cleaner: cleaner)
        let prose = "We introduce a new method for\nlong document understanding."
        func write(_ text: String, type: NSPasteboard.PasteboardType = .rtf) {
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(Data([1]), forType: type)
            board.replace(with: [item])
        }
        func run() { RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.08)) }
        func value() -> String? { board.pasteboardItems?.first?.string(forType: .string) }

        copy.watch(board, priorRevision: nil) { true }
        write(prose)
        run()
        check(value() == prose.replacingOccurrences(of: "\n", with: " "), "global smart copy without app metadata")
        check(board.pasteboardItems?.first?.types == [.string], "cleaned result is plain text")
        for (text, type) in [("hello\nworld", NSPasteboard.PasteboardType.rtf),
                             ("- " + prose, .html), (prose, .fileURL), (prose, .png),
                             (prose, .init("org.nspasteboard.ConcealedType"))] {
            let before = board.changeCount
            write(text, type: type)
            copy.watch(board, priorRevision: before) { true }
            run()
            check(board.changeCount == before + 1 && value() == text, "leave original clipboard intact")
        }
        let start = board.changeCount
        write(prose)
        var manual: String?
        copy.watch(board, priorRevision: start, onText: { manual = $0 }) { true }
        run()
        check(manual == prose && value() == prose, "manual lookup bypasses smart cleanup")
        copy.watch(board, priorRevision: start) { false }
        run()
        check(value() == prose, "cancel after switching apps")
        queue.suspend()
        copy.watch(board, priorRevision: start) { true }
        run()
        write("newer clipboard")
        queue.resume()
        run()
        check(value() == "newer clipboard", "slow cleanup never overwrites newer copy")
    }

    static func checkSelectionCopy() {
        func item(_ value: String) -> NSPasteboardItem {
            let item = NSPasteboardItem()
            item.setString(value, forType: .string)
            return item
        }
        let board = TestBoard()
        let first = item("before")
        let rich = Data([1, 2, 3])
        first.setData(rich, forType: .rtf)
        board.replace(with: [first, item("second")])
        guard let copy = (try? SelectionCopy(snapshot: board)) else { check(false, "snapshot"); return }
        check(copy.read(board) == .waiting, "no stale lookup")
        first.setString("mutated", forType: .string)
        board.replace(with: [item("Transformer")])
        check(copy.read(board) == .text("Transformer"), "fresh lookup")
        check(board.pasteboardItems?.count == 2, "multi-item restore")
        check(board.pasteboardItems?.first?.string(forType: .string) == "before", "detached snapshot")
        check(board.pasteboardItems?.first?.data(forType: .rtf) == rich, "rich text restore")
        check((try? SelectionCopy(snapshot: board, limit: 2)) == nil, "oversize snapshot")
        let stale = (try? SelectionCopy(snapshot: board))
        board.replace(with: [item("first")])
        let observed = board.changeCount
        board.replace(with: [item("latest")])
        check(stale?.read(board, observed: observed) == .unavailable && board.pasteboardItems?.first?.string(forType: .string) == "latest", "newer copy wins")
        let multi = try? SelectionCopy(snapshot: board)
        board.changeCount += 3
        board.replace(with: [item("retrieval")])
        check(multi?.read(board, observed: board.changeCount) == .text("retrieval"), "multiple revisions per copy")
        let unicode = NSPasteboardItem()
        unicode.setData("attention".data(using: .utf16)!, forType: .init("public.utf16-external-plain-text"))
        check(ClipboardContent.text(unicode) == "attention", "UTF-16 selection")
        let file = NSPasteboardItem()
        file.setString("file:///tmp/example.pdf", forType: .fileURL)
        board.replace(with: [file])
        let fileSnapshot = try? SelectionCopy(snapshot: board)
        board.replace(with: [item("paper")])
        check(fileSnapshot?.read(board) == .text("paper"), "ordinary Finder clipboard")
        check(board.pasteboardItems?.first?.string(forType: .fileURL) == "file:///tmp/example.pdf", "restore file URL")
        for selection in [[file], [file, file], [NSPasteboardItem()]] {
            if selection.first?.types.isEmpty == true { selection.first?.setData(Data([0, 1]), forType: .png) }
            board.replace(with: [item("before")])
            let snapshot = try? SelectionCopy(snapshot: board)
            board.replace(with: selection)
            check(snapshot?.read(board) == .noText && board.pasteboardItems?.first?.string(forType: .string) == "before",
                  "restore after non-text selection")
        }
        let promise = item("text")
        promise.setString("promise", forType: .init("com.apple.pasteboard.promised-file-url"))
        board.replace(with: [promise])
        check((try? SelectionCopy(snapshot: board)) == nil, "no file promise snapshot")
        let privateItem = item("private")
        privateItem.setString("1", forType: .init("org.nspasteboard.ConcealedType"))
        board.replace(with: [privateItem])
        check((try? SelectionCopy(snapshot: board)) == nil, "no protected snapshot")
        board.pasteboardItems = nil
        check((try? SelectionCopy(snapshot: board)) == nil, "unreadable clipboard")
        board.types = []
        check((try? SelectionCopy(snapshot: board)) != nil, "empty clipboard reports zero types")
        board.replace(with: [])
        let empty = (try? SelectionCopy(snapshot: board))
        board.replace(with: [item("two words")])
        check(empty?.read(board) == .text("two words") && board.pasteboardItems?.isEmpty == true, "restore even for phrases")
        let pending = (try? SelectionCopy(snapshot: board))
        board.replace(with: [])
        check(pending?.read(board) == .waiting, "wait for pasteboard data")
        board.pasteboardItems = [item("Transformer")]
        check(pending?.read(board) == .text("Transformer"), "later data for same revision")
        let blocked = (try? SelectionCopy(snapshot: board))
        board.replace(with: [item("word")])
        board.failWrite = true
        check(blocked?.read(board) == .restoreFailed, "report restore failure")
    }
}
