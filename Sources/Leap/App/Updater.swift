import AppKit
import Sparkle

/// Updates Leap through Sparkle: checks the appcast in the background and from the menu.
///
/// Leap is a menu bar agent, and an update window that opens behind the other apps' windows
/// is easy to miss. An update found by a background check is therefore shown at once only
/// when Sparkle would put it in focus; otherwise `onPendingUpdate` announces it (a dot on
/// the menu bar icon, the menu item's title), and the menu item brings the window up.
@MainActor
final class Updater: NSObject, SPUStandardUserDriverDelegate {
    /// Called with the version of an update that waits to be shown, and with nil when it
    /// has been.
    var onPendingUpdate: ((String?) -> Void)?

    private var controller: SPUStandardUpdaterController?

    /// Nil in a local build: Sparkle would replace it with the latest release.
    init?(version: String) {
        guard version != "0.0.0" else { return nil }
        super.init()
        controller = SPUStandardUpdaterController(
            startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
    }

    /// Checks now, or brings an update that waits to be shown into focus.
    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }

    /// False while a check or an installation is under way.
    var canCheckForUpdates: Bool { controller?.updater.canCheckForUpdates ?? false }

    // Sparkle calls its user driver's delegate on the main thread.

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state _: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else { return }
        let version = update.displayVersionString
        MainActor.assumeIsolated { onPendingUpdate?(version) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate _: SUAppcastItem) {
        MainActor.assumeIsolated { onPendingUpdate?(nil) }
    }

    nonisolated func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated { onPendingUpdate?(nil) }
    }
}
