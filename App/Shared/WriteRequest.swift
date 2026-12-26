import GoatolaKit

extension NoteRequest {
    /// Everything a model gets to write one note, whether for the first time or again.
    init(_ detail: MeetingDetail, template: TemplateVersion, files: [TemplateFile]) {
        self.init(
            title: detail.meeting.title, startedAt: detail.meeting.startedAt, guests: detail.guests,
            raw: detail.notes?.raw ?? RawNotes(), segments: detail.segments, screens: detail.screens,
            template: template, files: files, myPart: detail.meeting.myPart, video: detail.video,
            contextVideos: detail.contextVideos)
    }
}
