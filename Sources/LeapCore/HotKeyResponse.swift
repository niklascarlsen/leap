/// What a key press means for the global shortcuts.
public struct HotKeyResponse: Equatable, Sendable {
    /// Indices of the bindings whose actions run.
    public var actions: [Int]
    /// Whether the key is kept from the app in front.
    public var swallow: Bool
}

extension HotKeyResponse {
    /// `press` is the key with the modifiers held, `bindings` the shortcuts to look for:
    /// those that swallow are Leap's own, the others belong to someone else and are only
    /// observed.
    public init(
        to press: HotKeySpec, isRepeat: Bool, bindings: [(spec: HotKeySpec, swallows: Bool)]
    ) {
        let matched = bindings.indices.filter { bindings[$0].spec == press }
        // A held key repeats. The repeats start nothing, but those of Leap's own shortcut
        // are swallowed like the first press, or the app in front would get the shortcut.
        actions = isRepeat ? [] : matched
        swallow = matched.contains { bindings[$0].swallows }
    }
}
