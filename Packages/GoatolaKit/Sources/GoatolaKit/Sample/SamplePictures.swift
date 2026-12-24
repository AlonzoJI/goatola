import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension Sample {
    public enum Picture: Int, CaseIterable, Sendable {
        case prompt
        case chart
        case pricing
    }

    /// Writes a simple stand-in for a saved screen and returns its path.
    public static func writePicture(_ picture: Picture, to folder: URL) throws -> String {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "screen-\(picture.rawValue + 1).png")
        guard
            let context = CGContext(
                data: nil, width: 1_300, height: 730, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }

        func fill(_ gray: CGFloat, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
            context.setFillColor(CGColor(gray: gray, alpha: 1))
            context.fill(CGRect(x: x, y: y, width: width, height: height))
        }

        fill(0.94, 0, 0, 1_300, 730)
        switch picture {
        case .prompt:
            fill(0.42, 100, 580, 700, 50)
            for (row, width) in [1_100, 1_000, 1_050, 450].enumerated() {
                fill(0.86, 100, 470 - CGFloat(row) * 100, CGFloat(width), 36)
            }
        case .chart:
            for (column, height) in [200, 300, 500, 260].enumerated() {
                fill(column == 2 ? 0.42 : 0.86, 140 + CGFloat(column) * 280, 100, 180, CGFloat(height))
            }
        case .pricing:
            for column in 0..<3 {
                fill(column == 1 ? 0.42 : 0.86, 110 + CGFloat(column) * 370, 100, 340, 530)
            }
        }

        guard
            let image = context.makeImage(),
            let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url.path(percentEncoded: false)
    }

    /// The same meeting with a picture behind each of its screens.
    public static func addingPictures(to detail: MeetingDetail, in folder: URL) throws -> MeetingDetail {
        var detail = detail
        for (index, picture) in Picture.allCases.enumerated() where index < detail.screens.count {
            detail.screens[index].imagePath = try writePicture(picture, to: folder)
        }
        return detail
    }
}
