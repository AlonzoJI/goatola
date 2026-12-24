# import

Your folder: `Tools/GranolaImport`

Read the spec's Schema section.

## Build

- A command line tool that reads a folder of exported Granola meetings and adds them to Goatola's database through `GoatolaStore`
- Define one simple JSON format for the export folder and document it in the tool's README: ID, title, start, guests, private notes, summary and transcript
- Write a second prompt file, `Tools/GranolaImport/EXPORT.md`, that Jared can paste into a Claude Code session with Granola connected. It saves his meetings into that folder in batches and can pick up where it stopped. Do not read his meetings yourself
- Run it twice and get the same result with no duplicates
- A trial run that changes nothing and prints counts first. Back up the database before the real run
- Imported meetings have no audio, so they show no play button

Keep the export folder outside the repository.

## Test

Made-up exports with missing transcripts, repeated titles, odd characters and a broken file in the middle.
