import type { SQLInputValue } from "node:sqlite";
import { localTime, startOf } from "./dates.ts";
import { isHeldBack } from "./interview.ts";
import { type Library, PlainError } from "./library.ts";
import { clock, oneLine, paged, segments } from "./transcript.ts";
import { isVideo, videoLines, videoOf } from "./video.ts";

const meetingsPerPage = 20;
const matchesPerMeeting = 3;

export interface SearchInput {
  query?: string | undefined;
  from?: string | undefined;
  to?: string | undefined;
  folder_id?: string | undefined;
  only?: "meetings" | "videos" | undefined;
  page: number;
}

interface Found {
  id: string;
  title: string;
  started_at: string;
  status: string;
  folder: string | null;
  summary: string | null;
}

interface Marked {
  title: string;
  notes: string;
  transcript: string;
  screens: string;
}

export interface SearchResult {
  meetingCount: number;
  videoCount: number;
  pageCount: number;
  /** The meetings and videos on this page. */
  results: string[];
}

export function searchMeetings(library: Library, input: SearchInput): SearchResult {
  const conditions = ["1"];
  const values: SQLInputValue[] = [];
  const words = searchWords(input.query);
  if (words) {
    // The same rule the app uses. Quotes keep typed text from being read as a search command.
    // Even a match without its words would say what was asked.
    conditions.push(`NOT ${isHeldBack(library)}`);
    conditions.push("search MATCH ?");
    values.push(words.map((word) => `"${word.replaceAll('"', '""')}"*`).join(" "));
  }
  if (input.folder_id !== undefined) {
    if (!library.first("SELECT 1 FROM folders WHERE id = ?", input.folder_id)) {
      throw new PlainError("There is no folder with that ID. Use list_folders to see the folders.");
    }
    conditions.push("meetings.folder_id = ?");
    values.push(input.folder_id);
  }
  const video = isVideo(library, "meetings.id");
  if (input.only) conditions.push(input.only === "videos" ? video : `NOT ${video}`);
  const from = input.from && startOf(input.from);
  const until = input.to && startOf(input.to, 1);
  if (from && until && from >= until) {
    throw new PlainError("The from date is after the to date. Swap them, then try again.");
  }
  if (from) {
    conditions.push("meetings.started_at >= ?");
    values.push(from);
  }
  if (until) {
    conditions.push("meetings.started_at < ?");
    values.push(until);
  }

  const source = `${words ? "search JOIN meetings ON meetings.id = search.meeting_id" : "meetings"}`;
  const where = `WHERE ${conditions.join(" AND ")}`;
  const { total, videoCount } = library.first<{ total: number; videoCount: number }>(
    `SELECT count(*) AS total, count(CASE WHEN ${video} THEN 1 END) AS videoCount FROM ${source} ${where}`,
    ...values,
  ) ?? { total: 0, videoCount: 0 };
  const found = library.all<Found & Partial<Marked>>(
    `SELECT meetings.id, meetings.title, meetings.started_at, meetings.status, folders.name AS folder,
        json_extract(coalesce(notes.edited_json, notes.enhanced_json), '$.summary') AS summary
     FROM ${source}
     LEFT JOIN folders ON folders.id = meetings.folder_id
     LEFT JOIN notes ON notes.meeting_id = meetings.id
     ${where} ORDER BY meetings.started_at DESC, meetings.id LIMIT ? OFFSET ?`,
    ...values, meetingsPerPage, (input.page - 1) * meetingsPerPage,
  );

  return {
    meetingCount: total - videoCount,
    videoCount,
    pageCount: Math.ceil(total / meetingsPerPage),
    results: found.map((meeting) => {
      const lines = [`Title: ${oneLine(meeting.title)}`, `ID: ${meeting.id}`];
      const watched = videoOf(library, meeting.id);
      if (watched) lines.push(...videoLines(watched));
      lines.push(`${watched ? "Added" : "Date"}: ${localTime(meeting.started_at)}`);
      if (meeting.folder !== null) lines.push(`Folder: ${oneLine(meeting.folder)}`);
      if (meeting.status === "recording") lines.push("Recording now");
      if (meeting.summary) lines.push(`Summary: ${oneLine(meeting.summary)}`);
      if (words) lines.push(...matches(library, meeting.id, words).map((match) => `- ${match}`));
      return lines.join("\n");
    }),
  };
}

function searchWords(query: string | undefined): string[] | undefined {
  if (query === undefined || query.trim() === "") return undefined;
  const words = query.split(/\s+/).filter((word) => /[\p{L}\p{N}]/u.test(word));
  if (words.length === 0) throw new PlainError("The search needs at least one letter or number.");
  return words;
}

/** The lines that hold the most of the words, in reading order. */
function matches(library: Library, meetingID: string, words: string[]): string[] {
  const row = library.first<Marked>(
    `SELECT highlight(search, 1, char(2), char(3)) AS title, highlight(search, 2, char(2), char(3)) AS notes,
        highlight(search, 3, char(2), char(3)) AS transcript, highlight(search, 4, char(2), char(3)) AS screens
     FROM search WHERE search MATCH ? AND meeting_id = ?`,
    words.map((word) => `"${word.replaceAll('"', '""')}"*`).join(" "), meetingID,
  );
  if (!row) return [];

  const notes = markedLines(row.notes).map(({ text }) => ({ text, where: () => "Notes" }));
  const transcript = markedLines(row.transcript);
  const spoken = transcript.length > 0 ? segments(library, meetingID) : [];
  const { pageOfSegment } = paged(spoken);
  const heard = transcript.map(({ number, text }) => ({
    text,
    where: () => {
      const segment = spoken[number];
      return segment ? `Transcript at ${clock(segment.start_ms)}, page ${pageOfSegment[number]}` : "Transcript";
    },
  }));
  const seen = markedLines(row.screens).map(({ text }) => ({ text, where: () => "Text on screen" }));

  const lines = [...notes, ...heard, ...seen];
  const wanted = words.map(plain);
  const counts = lines.map(({ text }) => wanted.filter((word) => plain(text).includes(word)).length);
  const most = Math.max(0, ...counts);
  return lines
    .filter((_, index) => counts[index] === most)
    .slice(0, matchesPerMeeting)
    .map(({ text, where }) => `${where()}: ${snippet(text)}`);
}

function plain(text: string): string {
  return text.replace(/[\u0002\u0003]/g, "").normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
}

function markedLines(column: string): { number: number; text: string }[] {
  return column.split("\n").map((text, number) => ({ number, text })).filter(({ text }) => text.includes("\u0002"));
}

/** Up to 160 characters around the first match, without the marks. */
function snippet(line: string): string {
  const before = [...line.slice(0, line.indexOf("\u0002"))].length;
  const letters = [...line.replace(/[\u0002\u0003]/g, "")];
  if (letters.length <= 160) return letters.join("");
  const start = Math.min(Math.max(0, before - 60), letters.length - 160);
  return (start > 0 ? "…" : "") + letters.slice(start, start + 160).join("") + (start + 160 < letters.length ? "…" : "");
}
