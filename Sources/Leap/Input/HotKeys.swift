import Carbon.HIToolbox
import CoreGraphics
import LeapCore

/// Global shortcuts.
///
/// A listening `CGEventTap` runs the actions: Carbon's `RegisterEventHotKey` is not
/// delivered while Mission Control is open, and other apps' shortcuts can only be observed
/// this way. A listening tap cannot keep a key from the app in front, so Leap's own
/// shortcuts are registered with Carbon as well, for that alone: macOS then takes the key
/// and its repeats, and the tap still sees it. A tap that swallows would do both, but must
/// not sit there all day (see `EventTap`).
@MainActor
final class HotKeys {
    static let shared = HotKeys()

    private struct Binding {
        let spec: HotKeySpec
        /// Registered shortcuts are kept from the app in front; observed ones go on to
        /// their owner.
        let swallows: Bool
        let action: () -> Void
    }

    private var bindings: [Binding] = []
    private var tap: EventTap?
    private var recorderTap: EventTap?
    private var carbonHotKeys: [EventHotKeyRef] = []

    /// Receives a key press while Settings records a shortcut.
    typealias Recorder = (_ keyCode: Int64, _ flags: CGEventFlags, _ isKeyDown: Bool) -> Void

    /// While set, key presses go here instead of starting anything, and are swallowed.
    /// A swallowing tap sees them before other apps' global shortcuts, so a shortcut
    /// another app also uses can still be recorded, and one macOS reserves can be recognized.
    var recorder: Recorder? {
        didSet {
            recorderTap?.stop()
            recorderTap = nil
            guard recorder != nil else { return }
            recorderTap = EventTap(
                events: [.keyDown, .flagsChanged], swallows: true, callback: recorderCallback,
                userInfo: Unmanaged.passUnretained(self).toOpaque())
        }
    }

    func register(_ spec: HotKeySpec, action: @escaping () -> Void) {
        bindings.append(Binding(spec: spec, swallows: true, action: action))
        Log.app.info("registered hot key \(String(describing: spec), privacy: .public)")
        keepFromFrontApp(spec)
        startTapIfNeeded()
    }

    /// Runs `action` when another app's or the system's shortcut is pressed, and lets the key
    /// through to its owner.
    func observe(_ spec: HotKeySpec, action: @escaping () -> Void) {
        bindings.append(Binding(spec: spec, swallows: false, action: action))
        Log.app.info("observing shortcut \(String(describing: spec), privacy: .public)")
        startTapIfNeeded()
    }

    func unregisterAll() {
        bindings.removeAll()
        for hotKey in carbonHotKeys { UnregisterEventHotKey(hotKey) }
        carbonHotKeys.removeAll()
    }

    /// For when the permission is gone: the taps are dead then. The listening one comes
    /// back with the next registered shortcut.
    func stopTaps() {
        tap?.stop()
        tap = nil
        recorder = nil
    }

    /// True when `press` is one of the registered shortcuts. Modes let these through their
    /// own key capture so the shortcut can also toggle a running mode off.
    func matches(_ press: KeyPress) -> Bool {
        recorder == nil
            && response(keyCode: press.keyCode, flags: press.flags, isRepeat: false).swallow
    }

    fileprivate func handle(keyCode: Int64, flags: CGEventFlags, isRepeat: Bool) {
        guard recorder == nil else { return }
        let response = response(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
        for binding in response.actions.map({ bindings[$0] }) {
            Log.app.info("hot key \(String(describing: binding.spec), privacy: .public) pressed")
            // Later, not in the tap's callback: starting a mode reads the frontmost app's
            // whole accessibility tree.
            Task { binding.action() }
        }
    }

    private func response(keyCode: Int64, flags: CGEventFlags, isRepeat: Bool) -> HotKeyResponse {
        HotKeyResponse(
            to: HotKeySpec(
                keyCode: UInt32(truncatingIfNeeded: keyCode), modifiers: HotKeySpec.Modifiers(flags)
            ),
            isRepeat: isRepeat, bindings: bindings.map { ($0.spec, $0.swallows) })
    }

    fileprivate func record(keyCode: Int64, flags: CGEventFlags, isKeyDown: Bool, isRepeat: Bool) {
        if !isRepeat { recorder?(keyCode, flags, isKeyDown) }
    }

    fileprivate func reenable(recording: Bool) {
        (recording ? recorderTap : tap)?.reenable()
    }

    private func startTapIfNeeded() {
        // Asked first: without the permission, creating a listening tap makes macOS ask
        // the user for Input Monitoring, which Leap does not need.
        guard tap == nil, EventTap.isAllowed else { return }
        tap = EventTap(
            events: [.keyDown], swallows: false, callback: hotKeyCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
        if tap == nil { Log.app.error("could not create the hot key event tap") }
    }

    /// No handler is installed for the hot key event: macOS takes the key either way.
    private func keepFromFrontApp(_ spec: HotKeySpec) {
        var modifiers = 0
        if spec.modifiers.contains(.command) { modifiers |= cmdKey }
        if spec.modifiers.contains(.option) { modifiers |= optionKey }
        if spec.modifiers.contains(.control) { modifiers |= controlKey }
        if spec.modifiers.contains(.shift) { modifiers |= shiftKey }
        var hotKey: EventHotKeyRef?
        let id = EventHotKeyID(signature: 0x4C45_4150, id: UInt32(carbonHotKeys.count))
        let status = RegisterEventHotKey(
            spec.keyCode, UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKey)
        if let hotKey {
            carbonHotKeys.append(hotKey)
        } else {
            // Another app has it: the shortcut still starts the mode, and that app gets it too.
            Log.app.error(
                "could not register \(String(describing: spec), privacy: .public): \(status)")
        }
    }
}

private func hotKeyCallback(
    _: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let hotKeys = Unmanaged<HotKeys>.fromOpaque(userInfo).takeUnretainedValue()
    // The tap's run loop source is on the main run loop, so the main actor is current.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { hotKeys.reenable(recording: false) }
    } else if type == .keyDown {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        MainActor.assumeIsolated {
            hotKeys.handle(keyCode: keyCode, flags: flags, isRepeat: isRepeat)
        }
    }
    return Unmanaged.passUnretained(event)
}

private func recorderCallback(
    _: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let hotKeys = Unmanaged<HotKeys>.fromOpaque(userInfo).takeUnretainedValue()
    // The tap's run loop source is on the main run loop, so the main actor is current.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { hotKeys.reenable(recording: true) }
        return Unmanaged.passUnretained(event)
    }
    guard type == .keyDown || type == .flagsChanged else { return Unmanaged.passUnretained(event) }
    let keyCode = type == .keyDown ? event.getIntegerValueField(.keyboardEventKeycode) : 0
    let flags = event.flags
    let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
    MainActor.assumeIsolated {
        hotKeys.record(
            keyCode: keyCode, flags: flags, isKeyDown: type == .keyDown, isRepeat: isRepeat)
    }
    return type == .keyDown ? nil : Unmanaged.passUnretained(event)
}
