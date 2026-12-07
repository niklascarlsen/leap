import AppKit
import LeapCore

/// Shows a hint label on every clickable element and clicks the one whose label is typed.
///
/// Keys: label characters select, Shift on the last character right-clicks (or closes a
/// desktop in Mission Control's Spaces bar), Backspace undoes a character, Escape cancels.
@MainActor
final class LeapMode {
    private let overlay = Overlay()
    private let keys = KeyCapture()
    private let mouse = MouseDownWatcher()
    private let front = FrontChangeWatcher()
    private let images = LabelImages()
    /// A target with its label, laid out once when the mode starts.
    private struct PlacedLabel {
        let text: String
        let target: Target
        let anchor: LabelLayout.Anchor
        /// Where the label is drawn, in accessibility coordinates.
        let box: CGRect
        /// How long the label waits before it starts to appear.
        var delay: TimeInterval = 0
        /// When typing ruled the label out, while it has.
        var ruledOut: Date?
    }

    /// Labels on their way out after the mode has ended. The keyboard is released by then;
    /// only the overlay stays for a moment.
    private struct Leaving {
        let labels: [PlacedLabel]
        let typed: String
        /// The label whose target was clicked.
        let chosen: PlacedLabel?
        let animation: LabelAnimation
        let start: Date
    }

    private var labelled: [PlacedLabel] = []
    private var typed = ""
    /// `.off` in Mission Control, where labels follow the windows instead.
    private var animation = LabelAnimation.off
    private var appearStart: Date?
    private var leaving: Leaving?
    /// Until when the frame timer runs for `animation`.
    private var animationEnd: Date?
    /// When each frame of the running animation was drawn, and how long drawing it took.
    private var frames: [(at: Date, drawing: TimeInterval)] = []

    var isActive: Bool { !labelled.isEmpty }
    /// True while labelling Mission Control rather than a regular window.
    private(set) var isMissionControl = false
    /// When Mission Control started opening, while its windows are still moving into place.
    private var motionStart: Date?
    /// When the labels started to fade in, while they still are.
    private var fadeInStart: Date?
    /// Redraws while labels move or fade in.
    private var frameTimer: Timer?
    /// How far the Dock still is from where its labels belong. The Dock slides in on its own,
    /// slower curve, and unlike window thumbnails it reports where it is while it moves.
    private var dockOffset: CGVector?

    /// How leap mode learned that Mission Control opened.
    enum MissionControlOpening {
        /// Its shortcut was pressed at this time. The windows' motion is known from then on,
        /// so the labels move along with them.
        case shortcut(Date)
        /// Some other way, such as a trackpad swipe. The windows may still be moving, and
        /// where they are is not reported, so the labels wait a moment and fade in.
        case unknown
    }

    /// Labels fade in this long after Mission Control is found opened without its shortcut:
    /// about as long as its opening takes, so the windows are in place when they show.
    private static let fadeInDelay: TimeInterval = 0.3
    private static let fadeInDuration: TimeInterval = 0.15

    /// `missionControl` says how Mission Control opened, when it is opening right now.
    func start(missionControl opening: MissionControlOpening? = nil) {
        guard !isActive else { return end() }
        finishLeaving()
        let started = Date.now
        let targets: [Target]
        // The process whose window gets the labels; nil in Mission Control.
        var labelledApp: pid_t?
        if let missionControl = ElementFinder.missionControlTargets() {
            targets = missionControl
            isMissionControl = true
            Log.modes.info("leap mode: Mission Control, \(targets.count) targets")
        } else if let app = NSWorkspace.shared.frontmostApplication,
            app.processIdentifier != getpid()
        {
            targets = ElementFinder.clickTargets(in: app)
            labelledApp = app.processIdentifier
            Log.modes.info(
                "leap mode: \(app.bundleIdentifier ?? "?", privacy: .public), \(targets.count) targets"
            )
        } else if NSApp.isActive {
            targets = ElementFinder.ownWindowTargets()
            labelledApp = getpid()
            Log.modes.info("leap mode: Leap's own window, \(targets.count) targets")
        } else {
            targets = []
            Log.modes.info("leap mode: no frontmost app")
        }
        Log.modes.info(
            "leap mode: collected in \(Int(Date.now.timeIntervalSince(started) * 1000)) ms")
        guard !targets.isEmpty else {
            NSSound.beep()
            return end()
        }

        layOut(
            LabelGenerator.labels(count: targets.count, alphabet: Settings.labelAlphabet), targets)
        typed = ""
        for label in labelled {
            // Logger evaluates the interpolation only when debug logging is enabled,
            // so the extra lookups cost nothing in normal use.
            let target = label.target
            let frame = target.frame
            Log.modes.debug(
                """
                label \(label.text, privacy: .public) -> \
                \(target.name != nil ? "own" : AX.attribute(target.element, kAXRoleAttribute, as: String.self) ?? "?", privacy: .public) \
                \(target.name ?? AX.name(of: target.element) ?? "", privacy: .private) \
                @\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))
                """)
        }
        guard keys.start({ [weak self] in self?.handle($0) ?? false }) else {
            Log.modes.error(
                "could not create the keyboard event tap; is Accessibility permission granted?")
            return end()
        }
        if isMissionControl {
            switch opening {
            case .shortcut(let pressed)
            where Date.now.timeIntervalSince(pressed) < MissionControlMotion.duration:
                motionStart = pressed
                dockOffset = liveDockOffset()
                startFrameTimer()
            case .unknown:
                fadeInStart = Date.now
                startFrameTimer()
            case .shortcut, nil:
                break
            }
        }
        if !isMissionControl { startAppearing() }
        overlay.show { [weak self] context, origin in self?.draw(context, origin: origin) }
        mouse.start { [weak self] in self?.end() }
        // Mission Control's labels end when it closes (`MissionControlWatcher`).
        if let labelledApp { front.start(app: labelledApp) { [weak self] in self?.end() } }
    }

