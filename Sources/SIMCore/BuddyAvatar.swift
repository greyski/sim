import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A buddy's picture for notifications: its icon on a circle in its color.
public enum BuddyAvatar {
    /// PNG data, `size` pixels square; nil if drawing fails.
    public static func png(icon: CGImage, tint: Tint, size: Int = 256) -> Data? {
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let full = CGRect(x: 0, y: 0, width: size, height: size)
        ctx.setFillColor(Tint.hsl(tint.hue, 0.60, 0.80).cgColor)
        ctx.fillEllipse(in: full)
        ctx.interpolationQuality = .high
        ctx.draw(icon, in: full.insetBy(dx: CGFloat(size) * 0.16, dy: CGFloat(size) * 0.16))
        guard let image = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }

    /// Loads a PNG icon file.
    public static func icon(at url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}
