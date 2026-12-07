import Testing

@testable import LeapCore

struct HotKeyResponseTests {
    let scroll = HotKeySpec("shift+cmd+j")!
    let missionControl = HotKeySpec("ctrl+up")!

    func response(to press: HotKeySpec, isRepeat: Bool = false) -> HotKeyResponse {
        HotKeyResponse(
            to: press, isRepeat: isRepeat,
            bindings: [(scroll, swallows: true), (missionControl, swallows: false)])
    }

    @Test func aRegisteredShortcutRunsItsActionAndIsSwallowed() {
        #expect(response(to: scroll) == HotKeyResponse(actions: [0], swallow: true))
    }

    /// Holding the shortcut makes macOS repeat it; the app in front must not get the repeats.
    @Test func aHeldShortcutIsSwallowedWithoutRunningItsActionAgain() {
        #expect(response(to: scroll, isRepeat: true) == HotKeyResponse(actions: [], swallow: true))
    }

    @Test func anObservedShortcutRunsItsActionAndGoesOnToItsOwner() {
        #expect(response(to: missionControl) == HotKeyResponse(actions: [1], swallow: false))
        #expect(
            response(to: missionControl, isRepeat: true)
                == HotKeyResponse(actions: [], swallow: false))
    }

    @Test func otherKeysPassThrough() {
        let passed = HotKeyResponse(actions: [], swallow: false)
        #expect(response(to: HotKeySpec("cmd+j")!) == passed)
        #expect(response(to: HotKeySpec("ctrl+shift+cmd+j")!) == passed)
        #expect(response(to: HotKeySpec("shift+cmd+k")!) == passed)
    }
}