    private func layOut(_ labels: [String], _ targets: [Target]) {
        let anchors = LabelLayout.anchors(
            for: targets.map(\.frame), isSystemUI: targets.map(\.inDock),
            labelHeight: OverlayStyle.labelRect("W", at: .zero).height
        )
        let preferred = targets.indices.map { index in
            OverlayStyle.labelRect(
                labels[index], at: LabelLayout.point(anchors[index], in: targets[index].frame),
                centered: anchors[index] != .leading
            )
        }
        let boxes = LabelLayout.resolve(preferred)
        labelled = targets.indices.map { index in
            PlacedLabel(
                text: labels[index], target: targets[index], anchor: anchors[index],
                box: boxes[index])
        }
    }

    /// An auto-hidden Dock's place was predicted while it was still hidden. Once Mission
    /// Control has settled, its items report where they really are.
    private func settleDock() {
        var moved = CGVector.zero
        let targets = labelled.map { label -> Target in
            let target = label.target
            guard target.inDock, let frame = AX.frame(of: target.element) else { return target }
            let delta = CGVector(
                dx: frame.minX - target.frame.minX, dy: frame.minY - target.frame.minY)
            if abs(delta.dx) + abs(delta.dy) > abs(moved.dx) + abs(moved.dy) { moved = delta }
            return Target(
                element: target.element, frame: frame, activation: target.activation, inDock: true)
        }
        Log.modes.info(
            "leap mode: Dock settled \(moved.dx, format: .fixed(precision: 1)),\(moved.dy, format: .fixed(precision: 1)) pt from its predicted place"
        )
        if abs(moved.dx) + abs(moved.dy) >= 1 { layOut(labelled.map(\.text), targets) }
    }

    /// Labels appear in a sweep from the top left corner of what they cover.
    private func startAppearing() {
        animation = Settings.labelAnimation
        guard animation != .off else { return }
        let area = labelled.reduce(CGRect.null) { $0.union($1.box) }
        let reach = max(area.width + area.height, 1)
        for index in labelled.indices {
            let box = labelled[index].box
            labelled[index].delay = animation.delay(
                at: (box.midX - area.minX + box.midY - area.minY) / reach)
        }
        appearStart = Date.now
        animate(for: animation.appearDuration + animation.maximumDelay)
    }

    /// Keeps the overlay redrawing for `duration` from now.
    private func animate(for duration: TimeInterval) {
        let end = Date.now.addingTimeInterval(duration)
        animationEnd = max(animationEnd ?? end, end)
        if frameTimer == nil { startFrameTimer() }
    }

    private func logFrames() {
        defer { frames = [] }
        guard frames.count > 1 else { return }
        let gaps = zip(frames.dropFirst(), frames).map { $0.at.timeIntervalSince($1.at) * 1000 }
        let drawing = frames.map { $0.drawing * 1000 }
        Log.modes.debug(
            """
            animation: \(self.frames.count) frames, \(Int(gaps.reduce(0, +) / Double(gaps.count))) ms apart \
            (longest \(Int(gaps.max() ?? 0))), drawing \(drawing.reduce(0, +) / Double(drawing.count), format: .fixed(precision: 1)) ms \
            (longest \(drawing.max() ?? 0, format: .fixed(precision: 1)))
            """)
    }

