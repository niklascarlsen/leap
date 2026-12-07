import CoreGraphics
import Testing

@testable import LeapCore

struct LabelAnimationTests {
    static let animated: [LabelAnimation] = [.fade, .pop, .cascade]

    /// Every 5 ms over the first 400 ms, longer than any animation.
    let moments = stride(from: 0.0, through: 0.4, by: 0.005)

    @Test func offShowsAndHidesAtOnce() {
        let off = LabelAnimation.off
        #expect(off.appearing(after: 0) == .shown)
        #expect(off.leaving(after: 0) == .hidden)
        #expect(off.hit(after: 0) == .hidden)
        #expect(off.ring(after: 0) == nil)
        #expect(off.delay(at: 1) == 0)
    }

    @Test(arguments: animated) func aLabelStartsInvisibleAndEndsInPlace(_ style: LabelAnimation) {
        #expect(style.appearing(after: 0).opacity == 0)
        #expect(style.appearing(after: style.appearDuration) == .shown)
        #expect(style.appearing(after: 10) == .shown)
        // Before its turn in a sweep.
        #expect(style.appearing(after: -0.05).opacity == 0)
    }

    @Test(arguments: animated) func aLabelLeavesFromInPlaceToGone(_ style: LabelAnimation) {
        #expect(style.leaving(after: 0) == .shown)
        #expect(style.leaving(after: style.leaveDuration) == .hidden)
        #expect(style.hit(after: 0).opacity == 1)
        #expect(style.hit(after: style.hitDuration) == .hidden)
    }

    @Test(arguments: animated) func opacityStaysBetweenNothingAndFull(_ style: LabelAnimation) {
        for moment in moments {
            let poses = [
                style.appearing(after: moment), style.leaving(after: moment),
                style.hit(after: moment),
            ]
            for pose in poses {
                #expect(pose.opacity >= 0 && pose.opacity <= 1)
                #expect(pose.scale > 0)
            }
        }
    }

    /// An animation someone has to wait for is in the way.
    @Test(arguments: animated) func everythingIsOverWithinAQuarterOfASecond(_ style: LabelAnimation)
    {
        #expect(style.appearDuration + style.maximumDelay <= 0.25)
        #expect(style.leaveDuration <= 0.25)
        #expect(style.hitDuration <= 0.25)
    }

    @Test func popGrowsPastItsSizeAndSettles() {
        let largest = moments.map { LabelAnimation.pop.appearing(after: $0).scale }.max()!
        #expect(largest > 1.02 && largest < 1.2)
    }

    @Test func cascadeSweepsFromItsStartToItsEnd() {
        let cascade = LabelAnimation.cascade
        #expect(cascade.delay(at: 0) == 0)
        #expect(cascade.delay(at: 0.5) == cascade.maximumDelay / 2)
        #expect(cascade.delay(at: 1) == cascade.maximumDelay)
        #expect(cascade.delay(at: 3) == cascade.maximumDelay)
        #expect(cascade.appearing(after: 0).offset.dy > 0)
    }

    @Test func onlyPopAndCascadeHaveARing() {
        #expect(LabelAnimation.fade.ring(after: 0.05) == nil)
        for style in [LabelAnimation.pop, .cascade] {
            let early = style.ring(after: 0.02)!
            let late = style.ring(after: style.hitDuration - 0.02)!
            #expect(late.radius > early.radius)
            #expect(late.opacity < early.opacity)
            #expect(style.ring(after: style.hitDuration) == nil)
        }
    }
}
