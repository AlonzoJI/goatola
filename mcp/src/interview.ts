import type { Library } from "./library.ts";

export const heldBack =
  "This meeting is recording with a template that keeps Ask closed, such as a real interview. Its notes and transcript open here after recording stops.";

/**
 * SQL that is true for a meeting whose words must wait, and matches `isAskOpen` in GoatolaKit.
 *
 * A library the app has not updated yet has no ask_stays_closed column.
 */
export function isHeldBack(library: Library): string {
  const table = library.first<{ sql: string }>("SELECT sql FROM sqlite_master WHERE type = 'table' AND name = 'meetings'");
  const staysClosed = table?.sql.includes("ask_stays_closed") ? "meetings.ask_stays_closed" : "0";
  return `(meetings.status IN ('recording', 'interrupted') AND (${staysClosed} OR EXISTS (
    SELECT 1 FROM template_versions AS used WHERE used.template_id = meetings.template_id
      AND used.version = meetings.template_version AND used.ask_live = 0)))`;
}
