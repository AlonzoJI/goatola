import CoreGraphics
import Vision

/// The words on one picture and where they are.
struct ScreenText: Sendable {
    struct Line: Sendable {
        var text: String
        /// From 0 to 1 with its origin at the top left.
        var box: CGRect
    }

    let lines: [Line]
    /// Every different word, without clock times.
    let words: Set<String>
    /// Tiles covered by a clock or a timer.
    let clocks: Tiles

    init(lines: [Line] = []) {
        self.lines = lines
        var words: Set<String> = []
        var clocks = Tiles()
        for line in lines {
            let timeless = line.text.replacing(/\b\d{1,2}:\d{2}(:\d{2})?(\s?[AaPp]\.?[Mm]\b)?/, with: " ")
            let lineWords = timeless.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            words.formUnion(lineWords)
            // An agenda line such as "10:00 Introductions from the whole team" is content, not a clock.
            if timeless != line.text, lineWords.count <= 4 { clocks.insert(line.box) }
        }
        self.words = words
        self.clocks = clocks
    }

    /// Nil when nothing was read.
    var joined: String? { lines.isEmpty ? nil : lines.map(\.text).joined(separator: "\n") }

    /// The share of these words that `other` does not have.
    func newWords(comparedWith other: ScreenText) -> Double {
        words.isEmpty ? 0 : Double(words.subtracting(other.words).count) / Double(words.count)
    }

    /// True when the same lines are there in different places, as after scrolling or resizing.
    func isShifted(from other: ScreenText) -> Bool {
        let places = Dictionary(other.lines.map { ($0.text, $0.box) }, uniquingKeysWith: { first, _ in first })
        let distances = lines.compactMap { line in
            places[line.text].map { max(abs($0.minX - line.box.minX), abs($0.minY - line.box.minY)) }
        }
        return distances.count >= 3 && distances.count { $0 > 0.015 } * 3 >= distances.count
    }

    /// Reads the text on the Mac. Nothing is sent anywhere.
    static func read(_ image: CGImage) async -> ScreenText { await ReadingLine.shared.read(image) }

    @concurrent
    fileprivate static func readNow(_ image: CGImage) async -> ScreenText {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        guard let found = try? await request.perform(on: image) else { return ScreenText() }
        return ScreenText(
            lines: found.compactMap { observation in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox.cgRect
                return Line(
                    text: text, box: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
            })
    }
}

/// Reads one picture at a time, because Apple's text reader can crash when several are read at once.
private actor ReadingLine {
    static let shared = ReadingLine()
    private var last: Task<ScreenText, Never>?

    func read(_ image: CGImage) async -> ScreenText {
        let task = Task { [last] in
            _ = await last?.value
            return await ScreenText.readNow(image)
        }
        last = task
        return await task.value
    }
}
