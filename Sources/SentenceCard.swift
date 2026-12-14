import AppKit

/// A nonactivating panel should allow selection on the very first drag.
final class TranslationText: NSTextView {
    @discardableResult
    func copyText(to board: NSPasteboard, selectionOnly: Bool) -> Bool {
        let range = selectedRange()
        let text = selectionOnly ? (string as NSString).substring(with: range) : string
        guard !text.isEmpty else { return false }
        board.clearContents()
        return board.setString(text, forType: .string)
    }

    override func copy(_ sender: Any?) {
        copyText(to: .general, selectionOnly: true)
    }

    override var needsPanelToBecomeKey: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }
}

final class SentenceCard: NSView {
    override var isFlipped: Bool { true }
    let translation = TranslationText(frame: .zero)
    private let scroll = NSScrollView()
    private let title = NSTextField(labelWithString: "英语 → 简体中文")
    private let copyButton = NSButton(title: "复制译文", target: nil, action: nil)
    private let progress = NSTextField(labelWithString: "正在翻译…")
    private let divider = NSBox()
    private let original: NSTextField
    private let width: CGFloat = 420
    private let inset: CGFloat = 18
    private let attributes: [NSAttributedString.Key: Any]
    private var feedback: DispatchWorkItem?

    init(source: String) {
        original = NSTextField(wrappingLabelWithString: source)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        attributes = [.font: NSFont.systemFont(ofSize: 16), .foregroundColor: NSColor.labelColor,
                      .paragraphStyle: paragraph]
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 140))
        wantsLayer = true
        layer?.cornerRadius = 16
        layer?.borderWidth = 1
        viewDidChangeEffectiveAppearance()
        title.font = .systemFont(ofSize: 12, weight: .medium)
        title.textColor = .systemTeal
        copyButton.isBordered = false
        copyButton.font = .systemFont(ofSize: 12, weight: .medium)
        copyButton.contentTintColor = .systemTeal
        copyButton.target = self
        copyButton.action = #selector(copyAll)
        copyButton.toolTip = "复制全部译文"
        progress.font = .systemFont(ofSize: 14)
        progress.textColor = .secondaryLabelColor
        original.font = .systemFont(ofSize: 13)
        original.textColor = .secondaryLabelColor
        original.maximumNumberOfLines = 3
        original.cell?.truncatesLastVisibleLine = true
        divider.boxType = .separator

        translation.isEditable = false
        translation.isSelectable = true
        translation.isRichText = false
        translation.drawsBackground = false
        translation.textContainerInset = .zero
        translation.textContainer?.lineFragmentPadding = 0
        translation.isHorizontallyResizable = false
        translation.isVerticallyResizable = true
        translation.maxSize = NSSize(width: width, height: .greatestFiniteMagnitude)
        translation.textContainer?.widthTracksTextView = true
        translation.textContainer?.heightTracksTextView = false
        translation.textContainer?.containerSize = NSSize(width: width - 2 * inset, height: .greatestFiniteMagnitude)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = translation
        for view in [title, copyButton, progress, scroll, divider, original] as [NSView] { addSubview(view) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }

    @objc private func copyAll() {
        guard translation.copyText(to: .general, selectionOnly: false) else { return }
        copyButton.title = "已复制"
        feedback?.cancel()
        let reset = DispatchWorkItem { [weak self] in self?.copyButton.title = "复制译文" }
        feedback = reset
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: reset)
    }

    /// Update only the appended part. Keep AppKit's selection in UTF-16 offsets.
    private func render(_ text: String) {
        guard let storage = translation.textStorage, text != storage.string else { return }
        let selected = translation.selectedRange()
        let prefix = (storage.string as NSString).commonPrefix(with: text, options: .literal).utf16.count
        let suffix = (text as NSString).substring(from: prefix)
        storage.replaceCharacters(in: NSRange(location: prefix, length: storage.length - prefix),
                                  with: NSAttributedString(string: suffix, attributes: attributes))
        if selected.length > 0, NSMaxRange(selected) <= prefix, translation.selectedRange() != selected {
            translation.setSelectedRange(selected)
        }
    }

    @discardableResult
    func update(_ text: String?, maxHeight: CGFloat) -> NSSize {
        let bodyWidth = width - 2 * inset
        let offset = scroll.contentView.bounds.origin
        title.frame = NSRect(x: inset, y: 14, width: 210, height: 18)
        copyButton.frame = NSRect(x: width - inset - 66, y: 10, width: 66, height: 24)
        copyButton.isHidden = text == nil
        progress.isHidden = text != nil
        scroll.isHidden = text == nil
        let sourceHeight = ceil(original.cell?.cellSize(forBounds:
            NSRect(x: 0, y: 0, width: bodyWidth, height: 60)).height ?? 18)
        let available = max(22, maxHeight - 42 - 24 - sourceHeight - 16)
        var height: CGFloat = 22
        if let text, let manager = translation.layoutManager, let container = translation.textContainer {
            translation.setFrameSize(NSSize(width: bodyWidth, height: max(22, translation.frame.height)))
            render(text)
            manager.ensureLayout(for: container)
            let total = max(22, ceil(manager.usedRect(for: container).height) + 2)
            height = min(available, total)
            scroll.frame = NSRect(x: inset, y: 42, width: bodyWidth, height: height)
            translation.setFrameSize(NSSize(width: bodyWidth, height: total))
            scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset.y, total - height)))
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        progress.frame = NSRect(x: inset, y: 42, width: bodyWidth, height: 22)
        divider.frame = NSRect(x: inset, y: 42 + height + 11, width: bodyWidth, height: 1)
        original.frame = NSRect(x: inset, y: 42 + height + 24, width: bodyWidth, height: sourceHeight)
        return NSSize(width: width, height: original.frame.maxY + 16)
    }
}
