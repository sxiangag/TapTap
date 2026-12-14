import AppKit
import Carbon.HIToolbox

/// AX is used for command routing and password protection only. Text always
/// comes from the clipboard, regardless of the foreground application.
enum CopyCommand {
    case blocked, menu(AXUIElement), shortcut
    static let tag: Int64 = 0x546170546170

    static func resolve(pid: pid_t) -> CopyCommand {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        if IsSecureEventInputEnabled() ||
            app.child(kAXFocusedUIElementAttribute)?.attribute(kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole {
            return .blocked
        }
        guard let bar = app.child(kAXMenuBarAttribute) else { return .shortcut }
        for heading in bar.children {
            let title = (heading.attribute(kAXTitleAttribute) as? String ?? "").lowercased()
            guard ["edit", "编辑", "編輯"].contains(title), let menu = heading.children.first else { continue }
            for item in menu.children {
                let id = item.attribute(kAXIdentifierAttribute) as? String
                let label = (item.attribute(kAXTitleAttribute) as? String ?? "").lowercased()
                if id == "copy:" || ["copy", "复制", "拷贝", "拷貝", "複製"].contains(label) {
                    AXUIElementSetMessagingTimeout(item, 0.15)
                    return .menu(item)
                }
            }
        }
        return .shortcut
    }

    func pressMenu() -> Bool {
        guard case .menu(let item) = self else { return false }
        return AXUIElementPerformAction(item, kAXPressAction as CFString) == .success
    }

    static func sendShortcut(pid: pid_t) {
        guard !IsSecureEventInputEnabled(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else { return }
        for event in [down, up] {
            event.flags = .maskCommand
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            event.postToPid(pid)
        }
    }
}

private extension AXUIElement {
    func attribute(_ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &result) == .success else { return nil }
        return result
    }

    func child(_ name: String) -> AXUIElement? {
        guard let value = attribute(name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    var children: [AXUIElement] { attribute(kAXChildrenAttribute) as? [AXUIElement] ?? [] }
}
