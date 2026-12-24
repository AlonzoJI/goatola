import CoreGraphics

/// A tiny gray copy of a picture, used to tell which parts of a window changed.
struct Fingerprint: Sendable {
    static let columns = 160
    static let rows = 100

    /// One shade per cell, top row first.
    let shades: [UInt8]
    /// The share of the picture that has something drawn on it.
    let detail: Double

    init?(_ image: CGImage) {
        var shades = [UInt8](repeating: 255, count: Self.columns * Self.rows)
        let drawn = shades.withUnsafeMutableBytes { bytes in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: Self.columns, height: Self.rows, bitsPerComponent: 8,
                    bytesPerRow: Self.columns, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: Self.columns, height: Self.rows))
            return true
        }
        guard drawn else { return nil }
        self.shades = shades
        detail = Self.detail(in: shades)
    }

    /// One flat color, such as a window that has not drawn anything yet.
    var isBlank: Bool {
        guard let darkest = shades.min(), let lightest = shades.max() else { return true }
        return lightest - darkest < 8
    }

    private static func detail(in shades: [UInt8]) -> Double {
        var darkest = [UInt8](repeating: .max, count: Tiles.count)
        var lightest = [UInt8](repeating: .min, count: Tiles.count)
        for (cell, shade) in shades.enumerated() {
            let tile = Tiles.tile(holding: cell)
            darkest[tile] = min(darkest[tile], shade)
            lightest[tile] = max(lightest[tile], shade)
        }
        return Tiles(marked: zip(darkest, lightest).map { $1 - $0 > 20 }).share
    }

    func changes(from other: Fingerprint) -> Tiles {
        var cells = [Int](repeating: 0, count: Tiles.count)
        // Plain indexes, because this runs for every pair of pictures and iterators are slow in debug builds.
        shades.withUnsafeBufferPointer { mine in
            other.shades.withUnsafeBufferPointer { theirs in
                var cell = 0
                while cell < mine.count {
                    if abs(Int(mine[cell]) - Int(theirs[cell])) > 20 { cells[Tiles.tile(holding: cell)] += 1 }
                    cell += 1
                }
            }
        }
        return Tiles(marked: cells.map { $0 >= 2 })
    }
}

/// Some of the 640 tiles a picture is split into.
struct Tiles: Sendable, Equatable {
    static let cellsAcross = 5
    static let columns = Fingerprint.columns / cellsAcross
    static let rows = Fingerprint.rows / cellsAcross
    static let count = columns * rows

    private(set) var marked: [Bool]

    init() { marked = [Bool](repeating: false, count: Self.count) }

    fileprivate init(marked: [Bool]) { self.marked = marked }

    static func tile(holding cell: Int) -> Int {
        cell / Fingerprint.columns / cellsAcross * columns + cell % Fingerprint.columns / cellsAcross
    }

    var share: Double { Double(marked.count { $0 }) / Double(Self.count) }

    mutating func insert(_ tile: Int) { marked[tile] = true }

    /// Marks every tile a box touches. The box runs from 0 to 1 with its origin at the top left.
    mutating func insert(_ box: CGRect) {
        let box = box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !box.isEmpty else { return }
        let lastColumn = min(Self.columns - 1, Int(box.maxX * CGFloat(Self.columns)))
        let lastRow = min(Self.rows - 1, Int(box.maxY * CGFloat(Self.rows)))
        for row in Int(box.minY * CGFloat(Self.rows))...lastRow {
            for column in Int(box.minX * CGFloat(Self.columns))...lastColumn { insert(row * Self.columns + column) }
        }
    }

    mutating func formUnion(_ other: Tiles) {
        for tile in 0..<Self.count where other.marked[tile] { marked[tile] = true }
    }

    func subtracting(_ other: Tiles) -> Tiles {
        var left = self
        for tile in 0..<Self.count where other.marked[tile] { left.marked[tile] = false }
        return left
    }

    /// Grows each group of touching tiles into the rectangle around it, so a video is covered
    /// even where part of its picture holds still.
    func filledToRectangles() -> Tiles {
        var filled = Tiles()
        var seen = Tiles()
        for start in 0..<Self.count where marked[start] && !seen.marked[start] {
            var (top, bottom, left, right) = (Self.rows, 0, Self.columns, 0)
            var waiting = [start]
            seen.insert(start)
            while let tile = waiting.popLast() {
                let (row, column) = (tile / Self.columns, tile % Self.columns)
                (top, bottom, left, right) = (min(top, row), max(bottom, row), min(left, column), max(right, column))
                for nextRow in max(0, row - 1)...min(Self.rows - 1, row + 1) {
                    for nextColumn in max(0, column - 1)...min(Self.columns - 1, column + 1) {
                        let next = nextRow * Self.columns + nextColumn
                        if marked[next], !seen.marked[next] {
                            seen.insert(next)
                            waiting.append(next)
                        }
                    }
                }
            }
            for row in top...bottom {
                for column in left...right { filled.insert(row * Self.columns + column) }
            }
        }
        return filled
    }
}
