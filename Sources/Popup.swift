import AppKit
import SwiftUI

struct DefinitionView: View {
    let word: String
    let entry: Entry?
    @Environment(\.colorScheme) private var scheme
    private var accent: Color {
        scheme == .dark ? Color(red: 0.41, green: 0.85, blue: 0.79) : Color(red: 0.0, green: 0.42, blue: 0.38)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .firstTextBaseline) {
                Text(word).font(.system(size: 25, weight: .semibold, design: .serif))
                    .lineLimit(2).minimumScaleFactor(0.72)
                Spacer(minLength: 8)
                Text("TapTap").font(.system(size: 11, weight: .semibold)).foregroundStyle(accent)
            }
            if let result = entry {
                if !result.phonetic.isEmpty || result.word != word.lowercased() {
                    HStack(spacing: 8) {
                        if result.word != word.lowercased() { Text(result.word) }
                        if !result.phonetic.isEmpty { Text("/" + result.phonetic + "/") }
                    }
                    .foregroundStyle(.secondary).font(.system(size: 13)).padding(.top, -6)
                }
                if let term = result.academic {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("论文").font(.system(size: 11, weight: .medium)).foregroundStyle(accent)
                            .padding(.horizontal, 5).padding(.vertical, 3)
                            .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
                        Text(term).font(.system(size: 14, weight: .medium))
                    }
                }
                if !result.lines.isEmpty {
                    Divider()
                    Text(result.lines.prefix(5).joined(separator: "\n"))
                        .font(.system(size: 14)).lineSpacing(4).lineLimit(8)
                }
            } else {
                Text("离线词典里没有找到这个词。").foregroundStyle(.secondary).font(.system(size: 14))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(width: 330, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.10)))
    }
}

final class DefinitionPanel: NSPanel {
    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        animationBehavior = .none
    }

    private var sentence: SentenceCard? { contentView as? SentenceCard }
    override var canBecomeKey: Bool { sentence != nil }
    var onDismiss: (() -> Void)?

    override func cancelOperation(_ sender: Any?) { onDismiss?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let sentence, event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "a": sentence.translation.selectAll(nil); return true
            case "c": sentence.translation.copy(nil); return true
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    func handles(_ event: NSEvent) -> Bool {
        guard isVisible, !ignoresMouseEvents else { return false }
        return Self.handles(type: event.type, keyCode: event.type == .keyDown ? event.keyCode : 0,
                            inside: frame.contains(NSEvent.mouseLocation), interactive: sentence != nil,
                            focused: isKeyWindow)
    }

    static func handles(type: NSEvent.EventType, keyCode: UInt16, inside: Bool,
                        interactive: Bool, focused: Bool) -> Bool {
        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: return interactive && inside
        case .scrollWheel: return inside
        case .keyDown: return interactive && focused && keyCode != 53
        case .flagsChanged: return interactive && focused
        default: return false
        }
    }

    func showSentence(source: String, text: String?, near mouse: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let card = sentence ?? SentenceCard(source: source)
        let initial = sentence == nil
        // Keep the viewport stationary once the reader starts selecting text.
        let frozen = !initial && isKeyWindow
        let size = card.update(text, maxHeight: frozen ? frame.height : min(520, bounds.height))
        if initial {
            contentView = card
            ignoresMouseEvents = false
        }
        if !frozen {
            setFrame(Self.position(size, mouse: mouse, bounds: bounds), display: true)
        }
        if initial { orderFrontRegardless() }
        invalidateShadow()
    }

    override var canBecomeMain: Bool { false }

    static func position(_ size: CGSize, mouse: CGPoint, bounds: CGRect) -> CGRect {
        let x = min(max(bounds.minX, mouse.x - 24), bounds.maxX - size.width)
        let below = mouse.y - size.height - 18
        let y = below < bounds.minY ? mouse.y + 22 : below
        return CGRect(origin: CGPoint(x: x, y: max(bounds.minY, min(y, bounds.maxY - size.height))), size: size)
    }

    func show(word: String, entry: Entry?, near mouse: CGPoint) {
        present(DefinitionView(word: word, entry: entry), near: mouse)
    }

    func hint(_ message: String, near mouse: CGPoint) {
        present(Text(message).font(.system(size: 14)).frame(width: 260, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true).padding(14)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 12)), near: mouse)
    }

    func present<V: View>(_ view: V, near mouse: CGPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let hosting = NSHostingView(rootView: view)

        let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        var size = hosting.fittingSize
        let maxHeight = min(bounds.height, 520)
        ignoresMouseEvents = size.height <= maxHeight
        if ignoresMouseEvents {
            contentView = hosting
        } else {
            hosting.frame.size = size
            size.height = maxHeight
            let scroll = contentView as? NSScrollView ?? NSScrollView(frame: NSRect(origin: .zero, size: size))
            let offset = scroll.documentVisibleRect.minY
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.scrollerStyle = .overlay
            scroll.documentView = hosting
            if contentView !== scroll { contentView = scroll }
            let limit = hosting.frame.height - maxHeight
            hosting.scroll(NSPoint(x: 0, y: hosting.isFlipped ? min(offset, limit) : limit))
        }
        let frame = Self.position(size, mouse: mouse, bounds: bounds)
        setFrame(frame, display: true)
        orderFrontRegardless()
        invalidateShadow()
    }
}
