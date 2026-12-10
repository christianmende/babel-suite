import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

/// Bildwandlung zwischen Galerie-Werten und CoreGraphics.
public enum GalleryImage {
    /// CGImage aus 8-Bit-RGB-Werten (Zeile, Spalte, Kanal).
    public static func cgImage(rgb: [UInt8], side: Int) -> CGImage? {
        precondition(rgb.count == side * side * 3)
        var rgba = [UInt8](repeating: 255, count: side * side * 4)
        for p in 0..<(side * side) {
            rgba[p * 4] = rgb[p * 3]
            rgba[p * 4 + 1] = rgb[p * 3 + 1]
            rgba[p * 4 + 2] = rgb[p * 3 + 2]
        }
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(
            width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )
    }

    /// Bild eines Exponats (Stufen) als CGImage.
    public static func cgImage(levels image: [UInt8], format: GalleryFormat) -> CGImage? {
        let shift = UInt8(format.displayShift)
        return cgImage(rgb: shift == 0 ? image : image.map { $0 << shift }, side: format.side)
    }

    /// Liest eine Bilddatei, passt sie mit schwarzem Rand zentriert in das Format ein
    /// (aspect fit) und gibt die Stufen zurück, wie beim Bild-Upload im Original.
    public static func levels(fromImageAt url: URL, format: GalleryFormat) throws -> [UInt8] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw GalleryError.imageUnreadable }
        return try levels(from: image, format: format)
    }

    public static func levels(from image: CGImage, format: GalleryFormat) throws -> [UInt8] {
        let side = format.side
        var rgba = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = rgba.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            context.interpolationQuality = .high
            let scale = min(Double(side) / Double(image.width), Double(side) / Double(image.height))
            let w = Double(image.width) * scale
            let h = Double(image.height) * scale
            context.draw(image, in: CGRect(x: (Double(side) - w) / 2, y: (Double(side) - h) / 2, width: w, height: h))
            return true
        }
        guard drawn else { throw GalleryError.imageUnreadable }
        let shift = UInt8(format.displayShift)
        var result = [UInt8](repeating: 0, count: side * side * 3)
        for p in 0..<(side * side) {
            for c in 0..<3 { result[p * 3 + c] = rgba[p * 4 + c] >> shift }
        }
        return result
    }

    /// Schreibt ein CGImage als PNG.
    public static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw GalleryError.imageUnreadable
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw GalleryError.imageUnreadable }
    }

    /// PNG vergrößert ohne Glättung (Pixel bleiben scharf).
    public static func scaled(_ image: CGImage, factor: Int) -> CGImage? {
        let w = image.width * factor, h = image.height * factor
        guard let context = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .none
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return context.makeImage()
    }
}
