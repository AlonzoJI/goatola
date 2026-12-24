# Stage 0: foundation

One agent, working alone in the main folder. Every later agent builds on this, so keep it small and exact. Start in plan mode and show Jared the public types before you write them.

Read all of `docs/SPEC.md`.

## Build

1. `project.yml` for XcodeGen. One macOS 26 menu bar app called Goatola with a main window. Use folder globs so a new file never needs a project edit. Include every permission text the spec names, written for a person to read.
2. An empty Swift package for each folder in the `AGENTS.md` layout, already linked to the app, so later agents never touch `project.yml`.
3. `Packages/GoatolaKit` with no dependencies:
   - Types for everything in the spec's schema, plus note blocks marked `user` or `ai` with their segment IDs
   - The recorder events from the spec's JSON examples, as Swift values
   - Protocols: `MeetingRecorder`, `MeetingStore`, `CalendarReader`, `NoteWriter`, `MarkdownExporter`, `WindowWatcher`, `TranscriptCorrector`, `AskAgent`, `TemplateLearner`, `KeyStore`
   - A working fake for each protocol
   - One sample meeting that matches the "Mock product case" screens in `design/pictures/`, with about 100 segments. Invent all of it. Never use a real meeting
4. `make check`, which builds the app and runs every package's tests, and `make run`, which builds and opens the app. Both take a build folder from the environment.
5. Signing. Look for an Apple Development certificate and use it for every build so macOS does not ask for permissions again each time. If there is none, tell Jared how to add his Apple Account in Xcode.

## Done when

`make check` passes and `make run` opens an empty window with a menu bar icon. Then show Jared the GoatolaKit types once more. When he agrees, commit everything to `main`.
