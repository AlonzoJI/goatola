import type { Library } from "./library.ts";
import { oneLine } from "./transcript.ts";

/** A video is a meeting with a row in the videos table. */
interface Video {
  channel: string;
  url: string;
}

interface AttachedVideo extends Video {
  id: string;
  title: string;
}

/** A library the app has not updated yet has no video tables. */
function hasVideos(library: Library): boolean {
  return library.first("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'videos'") !== undefined;
}

/** SQL that is 1 when the ID in this column belongs to a video and 0 when it belongs to a meeting. */
export function isVideo(library: Library, column: "meetings.id" | "segments.meeting_id"): string {
  return hasVideos(library) ? `(${column} IN (SELECT meeting_id FROM videos))` : "0";
}

export function videoOf(library: Library, meetingID: string): Video | undefined {
  if (!hasVideos(library)) return undefined;
  return library.first<Video>("SELECT channel, url FROM videos WHERE meeting_id = ?", meetingID);
}

/** The videos attached to a meeting, in the order they were attached. */
export function attachedVideos(library: Library, meetingID: string): AttachedVideo[] {
  if (!hasVideos(library)) return [];
  return library.all<AttachedVideo>(
    `SELECT meetings.id, meetings.title, videos.channel, videos.url FROM context_videos
     JOIN videos ON videos.meeting_id = context_videos.video_meeting_id
     JOIN meetings ON meetings.id = videos.meeting_id
     WHERE context_videos.meeting_id = ? ORDER BY context_videos.rowid`,
    meetingID,
  );
}

export function videoLines({ channel, url }: Video): string[] {
  return ["Kind: Video", `Channel: ${oneLine(channel)}`, `Link: ${oneLine(url)}`];
}
