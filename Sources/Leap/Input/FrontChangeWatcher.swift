import AppKit
import ApplicationServices

/// Calls back when what a mode was started on is no longer what the user looks at: another
/// app or another of the app's windows comes to the front, the desktop changes or the
/// screens do. A running mode lets ⌘-shortcuts through, so without this ⌘Tab and ⌘` leave
/// its labels over the next app or window.
@MainActor
final class FrontChangeWatcher {
    private var observers: [(center: NotificationCenter, token: NSObjectProtocol)] = []
    private var onChange: (@MainActor () -> Void)?
    private var windowObserver: AXObserver?
    private var appElement: AXUIElement?
    /// The window in front when the mode started.
    private var startWindow: AXUIElement?

    /// `app` is the process the mode was started on.
    func start(app: pid_t, _ onChange: @escaping @MainActor () -> Void) {
        stop()
        self.onChange = onChange
        watchFocusedWindow(of: app)
        let workspace = NSWorkspace.shared.notificationCenter
        observe(NSWorkspace.didActivateApplicationNotification, in: workspace) { notification in
            let activated =
                notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            // A mode started right after an app switch can still get that switch's notification.
            return activated?.processIdentifier != app
        } then: {
            onChange()
        }
        observe(NSWorkspace.activeSpaceDidChangeNotification, in: workspace, then: onChange)
        observe(NSApplication.didChangeScreenParametersNotification, in: .default, then: onChange)
    }

    func stop() {
        for observer in observers { observer.center.removeObserver(observer.token) }
        observers = []
        if let windowObserver {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(), AXObserverGetRunLoopSource(windowObserver), .commonModes)
        }
        windowObserver = nil
        appElement = nil
        startWindow = nil
        onChange = nil
    }

    private func watchFocusedWindow(of app: pid_t) {
        guard let onChange else { return }
        // Leap cannot ask itself through the accessibility API from its main thread.
        guard app != getpid() else {
            return observe(NSWindow.didBecomeKeyNotification, in: .default, then: onChange)
        }
        let appElement = AXUIElementCreateApplication(app)
        AXUIElementSetMessagingTimeout(appElement, 0.5)
        var created: AXObserver?
        guard AXObserverCreate(app, focusedWindowCallback, &created) == .success,
            let observer = created
        else { return }
        let result = AXObserverAddNotification(
            observer, appElement, kAXFocusedWindowChangedNotification as CFString,
            Unmanaged.passUnretained(self).toOpaque())
        guard result == .success else {
            Log.modes.info("cannot watch the app's focused window, result \(result.rawValue)")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        windowObserver = observer
        self.appElement = appElement
        startWindow = AX.element(appElement, kAXFocusedWindowAttribute)
    }

    fileprivate func focusedWindowChanged() {
        guard let appElement, let onChange else { return }
        // A mode started right after a window switch can still get that switch's notification.
        if let startWindow, let window = AX.element(appElement, kAXFocusedWindowAttribute),
            CFEqual(window, startWindow)
        {
            return
        }
        onChange()
    }

    private func observe(
        _ name: Notification.Name, in center: NotificationCenter,
        where matches: @escaping @Sendable (Notification) -> Bool = { _ in true },
        then onChange: @escaping @MainActor () -> Void
    ) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { notification in
            guard matches(notification) else { return }
            MainActor.assumeIsolated { onChange() }
        }
        observers.append((center, token))
    }
}

private func focusedWindowCallback(
    _: AXObserver, _: AXUIElement, _: CFString, _ refcon: UnsafeMutableRawPointer?
) {
    guard let refcon else { return }
    let watcher = Unmanaged<FrontChangeWatcher>.fromOpaque(refcon).takeUnretainedValue()
    // The observer's run loop source is on the main run loop.
    MainActor.assumeIsolated { watcher.focusedWindowChanged() }
}
