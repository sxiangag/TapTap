import AppKit
import SwiftUI
import ApplicationServices

final class TapTap: NSObject, NSApplicationDelegate {
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = DefinitionPanel()
    private let work = DispatchQueue(label: "TapTap.text", qos: .userInitiated)
    private lazy var monitor = ShortcutMonitor { [weak self] event in self?.handle(event) }
    private let defaults = UserDefaults.standard
    private var translateEnabled: Bool { defaults.bool(forKey: "translate") }
    private var cleanEnabled: Bool { defaults.bool(forKey: "copy") }
    private var trusted = false
    private var dictionary: Lexicon!
    private var smartCopy: SmartCopy!
    private var sequence = TapSequence()
    private var copyRevision: (time: TimeInterval, value: Int)?
    private var lookupTicket = 0
    private var settingsWindow: NSWindow?
    private var translation: Task<Void, Never>?
    private var manualCopyPID: pid_t?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).count > 1 {
            NSApp.terminate(nil)
            return
        }
        defaults.register(defaults: ["translate": true, "copy": true])
        do {
            guard let url = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
            dictionary = try Lexicon(directory: url)
            smartCopy = SmartCopy(queue: work, cleaner: PaperCleaner(known: dictionary.contains))
        } catch {
            let alert = NSAlert()
            alert.messageText = "TapTap 无法打开离线词典"
            alert.informativeText = "请重新构建或解压完整的 TapTap.app。"
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(reset),
            name: NSWorkspace.didActivateApplicationNotification, object: nil)
        panel.onDismiss = { [weak self] in self?.dismiss() }
        installEditMenu()
        refresh()
        if !trusted {
            let alert = NSAlert()
            alert.messageText = "允许 TapTap 使用全局快捷键"
            alert.informativeText = "请在“隐私与安全性 → 辅助功能”中允许 TapTap。\n\n连按两次 ⌘ 会临时复制选中的英文单词或句子，尝试恢复剪贴板后查词。单词离线查询，短语和句子仅在配置后发送至你指定的翻译服务。按 ⌘C 时，智能复制会在所有应用中整理疑似断行的正文。两项功能可分别关闭。"
            alert.addButton(withTitle: "打开系统设置")
            alert.addButton(withTitle: "稍后")
            NSApp.activate(ignoringOtherApps: true)
            if alert.runModal() == .alertFirstButtonReturn { permissions() }
        }
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            if AXIsProcessTrusted() != self.trusted { self.refresh() }
            else { self.monitor.resume() }
        }
    }

    private func refresh() {
        reset()
        monitor.stop()
        trusted = AXIsProcessTrusted()
        let active = translateEnabled || cleanEnabled
        let listening = trusted && active && monitor.start()
        let needsAttention = !trusted || (active && !listening)
        status.button?.image = needsAttention
            ? NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: "TapTap 需要授权")
            : QuoteMark.menuIcon
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        status.button?.toolTip = "TapTap " + version + (needsAttention ? " · 请检查辅助功能权限" : "")
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, _ checked: Bool? = nil, _ shortcut: String = "") {
            let row = menu.addItem(withTitle: title, action: action, keyEquivalent: shortcut)
            row.target = self
            if let checked { row.state = checked ? .on : .off }
        }
        if needsAttention {
            item("检查辅助功能权限…", #selector(permissions))
            menu.addItem(.separator())
        }
        item("划词翻译   ⌘⌘", #selector(toggleTranslation), translateEnabled)
        item("智能复制   ⌘C", #selector(toggleCopy), cleanEnabled)
        menu.addItem(.separator())
        item("设置…", #selector(openSettings), nil, ",")
        item("退出 TapTap", #selector(quit), nil, "q")
        status.menu = menu
    }

    @objc private func permissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleTranslation() { defaults.set(!translateEnabled, forKey: "translate"); refresh() }
    @objc private func toggleCopy() { defaults.set(!cleanEnabled, forKey: "copy"); refresh() }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func reset() {
        dismiss()
        sequence = TapSequence()
        copyRevision = nil
        smartCopy.cancel()
    }

    private func dismiss() {
        translation?.cancel()
        translation = nil
        manualCopyPID = nil
        lookupTicket &+= 1
        if panel.isVisible { panel.orderOut(nil) }
        panel.contentView = nil
    }

    private func handle(_ event: NSEvent) {
        guard settingsWindow?.isKeyWindow != true else { return }
        if event.type == .keyDown,
           event.cgEvent?.getIntegerValueField(.eventSourceUserData) == CopyCommand.tag { return }
        if panel.handles(event) {
            sequence.cancel()
            copyRevision = nil
            return
        }
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift, .function])
        if event.type == .flagsChanged, event.keyCode == 55 || event.keyCode == 54 {
            let down = flags.contains(.command)
            // Some apps finish copying before the global keyDown notification arrives.
            if down && (cleanEnabled || manualCopyPID != nil) && flags == .command {
                copyRevision = (event.timestamp, NSPasteboard.general.changeCount)
            } else { copyRevision = nil }
            if translateEnabled && sequence.command(down: down, at: event.timestamp, alone: flags.subtracting(.command).isEmpty) {
                translate()
            }
            return
        }
        sequence.cancel()
        let manual = manualCopyPID
        dismiss()
        defer { copyRevision = nil }
        guard cleanEnabled || manual != nil, event.type == .keyDown, flags == .command,
              !event.isARepeat, event.charactersIgnoringModifiers?.lowercased() == "c" || event.keyCode == 8,
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let earlier = copyRevision.flatMap { event.timestamp - $0.time < 0.6 ? $0.value : nil }
        let ticket = lookupTicket
        if manual == pid && translateEnabled {
            smartCopy.start(pid: pid, priorRevision: earlier) { [weak self] text in
                guard let self, ticket == self.lookupTicket else { return }
                self.lookup(text, ticket: ticket, mouse: NSEvent.mouseLocation)
            }
        } else if cleanEnabled {
            smartCopy.start(pid: pid, priorRevision: earlier)
        }
    }

    private func lookup(_ text: String, ticket: Int, mouse: CGPoint) {
        work.async {
            let request = Selection.lookup(text, cleaner: PaperCleaner(known: self.dictionary.contains))
            var entry: Entry?
            if case .word(let word) = request { entry = self.dictionary.lookup(word) }
            DispatchQueue.main.async { [entry] in
                guard ticket == self.lookupTicket else { return }
                switch request {
                case .word(let word): self.panel.show(word: word, entry: entry, near: mouse)
                case .sentence(let source): self.translateSentence(source, ticket: ticket, near: mouse)
                case .invalid: self.hint("请选中英文单词、短语或句子。", near: mouse)
                case .tooLong: self.hint("一次最多翻译 \(Selection.sentenceLimit) 个字符，请分段选择。", near: mouse)
                }
            }
        }
    }

    private func translateSentence(_ source: String, ticket: Int, near mouse: CGPoint) {
        func show(_ text: String?) {
            panel.showSentence(source: source, text: text, near: mouse)
        }
        show(nil)
        translation = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { if ticket == self.lookupTicket { self.translation = nil } }
            do {
                guard let provider = try await ProviderStore.shared.load() else {
                    throw TranslationFailure.unconfigured
                }
                try Task.checkCancellation()
                let output = try await SentenceTranslator.shared.translate(source, provider: provider) { text in
                    guard ticket == self.lookupTicket, !Task.isCancelled else { return }
                    show(text)
                }
                if ticket == self.lookupTicket && !Task.isCancelled { show(output) }
            } catch {
                guard ticket == self.lookupTicket, !Task.isCancelled else { return }
                self.hint(TranslationFailure.describe(error), near: mouse)
            }
        }
    }

    // A menu-bar-only application has no default Edit menu for the text fields.
    private func installEditMenu() {
        let main = NSMenu()
        let edit = NSMenu(title: "编辑")
        for (title, action, key) in [("撤销", "undo:", "z"), ("剪切", "cut:", "x"),
                                     ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            edit.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        let appMenu = NSMenu(title: "TapTap")
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(withTitle: "退出 TapTap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for submenu in [appMenu, edit] {
            let item = NSMenuItem()
            item.submenu = submenu
            main.addItem(item)
        }
        NSApp.mainMenu = main
    }

    @objc private func openSettings() {
        reset()
        if settingsWindow?.isVisible != true {
            let view = TranslationSettings { [weak self] in self?.settingsWindow?.close() }
            let host = NSHostingController(rootView: view)
            let window = NSWindow(contentViewController: host)
            window.title = "TapTap 设置"
            window.styleMask = [.titled, .closable]
            let size = host.view.fittingSize
            window.setContentSize(NSSize(width: ceil(size.width), height: ceil(size.height)))
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func hint(_ message: String, near mouse: CGPoint, retry pid: pid_t? = nil) {
        let ticket = lookupTicket
        manualCopyPID = pid
        let retry = pid == nil ? "" : "。按 ⌘C 复制并翻译会替换剪贴板，短语和句子会发至已配置的服务。"
        panel.hint(message + retry, near: mouse)
        DispatchQueue.main.asyncAfter(deadline: .now() + (pid == nil ? 2.5 : 5)) {
            if ticket == self.lookupTicket { self.dismiss() }
        }
    }

    private func translate() {
        dismiss()
        smartCopy.cancel()
        guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return }
        let ticket = lookupTicket
        let mouse = NSEvent.mouseLocation
        let current = { [self] in
            ticket == lookupTicket && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
        }
        work.async {
            let command = CopyCommand.resolve(pid: pid)
            if case .blocked = command { return }
            DispatchQueue.main.async {
                guard current() else { return }
                let board = NSPasteboard.general
                do {
                    let copy = try SelectionCopy(snapshot: board)
                    copy.request(pid: pid, command: command, board: board, current: current) { result in
                        switch result {
                        case .text(let raw): self.lookup(raw, ticket: ticket, mouse: mouse)
                        case .restoreFailed: self.hint("未能恢复原剪贴板。", near: mouse)
                        case .noChange: self.hint("应用未响应复制", near: mouse, retry: pid)
                        case .noText: self.hint("复制结果没有文本。", near: mouse)
                        case .unavailable, .waiting: self.hint("剪贴板已变化或受保护。", near: mouse)
                        }
                    }
                } catch {
                    let reason = (error as? SelectionCopy.BackupError)?.rawValue ?? "无法备份剪贴板"
                    self.hint(reason, near: mouse, retry: pid)
                }
            }
        }
    }
}

extension TapTap: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === settingsWindow {
            settingsWindow?.contentViewController = nil
            settingsWindow = nil
        }
    }
}

let application = NSApplication.shared
let delegate = TapTap()
application.setActivationPolicy(.accessory)
application.delegate = delegate
application.run()
