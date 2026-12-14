import AppKit

// This test needs a WindowServer. It never writes to the general clipboard.
@main
struct PanelChecks {
    @MainActor static func main() throws {
        let _ = NSApplication.shared
        let panel = DefinitionPanel()
        let card = SentenceCard(source: "We retrieve evidence from long documents.")
        let sample = "我们从长文档中检索相关证据。"
        panel.contentView = card
        var results: [String] = []
        func check(_ condition: Bool, _ label: String) {
            results.append((condition ? "PASS " : "FAIL ") + label)
        }
        func render(_ value: String?) {
            panel.setContentSize(card.update(value, maxHeight: 520))
            card.layoutSubtreeIfNeeded()
        }
        render(nil)
        check(panel.canBecomeKey, "panel accepts focus")
        render(sample)
        let field = card.translation
        check(field.isSelectable && !field.isEditable && field.acceptsFirstMouse(for: nil), "selectable on first drag")
        check(panel.makeFirstResponder(field), "text accepts focus")
        let selected = (sample as NSString).range(of: "相关证据")
        field.setSelectedRange(selected)
        let long = String(repeating: sample, count: 60)
        render(long)
        check(field.selectedRange() == selected, "selection survives streamed append")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        check(field.copyText(to: board, selectionOnly: true) && board.string(forType: .string) == "相关证据", "selection copies exactly")
        check(field.copyText(to: board, selectionOnly: false) && board.string(forType: .string) == long, "copy button includes all text")
        field.setSelectedRange(NSRange(location: 0, length: 0))
        check(!field.copyText(to: board, selectionOnly: true) && board.string(forType: .string) == long, "empty selection preserves clipboard")
        check(panel.frame.height <= 520 && field.frame.height > 520, "long translation scrolls")
        if let view = field.enclosingScrollView {
            view.contentView.scroll(to: NSPoint(x: 0, y: 90))
            let y = view.contentView.bounds.minY
            render(long + "下一句。")
            check(y > 0 && abs(view.contentView.bounds.minY - y) < 1, "scroll position survives streamed append")
        } else { check(false, "missing scroll view") }
        if let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "a",
            charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0) {
            check(panel.performKeyEquivalent(with: event) && field.selectedRange().length == field.string.utf16.count,
                  "select all covers translation only")
        } else { check(false, "missing key event") }
        let selectedAll = field.selectedRange()
        render(long + "下一句。还有更多。")
        check(selectedAll == field.selectedRange(), "selection ending at append boundary stays intact")
        var dismissed = false
        panel.onDismiss = { dismissed = true }
        panel.cancelOperation(nil)
        check(dismissed, "cancel callback")
        panel.contentView = nil
        check(!panel.canBecomeKey, "focus disabled after dismissal")
        let report = results.joined(separator: "\n")
        print(report)
        if Bundle.main.bundleURL.pathExtension == "app" {
            let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("panel-results.txt")
            try report.write(to: path, atomically: true, encoding: .utf8)
        }
        if results.contains(where: { $0.hasPrefix("FAIL") }) { exit(1) }
    }
}
