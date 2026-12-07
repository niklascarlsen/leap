import AppKit

/// Labels drawn once into images, for the frames in which an animation scales or fades
/// them. Drawing a label anew at every size snaps its text and outline to whole pixels,
/// which makes a slow change of size stutter; a scaled image moves smoothly, and a fade
/// applies to the label as a whole.
@MainActor
final class LabelImages {
    private var images: [String: CGImage] = [:]

    /// How far a label's shadow reaches outside its box, in points.
    static let margin: CGFloat = 6

    /// The label as `OverlayStyle.drawLabel` draws it into a box of `size`, with `margin`
    /// around it, at `scale` pixels per point.
    func image(_ text: String, typed: Int, size: CGSize, scale: CGFloat) -> CGImage? {
        let key = "\(text)|\(typed)|\(size.width)x\(size.height)|\(scale)"
        if let image = images[key] { return image }
        let margin = Self.margin
        let width = Int(((size.width + 2 * margin) * scale).rounded(.up))
        let height = Int(((size.height + 2 * margin) * scale).rounded(.up))
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // Top-left origin in points, like the overlay's view.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        OverlayStyle.drawLabel(
            text, typed: typed, in: CGRect(origin: CGPoint(x: margin, y: margin), size: size),
            context: context)
        NSGraphicsContext.current = previous
        let image = context.makeImage()
        images[key] = image
        return image
    }

    func removeAll() {
        images.removeAll()
    }
}
