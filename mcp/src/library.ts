import { existsSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { constants, DatabaseSync, type SQLInputValue } from "node:sqlite";

export const standardLibrary = join(homedir(), "Library/Application Support/Goatola/goatola.sqlite");

/** A problem whose message is safe and useful to show. It never holds anything from a meeting. */
export class PlainError extends Error {}

export interface Library {
  all<Row>(sql: string, ...values: SQLInputValue[]): Row[];
  first<Row>(sql: string, ...values: SQLInputValue[]): Row | undefined;
}

/**
 * Runs some reads against one unchanging view of the library, even while the app is recording.
 *
 * Two separate locks keep this from changing anything. SQLite opens the file read-only, and the
 * authorizer refuses to prepare any statement that does more than read.
 */
export function readLibrary<Value>(path: string, read: (library: Library) => Value): Value {
  if (!existsSync(path)) {
    throw new PlainError("There is no Goatola library on this Mac yet. Open Goatola once, then try again.");
  }
  let db: DatabaseSync | undefined;
  try {
    db = openReadOnly(path);
    const open = db;
    // The first read fixes the view, so a page and its page count always agree.
    open.exec("BEGIN");
    return read({
      all: <Row>(sql: string, ...values: SQLInputValue[]) => open.prepare(sql).all(...values) as Row[],
      first: <Row>(sql: string, ...values: SQLInputValue[]) => open.prepare(sql).get(...values) as Row | undefined,
    });
  } catch (error) {
    throw explained(error);
  } finally {
    db?.close();
  }
}

export function openReadOnly(path: string): DatabaseSync {
  const db = new DatabaseSync(path, { readOnly: true, timeout: 5_000 });
  db.setAuthorizer((action, name) => (isRead(action, name) ? constants.SQLITE_OK : constants.SQLITE_DENY));
  return db;
}

function isRead(action: number, name: string | null): boolean {
  switch (action) {
    case constants.SQLITE_SELECT:
    case constants.SQLITE_READ:
    case constants.SQLITE_FUNCTION:
    case constants.SQLITE_TRANSACTION:
      return true;
    case constants.SQLITE_PRAGMA:
      // Full-text search asks for this to notice changes made by the app.
      return name === "data_version";
    default:
      return false;
  }
}

/** Numbers SQLite uses for its own errors. The upper bits hold extra detail. */
const busy = 5;
const cannotOpen = 14;

function explained(error: unknown): unknown {
  if (!(error instanceof Error) || !("errcode" in error) || typeof error.errcode !== "number") return error;
  switch (error.errcode & 0xff) {
    case busy:
      return new PlainError("Goatola is busy with its library. Try again in a moment.");
    case cannotOpen:
      return new PlainError("The Goatola library could not be opened. Open Goatola once, then try again.");
    default:
      console.error(`SQLite error ${error.errcode}`);
      return new PlainError(
        "The Goatola library could not be read. It may be from a different version of Goatola, or not finished being set up. Open Goatola, then try again.",
      );
  }
}
