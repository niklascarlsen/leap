import CoreGraphics

/// Where the items of an app's menu bar are, worked out from the widths of their titles.
///
/// Measured on macOS 27: the Apple menu starts 10 pt into the bar and is 33.5 pt wide; every
/// other item follows directly, 20 pt wider than its title. Apps report each item's frame
/// rounded outwards to whole points, so neighbours overlap by a point.
public enum MenuBarLayout {
    static let leadingInset: CGFloat = 10
    static let appleMenuWidth: CGFloat = 33.5
    static let titlePadding: CGFloat = 20

    /// The frames of the Apple menu and then of one item per title width, in `bar`.
    public static func frames(titleWidths: [CGFloat], in bar: CGRect) -> [CGRect] {
        var x = bar.minX + leadingInset
        return ([appleMenuWidth] + titleWidths.map { $0 + titlePadding }).map { width in
            defer { x += width }
            return CGRect(x: x, y: bar.minY, width: width, height: bar.height).integral
        }
    }
}
