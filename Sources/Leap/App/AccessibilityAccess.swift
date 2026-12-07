import AppKit

/// Follows whether Leap may use the accessibility API and tap key presses. The user gives
/// the permission in System Settings and can take it back there while Leap runs.
///
/// Nothing here runs all the time. Flipping the switch posts a notification. Removing Leap
/// from the list posts nothing: that is found by a swallowing tap's own check (`EventTap`),
/// or the next time the menu opens. Only while the permission is missing is it asked for
/// once a second, so that a new user need not relaunch.
///
/// `AXIsProcessTrusted` cannot be used: it often keeps its old answer until the permission
/// changes once more, and it stays true after a removal from the list.
@MainActor
final class AccessibilityAccess {
    private(set) var isGranted = EventTap.isAllowed
    /// Called with the new answer when it changes.
    var onChange: ((Bool) -> Void)?

    private var waiting: Timer?
    private var listObserver: NSObjectProtocol?
    private var closeChecks: Task<Void, Never>?

    func start() {
        guard listObserver == nil else { return }
        // Posted a little before the answer changes.
        listObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkClosely() }
        }
        EventTap.onAccessLost = { [weak self] in self?.update() }
        waitWhileMissing()
    }

    private func waitWhileMissing() {
        waiting?.invalidate()
        waiting = nil
        guard !isGranted else { return }
        waiting = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func update() {
        let granted = EventTap.isAllowed
        guard granted != isGranted else { return }
        isGranted = granted
        waitWhileMissing()
        Log.app.notice("accessibility \(granted ? "granted" : "taken back", privacy: .public)")
        onChange?(granted)
    }

    private func checkClosely() {
        closeChecks?.cancel()
        closeChecks = Task { [weak self] in
            for _ in 0..<20 {
                self?.update()
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
            }
        }
    }

    static func openSystemSettings() {
        let pane = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        if let url = URL(string: pane) { NSWorkspace.shared.open(url) }
    }
}
