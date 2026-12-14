import AppKit

struct SelectionCopy {
    private let previous: [NSPasteboardItem]
    private let initial: Int

    enum BackupError: String, Error {
        case access = "剪贴板无法读取"
        case sensitive = "剪贴板受保护"
        case unsupported = "剪贴板格式无法保留"
        case oversized = "剪贴板内容过大"
        case changed = "剪贴板正在变化"
    }

    // Read all restorable representations before asking the app to copy.
    init(snapshot board: Clipboard, limit: Int = 64 * 1024 * 1024) throws {
        initial = board.changeCount
        if #available(macOS 15.4, *), let system = board as? NSPasteboard,
           system.accessBehavior == .alwaysDeny { throw BackupError.access }
        let items: [NSPasteboardItem]
        if let available = board.pasteboardItems {
            items = available
        } else if board.types?.isEmpty == true {
            items = []
        } else {
            throw BackupError.access
        }
        if items.contains(where: { ClipboardContent.confidential($0.types) }) { throw BackupError.sensitive }
        var remaining = limit
        var snapshot: [NSPasteboardItem] = []
        for item in items {
            let saved = NSPasteboardItem()
            let file = item.types.contains(.fileURL)
            for type in item.types {
                // File promises need their original provider, unlike regular Finder URLs.
                if type.rawValue.lowercased().contains("filepromise") ||
                    type.rawValue.contains("promised-file") { throw BackupError.unsupported }
                guard let data = item.data(forType: type) else {
                    // Some apps advertise optional formats without supplying any bytes.
                    if type == .string || type == .fileURL || type == .rtf || type == .html ||
                        type == .pdf || type == .tiff || type == .png { throw BackupError.unsupported }
                    continue
                }
                guard data.count <= remaining else { throw BackupError.oversized }
                guard saved.setData(data, forType: type) else { throw BackupError.unsupported }
                remaining -= data.count
            }
            guard !saved.types.isEmpty, !file || saved.types.contains(.fileURL),
                  saved.types.count == item.types.count || saved.types.contains(.string) || file
            else { throw BackupError.unsupported }
            snapshot.append(saved)
        }
        guard board.changeCount == initial else { throw BackupError.changed }
        previous = snapshot
    }

    enum Outcome: Equatable {
        case waiting, text(String), unavailable, restoreFailed, noChange, noText
    }

    func read(_ board: Clipboard, observed: Int? = nil) -> Outcome {
        let revision = board.changeCount
        if revision == initial { return .waiting }
        // One copy may publish several formats and skip revision numbers. Recheck
        // the actual revision seen by the poller, including after lazy data loads.
        guard revision == (observed ?? revision) else { return .unavailable }
        guard let items = board.pasteboardItems, !items.isEmpty else { return .waiting }
        guard !items.contains(where: { ClipboardContent.confidential($0.types) }) else { return .unavailable }
        // A global Copy may return files, images or several objects. Restore the
        // old clipboard even when the selected content cannot be translated.
        var text: String?
        if items.count == 1, let item = items.first, !item.types.contains(.fileURL) {
            if item.types.isEmpty { return .waiting }
            text = ClipboardContent.text(item)
            if text == nil && item.types.contains(.string) { return .waiting }
        }
        guard board.changeCount == revision else { return .unavailable }
        guard board.replace(with: previous) else { return .restoreFailed }
        return text.map(Outcome.text) ?? .noText
    }

    func request(pid: pid_t, command: CopyCommand, board: NSPasteboard,
                 current: @escaping () -> Bool, finish: @escaping (Outcome) -> Void) {
        guard current(), board.changeCount == initial else { finish(.unavailable); return }
        if case .blocked = command { return }
        let pressed = command.pressMenu()
        var sentKey = false
        let start = ProcessInfo.processInfo.systemUptime
        var observed: Int?
        func poll() {
            guard current() else {
                // Closing a popup must not abandon an already observed temporary copy.
                if let observed, observed == board.changeCount { _ = read(board, observed: observed) }
                return
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - start
            let revision = board.changeCount
            if elapsed >= 0.85 { finish(revision == initial ? .noChange : .noText); return }
            if revision == initial {
                if !sentKey && (!pressed || elapsed > 0.22) {
                    sentKey = true
                    CopyCommand.sendShortcut(pid: pid)
                }
            } else if let observed {
                let result = read(board, observed: observed)
                if result != .waiting { finish(result); return }
            } else {
                observed = revision
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(12), execute: poll)
        }
        poll()
    }
}
