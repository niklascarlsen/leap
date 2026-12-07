import CoreGraphics
import Testing

@testable import LeapCore

struct MenuBarLayoutTests {
    /// Finder's menu bar in Swedish on macOS 27, as Finder reports it: the widths of its
    /// titles in the menu bar font (the app's name in bold), and each item's x and width.
    @Test func placesItemsWhereFinderReportsThem() {
        let titleWidths: [CGFloat] = [41.13, 30.65, 53.79, 46.86, 16.73, 45.92, 30.87]
        let reported: [(x: CGFloat, width: CGFloat)] = [
            (10, 34), (43, 62), (104, 52), (155, 75), (229, 67), (295, 38), (332, 67), (398, 52),
        ]
        let bar = CGRect(x: 0, y: 0, width: 5120, height: 30)
        let frames = MenuBarLayout.frames(titleWidths: titleWidths, in: bar)
        #expect(frames == reported.map { CGRect(x: $0.x, y: 0, width: $0.width, height: 30) })
    }

    @Test func startsAtTheBarsOrigin() {
        let bar = CGRect(x: 100, y: 50, width: 1000, height: 24)
        let frames = MenuBarLayout.frames(titleWidths: [], in: bar)
        #expect(frames == [CGRect(x: 110, y: 50, width: 34, height: 24)])
    }
}
