import type { Library } from "./library.ts";
import { isVideo } from "./video.ts";

/** About 5,000 tokens, which is under the size where Claude Code warns about a long reply. */
export const pageLength = 20_000;

export interface Segment {
  speaker: "Me" | "Them" | "Video";
  start_ms: number;
  text: string;
}

/** The same order the search index uses, so line 12 of a match is the 12th segment. */
export function segments(library: Library, meetingID: string): Segment[] {
  return library.all<Segment>(
    `SELECT CASE WHEN ${isVideo(library, "segments.meeting_id")} THEN 'Video' WHEN source = 'mic' THEN 'Me' ELSE 'Them' END AS speaker,
        start_ms, coalesce(corrected_text, text) AS text
     FROM segments WHERE meeting_id = ? ORDER BY start_ms, id`,
    meetingID,
  );
}

export interface Pages {
  pages: string[];
  /** The page each segment starts on, counted from 1. */
  pageOfSegment: number[];
}

/** Fills each page in order, so lines added during a recording only change the end. */
export function paged(segments: Segment[]): Pages {
  const pages: string[] = [];
  const pageOfSegment: number[] = [];
  let page = "";
  for (const segment of segments) {
    const start = `[${clock(segment.start_ms)}] ${segment.speaker}: `;
    const pieces = split(oneLine(segment.text), pageLength - start.length);
    for (const [index, piece] of pieces.entries()) {
      const line = start + piece;
      if (page !== "" && page.length + 1 + line.length > pageLength) {
        pages.push(page);
        page = "";
      }
      page += page === "" ? line : `\n${line}`;
      if (index === 0) pageOfSegment.push(pages.length + 1);
    }
  }
  if (page !== "") pages.push(page);
  return { pages, pageOfSegment };
}

function split(text: string, length: number): string[] {
  const pieces: string[] = [];
  let start = 0;
  do {
    let end = start + length;
    // Keeps the two halves of an emoji together.
    if (/[\uD800-\uDBFF]/.test(text.charAt(end - 1))) end -= 1;
    pieces.push(text.slice(start, end));
    start = end;
  } while (start < text.length);
  return pieces;
}

/** Line breaks would let one line pass for another speaker's. */
export function oneLine(text: string): string {
  return text.split(/[\r\n\v\f\u0085\u2028\u2029]+/).filter(Boolean).join(" ");
}

export function clock(ms: number): string {
  const seconds = Math.floor(ms / 1_000);
  const pad = (value: number) => String(value).padStart(2, "0");
  const [hours, minutes] = [Math.floor(seconds / 3_600), Math.floor(seconds / 60) % 60];
  return hours > 0 ? `${hours}:${pad(minutes)}:${pad(seconds % 60)}` : `${pad(minutes)}:${pad(seconds % 60)}`;
}