    private func finishLeaving() {
        guard leaving != nil else { return }
        leaving = nil
        animationEnd = nil
        frameTimer?.invalidate()
        frameTimer = nil
        images.removeAll()
        overlay.hide()
    }

    private func startFrameTimer() {
        frameTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120.0, repeats: true) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.animationFrame() }
        }
    }

    private func animationFrame() {
        if let motionStart {
            let elapsed = Date.now.timeIntervalSince(motionStart)
            dockOffset = liveDockOffset()
            let dockSettled = dockOffset.map { abs($0.dx) + abs($0.dy) < 0.5 } ?? true
            // The Dock takes about half a second; give up on it after a second.
            if elapsed >= MissionControlMotion.duration && dockSettled || elapsed >= 1 {
                self.motionStart = nil
                dockOffset = nil
                settleDock()
            }
        }
        if let fadeInStart,
            Date.now.timeIntervalSince(fadeInStart) >= Self.fadeInDelay + Self.fadeInDuration
        {
            self.fadeInStart = nil
            settleDock()
        }
        let animating = animationEnd.map { Date.now < $0 } ?? false
        if motionStart == nil && fadeInStart == nil && !animating {
            frameTimer?.invalidate()
            frameTimer = nil
            animationEnd = nil
            logFrames()
            if leaving != nil { return finishLeaving() }
        }
        overlay.redraw()
    }

    /// How far the labels have faded in, from 0 to 1.
    private var fadeInProgress: CGFloat {
        guard let fadeInStart else { return 1 }
        let elapsed = Date.now.timeIntervalSince(fadeInStart) - Self.fadeInDelay
        return CGFloat(min(max(elapsed / Self.fadeInDuration, 0), 1))
    }

    /// One Dock item stands for all of them: the whole Dock moves together.
    private func liveDockOffset() -> CGVector? {
        guard let reference = labelled.first(where: { $0.target.inDock })?.target,
            let frame = AX.frame(of: reference.element)
        else { return nil }
        return CGVector(
            dx: frame.minX - reference.frame.minX, dy: frame.minY - reference.frame.minY)
    }

    /// `chosen` is the label whose target is about to be clicked.
    private func end(chosen: PlacedLabel?) {
        let animation = animation
        let shown = labelled.filter { $0.text.hasPrefix(typed) }
        let wasTyped = typed
        frameTimer?.invalidate()
        frameTimer = nil
        animationEnd = nil
        appearStart = nil
        self.animation = .off
        motionStart = nil
        fadeInStart = nil
        dockOffset = nil
        keys.stop()
        mouse.stop()
        front.stop()
        labelled = []
        typed = ""
        isMissionControl = false
        guard animation != .off, !shown.isEmpty else {
            leaving = nil
            images.removeAll()
            return overlay.hide()
        }
        leaving = Leaving(
            labels: shown, typed: wasTyped, chosen: chosen, animation: animation, start: Date.now)
        animate(for: chosen == nil ? animation.leaveDuration : animation.hitDuration)
        overlay.redraw()
    }

    func end() {
        end(chosen: nil)
    }

    /// Returns true to swallow the key.
    private func handle(_ press: KeyPress) -> Bool {
        // Labels never use Command, so ⌘-shortcuts keep working.
        if press.command { return false }
        guard press.kind == .down else { return true }
        switch press.keyCode {
        case KeyPress.escape:
            // In Mission Control one Escape both cancels the labels and closes Mission Control.
            let passThrough = isMissionControl
            end()
            return !passThrough
        case KeyPress.delete:
            if !typed.isEmpty { typed.removeLast() }
            for index in labelled.indices where labelled[index].text.hasPrefix(typed) {
                labelled[index].ruledOut = nil
            }
            overlay.redraw()
        default:
            guard let character = press.characters.uppercased().first,
                Settings.labelAlphabet.contains(character)
            else { return true }
            let candidate = typed + String(character)
            let matches = labelled.filter { $0.text.hasPrefix(candidate) }
            if matches.isEmpty {
                NSSound.beep()
            } else if let exact = matches.first(where: { $0.text == candidate }) {
                activate(exact, right: press.shift)
            } else {
                for index in labelled.indices
                where labelled[index].text.hasPrefix(typed)
                    && !labelled[index].text.hasPrefix(candidate)
                {
                    labelled[index].ruledOut = Date.now
                }
                typed = candidate
                if animation != .off { animate(for: animation.leaveDuration) }
                overlay.redraw()
            }
        }
        return true
    }

    private func activate(_ label: PlacedLabel, right: Bool) {
        // Release the keyboard and take the labels away before acting, so the target app
        // receives the click and any focus change cleanly. The overlay lets clicks through,
        // so the chosen label can stay on it for a moment.
        let target = label.target
        let inMissionControl = isMissionControl
        end(chosen: label)
        let title = target.name ?? AX.name(of: target.element) ?? "?"
        if right, let action = target.shiftAction {
            let done = AX.perform(target.element, action)
            Log.modes.info(
                "shift action at \(Int(target.frame.midX)),\(Int(target.frame.midY)): \(done ? "ok" : "failed", privacy: .public)"
            )
            if !done { NSSound.beep() }
            if inMissionControl { relabelMissionControl() }
            return
        }
        if let press = target.pressInProcess, !right {
            Log.modes.info("press \(title, privacy: .public) in Leap")
            press()
            return
        }
        switch target.activation {
        case .press where !right:
            let pressed = AX.press(target.element)
            Log.modes.info(
                "press \(title, privacy: .private): \(pressed ? "ok" : "failed, clicking instead", privacy: .public)"
            )
            if !pressed { Mouse.click(at: Geometry.center(of: target.frame)) }
            if inMissionControl { relabelMissionControl() }
        case .pressOnly:
            let pressed = !right && AX.press(target.element)
            Log.modes.info(
                "press \(title, privacy: .private): \(pressed ? "ok" : "failed", privacy: .public)")
            if !pressed { NSSound.beep() }
        case .press, .mouse:
            Log.modes.info(
                "\(right ? "right-click" : "click", privacy: .public) \(title, privacy: .private) at \(Int(target.frame.midX)),\(Int(target.frame.midY))"
            )
            Mouse.click(at: Geometry.center(of: target.frame), right: right)
        }
    }

    /// Closing or adding a desktop leaves Mission Control open with the Spaces bar changed.
    /// Labelling it again once the bar has settled lets the next one follow right away.
    private func relabelMissionControl() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(0.4))
            guard let self, !isActive, ElementFinder.isMissionControlOpen() else { return }
            start()
        }
    }

    private func draw(_ context: CGContext, origin: CGPoint) {
        let now = Date.now
        defer { if animationEnd != nil { frames.append((now, Date.now.timeIntervalSince(now))) } }
        if let leaving { return draw(leaving, in: context, origin: origin) }
        let progress =
            motionStart.map { MissionControlMotion.progress(after: now.timeIntervalSince($0)) }
            ?? 1
        let opacity = fadeInProgress
        for label in labelled {
            var pose = LabelAnimation.Pose.shown
            if let ruledOut = label.ruledOut, animation != .off {
                pose = animation.leaving(after: now.timeIntervalSince(ruledOut))
            } else if !label.text.hasPrefix(typed) {
                continue
            } else if let appearStart {
                pose = animation.appearing(after: now.timeIntervalSince(appearStart) - label.delay)
            }
            let target = label.target
            var box = label.box.offsetBy(dx: -origin.x, dy: -origin.y)
            var alpha = opacity
            if target.inDock, let dockOffset {
                box = box.offsetBy(dx: dockOffset.dx, dy: dockOffset.dy)
            } else if progress < 1 {
                if let start = target.appearsFrom {
                    // The label keeps its place relative to the moving element.
                    let from = LabelLayout.point(label.anchor, in: start)
                    let to = LabelLayout.point(label.anchor, in: target.frame)
                    box = box.offsetBy(
                        dx: (from.x - to.x) * (1 - progress), dy: (from.y - to.y) * (1 - progress))
                } else {
                    alpha *= progress
                }
            }
            OverlayStyle.drawLabel(
                label.text, typed: typed.count, in: box, pose: pose, alpha: alpha, images: images,
                context: context)
        }
    }

    private func draw(_ leaving: Leaving, in context: CGContext, origin: CGPoint) {
        let elapsed = Date.now.timeIntervalSince(leaving.start)
        let animation = leaving.animation
        for label in leaving.labels {
            let box = label.box.offsetBy(dx: -origin.x, dy: -origin.y)
            let isChosen = label.text == leaving.chosen?.text
            // Around a click only its own label stays; the others would hide what it opens.
            guard isChosen || leaving.chosen == nil else { continue }
            OverlayStyle.drawLabel(
                label.text, typed: isChosen ? label.text.count : leaving.typed.count, in: box,
                pose: isChosen ? animation.hit(after: elapsed) : animation.leaving(after: elapsed),
                alpha: 1, images: images, context: context)
        }
        if let chosen = leaving.chosen, let ring = animation.ring(after: elapsed) {
            let center = Geometry.center(of: chosen.target.frame)
            OverlayStyle.drawRing(
                ring, at: CGPoint(x: center.x - origin.x, y: center.y - origin.y), in: context)
        }
    }
}
