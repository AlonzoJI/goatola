/// Compares each look with the ones before it and says when the window has settled on something new.
struct ChangeSpotter {
    enum Finding {
        /// Still scrolling, animating or loading.
        case moving
        case same
        /// Worth reading the text to decide. `ignoring` covers a playing video or a ticking clock.
        case changed(ignoring: Tiles)
    }

    /// The smallest share of the window that counts. A cursor or a menu bar clock is well below it.
    static let smallestChange = 0.03
    private static let looksRemembered = 6
    private static let looksUntilBusy = 4

    private var previous: Fingerprint?
    private var judged: Fingerprint?
    private var recentMoves: [Tiles] = []

    mutating func look(at current: Fingerprint) -> Finding {
        defer { previous = current }
        guard let previous, let judged else { return .changed(ignoring: Tiles()) }

        let moved = current.changes(from: previous)
        recentMoves.append(moved)
        if recentMoves.count > Self.looksRemembered { recentMoves.removeFirst() }

        let busy = busyTiles
        guard moved.subtracting(busy).share <= Self.smallestChange else { return .moving }
        var ignored = busy
        ignored.formUnion(moved)
        let changed = current.changes(from: judged).subtracting(ignored)
        return changed.share >= Self.smallestChange ? .changed(ignoring: ignored) : .same
    }

    /// Call this once a change was saved or turned down, so the same picture is not judged again.
    mutating func settle(on fingerprint: Fingerprint) { judged = fingerprint }

    /// Tiles that change on most looks.
    private var busyTiles: Tiles {
        var busy = Tiles()
        for tile in 0..<Tiles.count where recentMoves.count(where: { $0.marked[tile] }) >= Self.looksUntilBusy {
            busy.insert(tile)
        }
        return busy.filledToRectangles()
    }
}
