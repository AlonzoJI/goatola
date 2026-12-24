import CoreGraphics
import CoreText
import Foundation

/// Draws made-up slides and pages. No real meeting is in here.
public enum SampleSlides {
    public static let size = CGSize(width: 1_600, height: 900)

    private static let subjects = [
        "Coffee", "Bicycles", "Lighthouses", "Gardens", "Telescopes", "Bakeries", "Railways", "Orchards", "Violins",
        "Glaciers", "Libraries", "Pottery", "Sailing", "Beehives", "Volcanoes", "Museums", "Kites", "Canyons",
        "Windmills", "Penguins",
    ]
    private static let details = [
        ["demand grew every autumn", "suppliers asked for longer contracts"],
        ["repairs cost less than replacements", "riders wanted lighter frames"],
        ["visitors arrive mostly by ferry", "keepers wrote careful journals"],
        ["rainfall decides the planting calendar", "volunteers handle weekend watering"],
        ["mirrors need regular cleaning", "amateurs discover new comets"],
        ["ovens start before sunrise", "sourdough outsells everything else"],
        ["freight pays for passenger service", "bridges need inspection first"],
        ["apples ripen earlier each season", "cider makers buy surplus fruit"],
        ["strings wear out after concerts", "students rent before purchasing"],
        ["meltwater feeds three rivers", "sensors measure daily movement"],
    ]

    public static func slide(_ number: Int, bullets: Int = 3) -> CGImage {
        let subject = subjects[number % subjects.count]
        let detail = details[number % details.count]
        let lines = ["\(subject) in chapter \(number + 1)", "Where \(subject.lowercased()) matter: \(detail[0])", "Because \(detail[1])"]
        return draw { canvas in
            canvas.write(subject, size: 80, x: 90, top: 80)
            for (row, line) in lines.prefix(bullets).enumerated() {
                canvas.write(line, size: 44, x: 120, top: 260 + CGFloat(row) * 110)
            }
            let height = CGFloat(80 + number * 37 % 200)
            canvas.fill(0.3, x: 1_000 + CGFloat(number * 53 % 300), top: 860 - height, width: 220, height: height)
        }
    }

    /// The same words around a different drawing, like a design file.
    public static func design(_ number: Int) -> CGImage {
        draw { canvas in
            for (row, name) in ["Layers", "Header", "Button", "Card", "Footer", "Export settings"].enumerated() {
                canvas.write(name, size: 32, x: 30, top: 60 + CGFloat(row) * 60)
            }
            canvas.fill(0.2 + CGFloat(number % 3) * 0.2, x: 500 + CGFloat(number) * 200, top: 200, width: 300, height: 450)
        }
    }

    public static func clockPage(time: String, cursor: Bool = false) -> CGImage {
        draw { canvas in
            canvas.write("Quarterly planning", size: 70, x: 90, top: 80)
            canvas.write("Agree on the budget before Thursday", size: 44, x: 120, top: 260)
            canvas.write(time, size: 200, x: 700, top: 500)
            if cursor { canvas.fill(0, x: 900, top: 255, width: 3, height: 50) }
        }
    }

    /// A slide with a video that has a still border around a moving middle.
    public static func videoPage(frame: Int, slide: Int = 0) -> CGImage {
        draw { canvas in
            canvas.write(subjects[slide] + " film", size: 70, x: 60, top: 60)
            canvas.write("Watch " + details[slide][0], size: 40, x: 60, top: 180)
            canvas.fill(0.1, x: 700, top: 300, width: 850, height: 550)
            for block in 0..<12 {
                let shade = CGFloat((frame * 71 + block * 137) % 256) / 255
                canvas.fill(shade, x: 740 + CGFloat(block % 4) * 195, top: 330 + CGFloat(block / 4) * 170, width: 190, height: 165)
            }
        }
    }

    /// A long page of text. Each line is 60 pixels tall.
    public static func scrollingPage(offset: CGFloat) -> CGImage {
        draw { canvas in
            for row in 0..<60 {
                let top = 40 + CGFloat(row) * 60 - offset
                guard top > -60, top < 900 else { continue }
                let subject = subjects[row % subjects.count]
                let detail = details[(row * 7 + row / 10) % details.count][row % 2]
                canvas.write("\(subject) section \(row + 1) says \(detail)", size: 36, x: 90, top: top)
            }
        }
    }

    public static func blank() -> CGImage { draw { _ in } }

    private static func draw(_ body: (Canvas) -> Void) -> CGImage {
        let context = CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let canvas = Canvas(context: context)
        canvas.fill(1, x: 0, top: 0, width: size.width, height: size.height)
        body(canvas)
        return context.makeImage()!
    }

    private struct Canvas {
        let context: CGContext

        func fill(_ gray: CGFloat, x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat) {
            context.setFillColor(CGColor(gray: gray, alpha: 1))
            context.fill(CGRect(x: x, y: size.height - top - height, width: width, height: height))
        }

        func write(_ text: String, size: CGFloat, x: CGFloat, top: CGFloat) {
            let font = CTFontCreateWithName("Helvetica" as CFString, size, nil)
            let attributes = [kCTFontAttributeName: font] as CFDictionary
            let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, text as CFString, attributes)!)
            context.textPosition = CGPoint(x: x, y: SampleSlides.size.height - top - size)
            CTLineDraw(line, context)
        }
    }
}
