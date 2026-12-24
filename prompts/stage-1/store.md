# store

Your folder: `Packages/GoatolaStore`

Read the spec sections Stack and data model, Transcription and Templates that learn.

## Build

- The spec's schema in SQLite through GRDB, with migrations from the first version
- `MeetingStore` from GoatolaKit, including live updates for the screens to watch
- Segments saved as they arrive. After a force quit, the meeting reopens with everything up to the last few seconds and is marked as interrupted
- Full-text search over titles, notes, transcript and screen text. Corrected text replaces the original in search
- Cleanup at launch and once a day. Delete audio and saved screens 7 days after the meeting, but keep any recording whose transcript has not finished. Never delete transcripts, notes or the text read from screens
- The four starting templates named in the spec's Scope table, each with a persona, your part, sections and whether Ask is live
- `KeyStore` backed by the Keychain

Store everything in the app's own Application Support folder. The database must allow another process to read while the app writes, because the MCP server will.

## Test

Migrations, a killed process mid-write, search after a correction, and cleanup at 6, 7 and 8 days including an unfinished transcript.
