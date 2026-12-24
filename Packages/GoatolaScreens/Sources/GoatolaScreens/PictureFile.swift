import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum PictureFile {
    static let widest = 1_300

    /// A JPEG no wider than `widest`, on white because window corners are see-through.
    @concurrent
    static func jpeg(from image: CGImage) async -> Data? {
        let width = min(widest, image.width)
        let height = max(1, image.height * width / image.width)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let whole = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(whole)
        context.interpolationQuality = .high
        context.draw(image, in: whole)

        let data = NSMutableData()
        guard
            let small = context.makeImage(),
            let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, small, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
