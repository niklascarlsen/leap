import CoreGraphics
import Testing

@testable import LeapCore

struct ScrollKeysTests {
    /// Key codes of an ANSI keyboard.
    let j: Int64 = 38
    let k: Int64 = 40
    let g: Int64 = 5

    func press(
        _ keyCode: Int64, _ character: Character, isDown: Bool = true, isRepeat: Bool = false,
        shift: Bool = false, command: Bool = false
    ) -> ScrollKeys.Press {
        ScrollKeys.Press(
            keyCode: keyCode, key: .character(character), isDown: isDown, isRepeat: isRepeat,
            shift: shift, command: command)
    }

    @Test func aScrollKeyScrollsWhileItIsHeld() {
        var keys = ScrollKeys()
        #expect(keys.handle(press(j, "j"), at: 0) == .init(command: .scroll, swallow: true))
        #expect(keys.direction == CGVector(dx: 0, dy: -1))
        #expect(keys.handle(press(j, "j", isRepeat: true), at: 0.5).command == nil)
        #expect(keys.isScrolling)
        #expect(keys.handle(press(j, "j", isDown: false), at: 1).swallow)
        #expect(!keys.isScrolling)
    }

    @Test func oppositeKeysCancelOut() {
        var keys = ScrollKeys()
        _ = keys.handle(press(j, "j"), at: 0)
        _ = keys.handle(press(k, "k"), at: 0)
        #expect(keys.direction == .zero)
        _ = keys.handle(press(j, "j", isDown: false), at: 0)
        #expect(keys.direction == CGVector(dx: 0, dy: 1))
    }

    /// ⌘ pressed while `j` is held (on the way to ⌘Tab, say): the release still ends the
    /// scrolling, and is kept from the app like the press was.
    @Test func releasingAScrollKeyWithCommandDownStopsScrolling() {
        var keys = ScrollKeys()
        _ = keys.handle(press(j, "j"), at: 0)
        let released = keys.handle(press(j, "j", isDown: false, command: true), at: 1)
        #expect(!keys.isScrolling)
        #expect(released.swallow)
    }

    /// With ⌥ down the layout gives the key another character (`√` for `j` on a Swedish
    /// keyboard); it is still the same key that was released.
    @Test func releasingAScrollKeyThatNowTypesAnotherCharacterStopsScrolling() {
        var keys = ScrollKeys()
        _ = keys.handle(press(j, "j"), at: 0)
        _ = keys.handle(press(j, "√", isDown: false), at: 1)
        #expect(!keys.isScrolling)
    }

    @Test func commandShortcutsPassThrough() {
        var keys = ScrollKeys()
        let down = keys.handle(press(j, "j", command: true), at: 0)
        #expect(down == .init(command: nil, swallow: false))
        #expect(!keys.isScrolling)
        #expect(!keys.handle(press(j, "j", isDown: false, command: true), at: 0).swallow)
    }

    @Test func shiftScrollsFaster() {
        var keys = ScrollKeys()
        _ = keys.handle(press(j, "j", shift: true), at: 0)
        #expect(keys.isFast)
        _ = keys.handle(press(j, "j", isRepeat: true), at: 0.1)
        #expect(!keys.isFast)
    }

    @Test func twoQuickGsJumpToTheTop() {
        var keys = ScrollKeys()
        #expect(keys.handle(press(g, "g"), at: 10).command == nil)
        #expect(keys.handle(press(g, "g"), at: 10.3).command == .jump(toTop: true))
        // The pair is used up: a third `g` starts over.
        #expect(keys.handle(press(g, "g"), at: 10.4).command == nil)
    }

    @Test func twoSlowGsDoNotJump() {
        var keys = ScrollKeys()
        _ = keys.handle(press(g, "g"), at: 10)
        #expect(keys.handle(press(g, "g"), at: 11).command == nil)
    }

    @Test func anotherKeyBetweenTwoGsBreaksThePair() {
        var keys = ScrollKeys()
        _ = keys.handle(press(g, "g"), at: 10)
        _ = keys.handle(press(2, "d"), at: 10.1)
        #expect(keys.handle(press(g, "g"), at: 10.2).command == nil)
    }

    @Test func theOtherKeys() {
        var keys = ScrollKeys()
        func command(_ press: ScrollKeys.Press) -> ScrollKeys.Command? {
            keys.handle(press, at: 0).command
        }
        #expect(command(press(g, "g", shift: true)) == .jump(toTop: false))
        #expect(command(press(2, "d")) == .halfPage(down: true))
        #expect(command(press(32, "u")) == .halfPage(down: false))
        #expect(command(press(18, "1")) == .select(0))
        #expect(command(press(25, "9")) == .select(8))
        #expect(command(press(29, "0")) == nil)
        #expect(command(.init(keyCode: 53, key: .escape)) == .end)
        #expect(command(.init(keyCode: 48, key: .tab)) == .selectNext)
        #expect(command(.init(keyCode: 48, key: .tab, shift: true)) == .selectPrevious)
        #expect(keys.handle(.init(keyCode: 36, key: .other), at: 0) == .init(swallow: true))
    }
}
