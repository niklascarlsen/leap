import AppKit
import LeapCore

/// Scrolls the frontmost window's scroll areas from the keyboard.
///
/// Keys: h/j/k/l scroll while held (Shift = faster), d/u half a page down/up, gg/G top/bottom,
/// 1-9 or Tab select an area, Escape exits. The selected area gets a border in the
/// configurable `scrollBorderColor`.
@MainActor
final class ScrollMode {
    private let overlay = Overlay()
    private let keys = KeyCapture()
    private let mouse = MouseDownWatcher()
    private let front = FrontChangeWatcher()
    private var areas: [CGRect] = []
    private var selected = 0
    private var input = ScrollKeys()
    private var timer: Timer?
    private var lastTick = Date.now
    private var remainder = CGPoint.zero

    var isActive: Bool { !areas.isEmpty }

    func start() {
        guard !isActive else { return end() }
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid()
        else { return }
        areas = ElementFinder.scrollAreas(in: app).sorted {
            ($0.minY, $0.minX) < ($1.minY, $1.minX)
        }
        Log.modes.info(
            "scroll mode: \(app.bundleIdentifier ?? "?", privacy: .public), \(self.areas.count) areas"
        )
        Log.modes.debug(
            "scroll areas: \(self.areas.map { "\(Int($0.minX)),\(Int($0.minY)) \(Int($0.width))x\(Int($0.height))" }, privacy: .public)"
        )
        guard !areas.isEmpty else {
            NSSound.beep()
            return end()
        }
        selected = ScrollAreas.initial(in: areas, pointer: Mouse.location)
        guard keys.start({ [weak self] in self?.handle($0) ?? false }) else {
            Log.modes.error(
                "could not create the keyboard event tap; is Accessibility permission granted?")
            return end()
        }
        focusSelectedArea()
        overlay.show { [weak self] context, origin in self?.draw(context, origin: origin) }
        // Clicking elsewhere closes the mode.
        mouse.start { [weak self] in self?.end() }
        front.start(app: app.processIdentifier) { [weak self] in self?.end() }
    }

    /// Closes the mode. The pointer stays in the area it was parked in for scrolling, so the
    /// trackpad keeps scrolling there and the next scroll mode starts there.
    func end() {
        timer?.invalidate()
        timer = nil
        input = ScrollKeys()
        keys.stop()
        mouse.stop()
        front.stop()
        overlay.hide()
        areas = []
    }

    // MARK: Keys

    /// Returns true to swallow the key.
    private func handle(_ press: KeyPress) -> Bool {
        let key: ScrollKeys.Key =
            switch press.keyCode {
            case KeyPress.escape: .escape
            case KeyPress.tab: .tab
            default: press.characters.lowercased().first.map { .character($0) } ?? .other
            }
        let response = input.handle(
            ScrollKeys.Press(
                keyCode: press.keyCode, key: key, isDown: press.kind == .down,
                isRepeat: press.isRepeat, shift: press.shift, command: press.command),
            at: Date.now.timeIntervalSinceReferenceDate)
        switch response.command {
        case .end:
            end()
        case .selectNext:
            select((selected + 1) % areas.count)
        case .selectPrevious:
            select((selected + areas.count - 1) % areas.count)
        case .select(let index):
            if index < areas.count { select(index) }
        case .jump(let toTop):
            jump(toTop: toTop)
        case .halfPage(let down):
            let page = areas[selected].height / 2
            Mouse.scroll(dx: 0, dy: Int32(down ? -page : page))
        case .scroll:
            startTimer()
        case nil:
            break
        }
        return response.swallow
    }

    /// `gg` / `G`: one scroll event far larger than any document; apps clamp it to the edge.
    private func jump(toTop: Bool) {
        Mouse.scroll(dx: 0, dy: toTop ? 1_000_000 : -1_000_000)
    }

    private func select(_ index: Int) {
        selected = index
        focusSelectedArea()
        overlay.redraw()
    }

    /// Scroll events go to whatever is under the cursor, so park it in the selected area.
    private func focusSelectedArea() {
        CGWarpMouseCursorPosition(Geometry.center(of: areas[selected]))
    }

    // MARK: Continuous scrolling

    private func startTimer() {
        guard timer == nil else { return }
        lastTick = Date.now
        remainder = .zero
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard input.isScrolling else {
            timer?.invalidate()
            timer = nil
            return
        }
        let now = Date.now
        let elapsed = now.timeIntervalSince(lastTick)
        lastTick = now
        let distance =
            Settings.scrollSpeed * (input.isFast ? Settings.scrollDashMultiplier : 1) * elapsed
        let direction = input.direction
        remainder.x += direction.dx * distance
        remainder.y += direction.dy * distance
        let dx = remainder.x.rounded(.towardZero)
        let dy = remainder.y.rounded(.towardZero)
        remainder.x -= dx
        remainder.y -= dy
        Mouse.scroll(dx: Int32(dx), dy: Int32(dy))
    }

    // MARK: Drawing

    private func draw(_ context: CGContext, origin: CGPoint) {
        OverlayStyle.drawScrollBorder(
            around: areas[selected].offsetBy(dx: -origin.x, dy: -origin.y), in: context)

        guard areas.count > 1 else { return }
        let inset = Settings.scrollBorderWidth + 6
        for (index, rect) in areas.prefix(9).enumerated() {
            let anchor = CGPoint(
                x: rect.minX - origin.x + inset,
                y: rect.minY - origin.y + inset + Settings.labelFontSize)
            OverlayStyle.drawLabel(String(index + 1), typed: 0, at: anchor, in: context)
        }
    }
}
