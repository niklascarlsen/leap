import CoreGraphics
import Foundation

/// A `CGEventTap` that sees keyboard events before any app, on the main run loop, so its
/// callback runs on the main actor.
///
/// A tap that swallows (its callback returns nil for an event) holds up all input, mouse
/// included, once Leap loses Accessibility permission: macOS stops calling it but leaves
/// it in the chain, without a warning. So such a tap lives only while it is needed (a mode,
/// recording a shortcut) and checks the permission ten times a second meanwhile. A
/// listening tap just goes quiet, and can stay.
@MainActor
final class EventTap {
    /// Called when a swallowing tap found the permission gone and turned itself off.
    static var onAccessLost: (() -> Void)?

    private let tap: CFMachPort
    private let source: CFRunLoopSource
    private var accessCheck: Timer?

    /// Nil without Accessibility permission.
    init?(
        events: [CGEventType], swallows: Bool, callback: CGEventTapCallBack,
        userInfo: UnsafeMutableRawPointer
    ) {
        let mask = events.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap,
                options: swallows ? .defaultTap : .listenOnly,
                eventsOfInterest: mask, callback: callback, userInfo: userInfo
            )
        else { return nil }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        guard swallows else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkAccess() }
        }
        RunLoop.main.add(timer, forMode: .common)
        accessCheck = timer
    }

    private func checkAccess() {
        guard !Self.isAllowed else { return }
        CGEvent.tapEnable(tap: tap, enable: false)
        accessCheck?.invalidate()
        accessCheck = nil
        Self.onAccessLost?()
    }

    /// Whether macOS lets Leap tap key presses right now, found out by creating a tap like
    /// the real ones: a listening tap, or one for no events, is allowed without the permission.
    static var isAllowed: Bool {
        let callback: CGEventTapCallBack = { _, _, event, _ in Unmanaged.passUnretained(event) }
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap,
                eventsOfInterest: CGEventMask(1) << CGEventType.keyDown.rawValue,
                callback: callback, userInfo: nil)
        else { return false }
        CFMachPortInvalidate(tap)
        return true
    }

    /// macOS turns a tap off when its callback is too slow; this turns it back on. It also
    /// turns off, after 3 s, a tap it no longer calls because the permission is gone; that
    /// one must stay off, or all input waits behind it again.
    func reenable() {
        guard Self.isAllowed else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    func stop() {
        accessCheck?.invalidate()
        accessCheck = nil
        CGEvent.tapEnable(tap: tap, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        // Only disabled, the tap stays registered with the system.
        CFMachPortInvalidate(tap)
    }
}
