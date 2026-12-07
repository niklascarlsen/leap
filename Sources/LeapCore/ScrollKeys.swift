import CoreGraphics
import Foundation

/// What the keys typed in scroll mode mean, and which scroll keys are held down.
public struct ScrollKeys: Sendable {
    public enum Key: Equatable, Sendable {
        case escape
        case tab
        /// The character the keyboard layout gives the key, lowercased.
        case character(Character)
        case other
    }

    public struct Press: Sendable {
        /// The physical key, which pairs a release with its press.
        public var keyCode: Int64
        public var key: Key
        public var isDown: Bool
        public var isRepeat: Bool
        public var shift: Bool
        public var command: Bool

        public init(
            keyCode: Int64, key: Key, isDown: Bool = true, isRepeat: Bool = false,
            shift: Bool = false, command: Bool = false
        ) {
            self.keyCode = keyCode
            self.key = key
            self.isDown = isDown
            self.isRepeat = isRepeat
            self.shift = shift
            self.command = command
        }
    }

    public enum Command: Equatable, Sendable {
        case end
        case selectNext
        case selectPrevious
        /// The area with this index, counted from 0. There may be fewer areas.
        case select(Int)
        case jump(toTop: Bool)
        case halfPage(down: Bool)
        /// A scroll key went down: scrolling goes on for as long as `isScrolling`.
        case scroll
    }

    public struct Response: Equatable, Sendable {
        public var command: Command?
        /// Whether the key is kept from the app in front.
        public var swallow: Bool
    }

    /// Shift is held: scroll faster.
    public private(set) var isFast = false
    /// The scroll keys held down, by key code, with the character each had when pressed.
    /// A modifier pressed meanwhile changes the character a key reports on its release.
    private var held: [Int64: Character] = [:]
    /// When the first `g` of a `gg` was typed.
    private var pendingG: TimeInterval?

    public init() {}

    public var isScrolling: Bool { !held.isEmpty }

    /// Where the held keys scroll, as scroll wheel deltas: positive `dy` moves the content
    /// down, towards its top.
    public var direction: CGVector {
        var direction = CGVector.zero
        let held = Set(held.values)
        if held.contains("j") { direction.dy -= 1 }
        if held.contains("k") { direction.dy += 1 }
        if held.contains("h") { direction.dx += 1 }
        if held.contains("l") { direction.dx -= 1 }
        return direction
    }

    /// `time` is when the key was pressed, in seconds on any clock.
    public mutating func handle(_ press: Press, at time: TimeInterval) -> Response {
        if !press.command { isFast = press.shift }
        guard press.isDown else {
            // Before the Command check: ⌘ pressed while a scroll key is held must not hide
            // that key's release, or it would scroll on with nothing held.
            let wasHeld = held.removeValue(forKey: press.keyCode) != nil
            return Response(command: nil, swallow: wasHeld || !press.command)
        }
        // Scroll keys never use Command, so ⌘-shortcuts keep working while scrolling.
        if press.command { return Response(command: nil, swallow: false) }
        var character: Character?
        if case .character(let typed) = press.key { character = typed }
        return Response(
            command: command(for: press, character: character, at: time), swallow: true)
    }

    private mutating func command(for press: Press, character: Character?, at time: TimeInterval)
        -> Command?
    {
        switch press.key {
        case .escape: return .end
        case .tab: return press.shift ? .selectPrevious : .selectNext
        case .character, .other: break
        }
        guard let character else { return nil }
        if character != "g" { pendingG = nil }
        switch character {
        case "g" where press.shift:
            return .jump(toTop: false)
        case "g":
            if let pendingG, time - pendingG < Self.doubleTapInterval {
                self.pendingG = nil
                return .jump(toTop: true)
            }
            pendingG = time
            return nil
        case "h", "j", "k", "l":
            guard !press.isRepeat else { return nil }
            held[press.keyCode] = character
            return .scroll
        case "d", "u":
            return .halfPage(down: character == "d")
        case "1"..."9":
            return character.wholeNumberValue.map { .select($0 - 1) }
        default:
            return nil
        }
    }

    /// How long after the first `g` a second one still makes `gg`, in seconds.
    static let doubleTapInterval: TimeInterval = 0.6
}
