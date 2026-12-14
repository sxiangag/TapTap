import AppKit

/// Observe shortcuts without intercepting or changing the application's events.
final class ShortcutMonitor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var fallback: Any?
    private let handler: (NSEvent) -> Void
    private static let types: [CGEventType] = [.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown,
                                               .otherMouseDown, .scrollWheel]

    init(_ handler: @escaping (NSEvent) -> Void) {
        self.handler = handler
    }

    func start() -> Bool {
        stop()
        let mask = Self.types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, context in
            if let context {
                let monitor = Unmanaged<ShortcutMonitor>.fromOpaque(context).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    monitor.resume()
                } else if let input = NSEvent(cgEvent: event) {
                    monitor.handler(input)
                }
            }
            return Unmanaged.passUnretained(event)
        }
        if let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                        options: .listenOnly, eventsOfInterest: mask,
                                        callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()),
           let loopSource = CFMachPortCreateRunLoopSource(nil, port, 0) {
            tap = port
            source = loopSource
            CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            if CGEvent.tapIsEnabled(tap: port) { return true }
            stop()
        }
        fallback = NSEvent.addGlobalMonitorForEvents(matching: NSEvent.EventTypeMask(rawValue: mask),
                                                      handler: handler)
        return fallback != nil
    }

    func resume() {
        if let tap, !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        if let fallback { NSEvent.removeMonitor(fallback) }
        source = nil
        tap = nil
        fallback = nil
    }

    deinit { stop() }
}
