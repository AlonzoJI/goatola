# Granola import

Adds your old Granola meetings to Goatola. It works in two steps, a Claude Code session that saves your meetings as files and a command that adds the files to Goatola's library.

## 1. Export from Granola

Open Claude Code with Granola connected, start it in your home folder and paste in all of `EXPORT.md`. It saves one file for each meeting in `~/Granola export/meetings`. Paste it again to pick up where it stopped.

Keep that folder outside this repository. The import refuses a folder that is inside any Git repository.

## 2. Add them to Goatola

From the repository, do a trial run first. It changes nothing and prints what would be added.

```sh
swift run --package-path Tools/GranolaImport granola-import ~/"Granola export/meetings"
```

If the counts look right, quit Goatola and add `--import`.

```sh
swift run --package-path Tools/GranolaImport granola-import ~/"Granola export/meetings" --import
```

It counts again on a copy, backs up the library and then adds the meetings. It prints counts and file names and never what a meeting says. When some files could not be read, it names them, adds the rest and ends with exit code 1.

You can run it as often as you like. A meeting that is already in Goatola is never added twice or replaced, so your edits stay. If a later export has a transcript, notes or a summary that was missing the first time, only that part is added. A meeting you deleted in Goatola comes back while its file is still in the folder.

When you are happy with the result, delete `~/Granola export`. It holds everything your meetings said.

## What you get

- There is no audio, so there is no play button
- Granola's summary becomes the note and what you typed follows it under My notes. It has no gray sentence next to the title because Granola does not write one
- Lines in the note do not lead to a place in the transcript, because Granola does not say where they came from
- A meeting with a transcript and no summary offers Write the note
- A transcript starts at 0:00 with the first words, whatever time the meeting was planned for
- If you ask Goatola who wrote the note, it says Granola

## Undo an import

The backup is named `Before Granola import` with the date and time. It is in `~/Library/Application Support/Goatola/Backups` and stays until you delete it. Going back to it also loses anything recorded since. Quit Goatola, then run this with the name of your backup.

```sh
cd ~/Library/"Application Support"/Goatola
rm goatola.sqlite goatola.sqlite-wal goatola.sqlite-shm
cp "Backups/Before Granola import 2026-12-24 153000.sqlite" goatola.sqlite
```

## File format

One JSON file for each meeting, directly inside the folder, with a name that ends in `.json`. Other files are ignored.

```json
{
  "id": "0b1c2d3e-1111-4222-8333-444455556666",
  "title": "Coffee with Ana",
  "start": "2026-09-14T15:00:00-04:00",
  "guests": [{ "name": "Ana Example", "email": "ana@example.com" }],
  "privateNotes": "- ask about rent\n  - and parking",
  "summary": "### Rent\n\n- It went up by 4%\n\n### Next steps\n\n- Send Ana the form",
  "transcript": [
    { "at": "15:02:10", "speaker": "me", "text": "How did the move go?" },
    { "at": "15:02:13", "speaker": "them", "text": "Better than I expected." }
  ]
}
```

| Key | Needed | Holds |
| --- | --- | --- |
| `id` | Yes | Granola's ID for the meeting, with letters, numbers, hyphens and underscores only. It must stay the same in every export |
| `start` | Yes | Date, time and time zone in ISO 8601 |
| `title` | No | Becomes Untitled meeting when it is missing |
| `guests` | No | `name`, `email` or both. Leave yourself out |
| `privateNotes` | No | What you typed, as Markdown |
| `summary` | No | Granola's summary, as Markdown |
| `transcript` | No | What was said, in order |

Leave out a key or use `null` when Granola has nothing for it.

For each turn in `transcript`, only `text` is needed.

- `speaker` is `me` for your microphone and `them` for everyone else. Any other label is kept in front of the words and counted as them
- `at` is a time of day in the time zone of `start`, or a full date and time. When it is missing or can't be read, the time is worked out from the number of words
