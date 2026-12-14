import AppKit

/// A bounded read after a real ⌘C. No background clipboard watcher.
final class SmartCopy {
    private let queue: DispatchQueue
    private let cleaner: PaperCleaner
    private var ticket = 0

    init(queue: DispatchQueue, cleaner: PaperCleaner) {
        self.queue = queue
        self.cleaner = cleaner
    }

    func cancel() { ticket &+= 1 }

    func start(pid: pid_t, priorRevision: Int?, onText: ((String) -> Void)? = nil) {
        watch(NSPasteboard.general, priorRevision: priorRevision, onText: onText) {
            NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }
    }

    // A manual lookup consumes the real copy without also cleaning it.
    func watch(_ board: Clipboard, priorRevision: Int?, onText: ((String) -> Void)? = nil,
               active: @escaping () -> Bool) {
        cancel()
        let token = ticket
        let initial = priorRevision ?? board.changeCount
        let deadline = ProcessInfo.processInfo.systemUptime + 0.65
        var observed: Int?
        func current() -> Bool {
            self.ticket == token && active()
        }
        func poll() {
            guard current(), ProcessInfo.processInfo.systemUptime < deadline else { return }
            let revision = board.changeCount
            if let observed, revision != observed { return }
            if revision != initial { observed = revision }
            guard let observed, let items = board.pasteboardItems, !items.isEmpty else {
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(12), execute: poll)
                return
            }
            guard items.count == 1, let item = items.first, !ClipboardContent.protectedTypes(item.types) else { return }
            if let onText {
                if let text = ClipboardContent.text(item), board.changeCount == observed { onText(text) }
                return
            }
            guard ClipboardContent.safeTypes(item.types), let text = item.string(forType: .string),
                  board.changeCount == observed else { return }
            self.queue.async {
                guard let output = self.cleaner.cleanCopiedText(text) else { return }
                DispatchQueue.main.async {
                    guard current(), board.changeCount == observed else { return }
                    let replacement = NSPasteboardItem()
                    if replacement.setString(output, forType: .string) {
                        _ = board.replace(with: [replacement])
                    }
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(12), execute: poll)
    }
}
