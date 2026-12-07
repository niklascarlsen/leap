import CoreGraphics
import Foundation

/// How labels move when they appear, when typing rules them out, and when they leave.
/// Times are in seconds. Nothing here delays input: keys count from the first frame.
public enum LabelAnimation: String, CaseIterable, Sendable {
    /// Labels switch on and off at once.
    case off
    /// Quick fades.
    case fade
    /// Labels pop up with a small overshoot, and a ring spreads from what is clicked.
    case pop
    /// Labels rise into place in a sweep from the top left corner.
    case cascade

    /// How a label is drawn at one moment.
    public struct Pose: Equatable, Sendable {
        public var opacity: CGFloat = 1
        /// Around the label's center.
        public var scale: CGFloat = 1
        /// In points; positive `dy` is down.
        public var offset = CGVector.zero

        public static let shown = Pose()
        public static let hidden = Pose(opacity: 0)
    }

    /// The ring that spreads from a clicked target.
    public struct Ring: Equatable, Sendable {
        public var radius: CGFloat
        public var opacity: CGFloat
    }

    public var appearDuration: TimeInterval {
        switch self {
        case .off: 0
        case .fade: 0.10
        case .pop: 0.20
        case .cascade: 0.14
        }
    }

    /// The longest a label waits before it starts to appear.
    public var maximumDelay: TimeInterval { self == .cascade ? 0.10 : 0 }

    public var leaveDuration: TimeInterval {
        switch self {
        case .off: 0
        case .fade, .cascade: 0.08
        case .pop: 0.10
        }
    }

    /// How long the chosen label and its ring stay after the click.
    public var hitDuration: TimeInterval {
        switch self {
        case .off: 0
        case .fade: 0.14
        case .pop, .cascade: 0.22
        }
    }

    /// How long a label waits before appearing; `position` runs from 0 where the sweep
    /// starts to 1 where it ends.
    public func delay(at position: CGFloat) -> TimeInterval {
        maximumDelay * Double(min(max(position, 0), 1))
    }

    /// A label `elapsed` after it started to appear.
    public func appearing(after elapsed: TimeInterval) -> Pose {
        guard let t = Self.fraction(elapsed, of: appearDuration) else { return .shown }
        switch self {
        case .off:
            return .shown
        case .fade:
            return Pose(opacity: Self.easeOut(t))
        case .pop:
            return Pose(opacity: min(1, t * 3), scale: 0.5 + 0.5 * Self.overshoot(t))
        case .cascade:
            let eased = Self.easeOut(t)
            return Pose(opacity: eased, offset: CGVector(dx: 0, dy: 8 * (1 - eased)))
        }
    }

    /// A label `elapsed` after it started to leave.
    public func leaving(after elapsed: TimeInterval) -> Pose {
        guard let t = Self.fraction(elapsed, of: leaveDuration) else { return .hidden }
        switch self {
        case .off: return .hidden
        case .fade, .cascade: return Pose(opacity: 1 - t)
        case .pop: return Pose(opacity: 1 - t, scale: 1 - 0.4 * t)
        }
    }

    /// The chosen label `elapsed` after its target was clicked.
    public func hit(after elapsed: TimeInterval) -> Pose {
        guard let t = Self.fraction(elapsed, of: hitDuration) else { return .hidden }
        switch self {
        case .off:
            return .hidden
        case .fade, .cascade:
            // Stays a moment, so it is seen, then fades.
            return Pose(opacity: min(1, (1 - t) / 0.6))
        case .pop:
            return Pose(opacity: 1 - t * t, scale: 1 + 0.6 * Self.easeOut(t))
        }
    }

    /// The ring around a clicked target `elapsed` after the click, in the styles that have one.
    public func ring(after elapsed: TimeInterval) -> Ring? {
        guard self == .pop || self == .cascade,
            let t = Self.fraction(elapsed, of: hitDuration)
        else { return nil }
        let reach: CGFloat = self == .pop ? 30 : 44
        return Ring(radius: 8 + reach * Self.easeOut(t), opacity: 0.9 * (1 - t))
    }

    /// How far into `duration`, from 0 to 1; nil once it is over (or there is none).
    private static func fraction(_ elapsed: TimeInterval, of duration: TimeInterval) -> CGFloat? {
        guard duration > 0, elapsed < duration else { return nil }
        return CGFloat(max(elapsed, 0) / duration)
    }

    private static func easeOut(_ t: CGFloat) -> CGFloat { 1 - (1 - t) * (1 - t) }

    /// Runs from 0 to 1 and passes 1 on the way, by about a tenth.
    private static func overshoot(_ t: CGFloat) -> CGFloat {
        let back: CGFloat = 1.70158
        let u = t - 1
        return 1 + (back + 1) * u * u * u + back * u * u
    }
}
