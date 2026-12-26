import { localTime } from "./dates.ts";
import { heldBack, isHeldBack } from "./interview.ts";
import { type Library, PlainError } from "./library.ts";
import { clock, oneLine } from "./transcript.ts";
import { attachedVideos, videoLines, videoOf } from "./video.ts";

/** Written by the app as JSON. See Notes.swift in GoatolaKit. */
interface RawNotes {
  lines: { text: string; indent: number }[];
}

interface NoteDocument {
  summary: string;
  blocks: {
    author: "user" | "ai";
    kind: "heading" | "line" | "nextStep";
    text: string;
    indent: number;
    owner?: string;
    isDone: boolean;
  }[];
}

interface MeetingRow {
  title: string;
  started_at: string;
  ended_at: string | null;
  status: string;
  folder: string | null;
  raw_json: string | null;
  enhanced_json: string | null;
  edited_json: string | null;
}

const statusText: Record<string, string> = {
  recording: "Recording now, so the notes and transcript may still change",
  interrupted: "The recording was cut off. Everything saved before that is here",
  transcribing: "Recording has stopped and the transcript is being finished",
  transcribed: "The transcript is complete and no finished note has been written yet",
  writing: "The finished note is being written",
  finished: "Finished",
  noteFailed: "The finished note could not be written. The raw notes and transcript are safe",
};

/** Also refuses a real interview that is still going on, so nobody can be fed answers during one. */
export function requireMeeting(library: Library, meetingID: string): { status: string } {
  const meeting = library.first<{ status: string; held_back: number }>(
    `SELECT status, ${isHeldBack(library)} AS held_back FROM meetings WHERE id = ?`,
    meetingID,
  );
  if (!meeting) throw new PlainError("There is no meeting or video with that ID. Use search_meetings to find it.");
  if (meeting.held_back) throw new PlainError(heldBack);
  return meeting;
}

export function meetingText(library: Library, meetingID: string): string {
  requireMeeting(library, meetingID);
  const [meeting] = library.all<MeetingRow>(
    `SELECT meetings.title, started_at, ended_at, status, folders.name AS folder, raw_json, enhanced_json, edited_json
     FROM meetings LEFT JOIN folders ON folders.id = meetings.folder_id
     LEFT JOIN notes ON notes.meeting_id = meetings.id WHERE meetings.id = ?`,
    meetingID,
  );
  if (!meeting) throw new Error("The meeting vanished inside one view of the library");

  const lines = [`Title: ${oneLine(meeting.title)}`];
  const video = videoOf(library, meetingID);
  if (video) {
    // A video starts when it was added and ends after its length, so its end is not a time when anything happened.
    lines.push(...videoLines(video), `Added: ${localTime(meeting.started_at)}`);
    if (meeting.ended_at !== null) {
      lines.push(`Length: ${clock(Date.parse(meeting.ended_at) - Date.parse(meeting.started_at))}`);
    }
  } else {
    lines.push(`Date: ${localTime(meeting.started_at)}`);
    if (meeting.ended_at !== null) lines.push(`Ended: ${localTime(meeting.ended_at)}`);
  }
  if (meeting.folder !== null) lines.push(`Folder: ${oneLine(meeting.folder)}`);
  lines.push(`Status: ${statusText[meeting.status] ?? meeting.status}`);

  const raw = meeting.raw_json === null ? [] : (JSON.parse(meeting.raw_json) as RawNotes).lines;
  lines.push("", "# Raw notes, as typed", "");
  lines.push(...(raw.length > 0 ? raw.map((line) => bullet(line.indent, line.text)) : ["Nothing was typed."]));

  const best = meeting.edited_json ?? meeting.enhanced_json;
  lines.push("", `# Finished notes${meeting.edited_json === null ? "" : ", with later edits"}`, "");
  lines.push(...(best === null ? ["There is no finished note yet."] : finishedNote(JSON.parse(best) as NoteDocument)));

  const attached = attachedVideos(library, meetingID);
  if (attached.length > 0) {
    lines.push("", "# Videos attached as background", "", "Nothing in these videos was said in this meeting.");
    for (const { id, title, ...video } of attached) {
      lines.push("", `Title: ${oneLine(title)}`, `ID: ${id}`, ...videoLines(video));
    }
  }
  return lines.join("\n");
}

function finishedNote(note: NoteDocument): string[] {
  const lines = note.summary === "" ? [] : [oneLine(note.summary), ""];
  for (const block of note.blocks) {
    switch (block.kind) {
      case "heading":
        lines.push(`## ${oneLine(block.text)}`);
        break;
      case "line":
        lines.push(bullet(block.indent, block.text));
        break;
      case "nextStep": {
        const owner = block.owner ? ` (${oneLine(block.owner)})` : "";
        lines.push(bullet(block.indent, `[${block.isDone ? "x" : " "}] ${block.text}${owner}`));
      }
    }
  }
  return lines;
}

function bullet(indent: number, text: string): string {
  return `${"  ".repeat(indent)}- ${oneLine(text)}`;
}
