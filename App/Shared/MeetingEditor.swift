import GoatolaKit

/// Changes saved meetings one at a time, so a new title and a new status never overwrite each other.
/// After a meeting is created, every change to it goes through here.
actor MeetingEditor {
    private let store: any MeetingStore
    private var last: Task<Void, Never>?

    init(store: any MeetingStore) { self.store = store }

    /// Pass nil to leave the guests alone.
    @discardableResult
    func change(
        _ meetingID: String, guests: [Guest]? = nil, _ body: @escaping @Sendable (inout Meeting) -> Void
    ) async throws -> Meeting {
        let task = Task { [store, last] in
            await last?.value
            guard var meeting = try await store.detail(meetingID)?.meeting else { throw StoreError.notFound(meetingID) }
            body(&meeting)
            try await store.save(meeting, guests: guests)
            return meeting
        }
        last = Task { _ = await task.result }
        return try await task.value
    }
}
