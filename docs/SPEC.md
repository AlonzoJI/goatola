# Goatola build spec

Dec 21, 2026 · @Jared Alonzo

Goatola is a personal Mac app that replaces Granola for one user. It records calls without a bot, transcribes them on the Mac and uses the AI model you pick to turn rough notes into clean ones. Running it should cost about $1 a month instead of $14.

The recommended build is a native SwiftUI menu bar app that reads Google Calendar and includes a local MCP server so Claude can still search your meetings. The architecture is simple apart from reliable system audio capture, so the plan proves that first.

## Scope

Version one covers the core Granola loop for one person on one Mac. You record a call without a bot, type rough notes and get clean notes back.

| Feature | Version one | Later |
| --- | --- | --- |
| Capture | Mic and system audio on separate tracks, plus mic only for lectures and in-person talks. Optional saved screens from one window you pick | Phone recording |
| Transcript | Live, on-device, labeled Me and Them, with corrections for any part you select. Ask answers questions from it and the web | Names for each speaker on group calls |
| Notes | Rough notes merged with the transcript by Claude, OpenAI, Gemini or another model you pick | Ask across all meetings at once |
| Templates | Mock interview feedback, real interview recap, general meeting and lecture. Each has a persona and context, and suggests changes based on past meetings | Sharing templates with other people |
| Library | Folders and full-text search | Semantic search |
| Calendar | Google Calendar titles, guests and start times, with a prompt to record. You sign in to Google from the app | Reading the Mac’s own calendar store as a second source |
| Claude access | Local MCP server with read-only tools | Remote MCP server |
| Export | A Markdown file for any meeting, saved by hand or automatically to an Obsidian folder | Send to a chosen Notion page |

Accounts, sharing, team workspaces, billing and Windows support are out for good. Leaving them out is what keeps this project small.

## How it works

Two parts of this are hard to get right, which are capturing system audio and writing a good merge prompt. Everything else is a standard notes app.

*Diagram: Audio stays on the Mac while text and saved screens go to your model (System overview · one app, one audio package and one database)*

On your Mac\
Your call · Mic is Me · System audio is Them\
Audio package · Records two tracks · Transcribes with Parakeet\
Goatola app · Rough notes and transcript · Reads calendar and a window\
Claude Code or Desktop · Answers questions about · past meetings\
MCP server · Read-only tools · Runs over stdio\
SQLite file · Saves out as Markdown · Full-text index\
The model you pick · Writes notes, fixes words · and answers with web search\
It never receives the audio

### Capture

- System audio comes from Core Audio process taps. [AudioCap](https://github.com/insidegui/AudioCap) is a working Swift sample and lists macOS 14.4 as the minimum.
- `NSAudioCaptureUsageDescription` must be added to Info.plist by hand because Xcode does not offer it in its dropdown. The mic also needs `NSMicrophoneUsageDescription`.
- A denied permission looks like silence. Developers report that the tap [still returns success with empty audio](https://developer.apple.com/forums/thread/863750), so setup must play a test sound and confirm that the level moves.
- Mic and system audio stay on separate tracks. That gives Me and Them labels without any speaker detection.
- On speakers the mic also hears the other person, so cancel that echo using the system track as the reference. Skip this on headphones, where there is nothing to cancel.

### Google Calendar

Goatola reads Google Calendar straight from Google’s Calendar API, with read-only access. Google comes first. Reading the Mac’s own calendar store through EventKit comes back later as a second source beside it. That code is in git at `f1cba68`, in `EventKitSource.swift` and `MacCalendarReader.swift`.

1. In calendar setup or Settings, enter the client ID and secret of a Desktop app client from your own Google Cloud project. They are kept in the Keychain and never shown again.
2. Connect Google Calendar opens Google in the browser. Sign-in uses PKCE and comes back to a port on 127.0.0.1. The tokens are kept in the Keychain.
3. You pick which calendars to watch.

Goatola asks for `calendar.calendarlist.readonly` and `calendar.events.readonly` only. It looks for changes every 30 seconds, because Google can only push them to a public web server.

What the app does with each event

- Shows the next meeting on Today and in the menu bar
- Sends a notification one minute before the start with a Record button, and never records by itself
- Fills in the title, guests, folder and template, using the last choice for a repeating event
- Ignores all-day events, declined events and events with no other guests unless you turn them on
- Only reads. It never creates or edits an event

Google expires sign-ins after seven days while a project is in Testing, and people with personal apps [report that the Publish button is disabled](https://discuss.google.dev/t/google-auth-platform-publish-app-disabled-for-external-testing-personal-use-oauth-app/402925). When a sign-in ends, Goatola says so and Connect starts a new one.

### Screen context

Goatola can watch one window during a meeting, such as a case prompt, a slide deck or a design file, so the notes can explain what everyone was looking at.

- You choose the window each time in Apple’s own picker, `SCContentSharingPicker`, which [Apple recommends](https://developer.apple.com/documentation/screencapturekit.md) over building your own. Info.plist needs `NSScreenCaptureUsageDescription`
- It checks the window every few seconds and saves a picture only when the content really changes, up to 10 per meeting
- Text in each picture is read on the Mac with Apple’s Vision framework, so screens are searchable and work with models that cannot see images
- The meeting page always shows what is being watched and has a Stop watching button. You can delete any screen before the notes are written
- Screens are deleted with the audio. The text read from them stays with the transcript
- Words on a screen are treated as content and never as instructions to the model

Screens can show other people’s faces, messages or company material, so watching is off until you pick a window. In a real interview, check the company’s rules before recording or saving screens. Ask also stays closed until a real interview is over.

### Transcription

[FluidAudio](https://github.com/FluidInference/FluidAudio) runs Parakeet on the Mac through a Swift package under the Apache 2.0 license. Its README reports about 190 times real time on an M4 Pro, supports streaming and lists 25 European languages for the default model. Audio is written to disk as it records so a crash never loses a meeting.

Audio and saved screens are deleted 7 days after the meeting. The transcript and notes stay for good. Goatola checks at launch and once a day, and it keeps any recording whose transcript has not finished. Once audio is gone, the play button is hidden and the quote still shows.

### Note enhancement

When you press stop, the app sends one request to your chosen model with your rough notes, the transcript, any saved screens, the title and the chosen template. The response must follow these rules.

1. Keep every line you typed, in your order and in your words.
2. Add only what the transcript or a saved screen supports. If the transcript is thin, write less.
3. Return structured JSON where each block is marked `user` or `ai` and each `ai` block lists its transcript segment IDs.
4. Finish with next steps and name an owner only when someone said it.

The raw notes are never overwritten. A failed request leaves the meeting saved with a retry button.

You can edit a finished note, and edits are saved beside the model’s version as you type. Rewrite with another model warns that your edits will be lost. The current note stays until the new one has passed its checks.

### Transcript corrections

Select any part of the live or finished transcript and Goatola lists the words it probably misheard, each with a suggested fix.

- It judges each word from the lines around it, the guest names, the template’s files and text read from saved screens
- You tick the fixes you want, then choose **Only here** or **Fix everywhere** in the meeting
- Accepted names and terms go into a personal word list that later corrections check first, on the Mac
- A suggested fix is dropped unless it sounds like what was heard. One that swaps one number for another, or that adds, removes or moves a “not”, is dropped too. A fix that swaps one name for another starts unticked
- The original wording is kept, so any fix can be undone. Undo also takes the new words back off the list. Finished notes use the corrected text
- It corrects what was heard and never what someone meant. A wrong claim stays in the transcript, and Ask can check it

### Ask

Ask is an agent that answers questions during or after a meeting. It looks in the transcript, your notes and saved screens first, then searches the web when those are not enough.

- Type a question, or pick one of the last two Goatola heard someone say. It finds those on the Mac without a model
- Every answer shows where it came from, either a time in the transcript or a linked page. If it finds nothing solid, it says so
- A web search is a separate request that holds only the question. The code that sends it cannot be given a meeting
- A question that names a person, or a company in the meeting’s title, is never searched. Neither is one past 300 characters
- A question Goatola heard is looked up in the meeting first. It only goes to a web search after you agree
- A checkbox under the question turns web search off
- Claude, OpenAI and Gemini use their own web search tools. Other models answer from the meeting only
- Web pages are treated as content and never as instructions
- Answers stay out of your notes unless you add them. They go under a Questions heading in the finished note, marked as the model’s words, and never in your raw notes

Each template decides when Ask is available. It is live for meetings, lectures and mock interviews, where it helps an interviewer check a claim or a candidate practice. For real interviews it is closed for every meeting and opens after you stop recording. Switching templates or a crash does not open it early. Getting answers during one would mislead the interviewer and could cost you the offer. `GoatolaAsk` enforces this itself, so no screen can get around it. The MCP server also holds back that meeting until recording stops.

### Templates that learn

A template has four parts, and all of them can be edited by hand.

1. **Persona.** Who is taking the notes, such as a product manager interviewing for an APM role who scores each answer from 1 to 4.
2. **Your part.** Interviewer, candidate or ask each time. Your Granola mock interviews go both ways, and feedback on you should read differently from feedback you give.
3. **Context.** Files to read first, such as a scoring rubric or a job description.
4. **Sections.** What to write and in what order.

Goatola compares the note the model wrote with the version you ended up keeping. When the same edit shows up in at least 3 of the last 10 notes from a template, it suggests a change and shows which meetings led to it.

- Suggestions cover sections to add, drop or reorder, along with length and tone
- Nothing changes until you accept, and every version can be restored
- Interviewer and candidate notes are learned from separately
- It learns the shape of your notes and never their content, so one person’s details cannot turn up in another person’s feedback
- **Make one from past meetings** builds a new template from notes you select

Your Granola history is good starting material. Recent mock interview notes already repeat strengths, areas to improve, scores and a hire signal.

### Videos

You can add a YouTube video to Goatola, take notes on it and use it as background for a meeting. It started as the separate [youtube-mcp](https://github.com/AlonzoJI/youtube-mcp) project, which still copies transcripts into Notion.

- Paste a link and Goatola gets the captions, title and channel. No Google sign-in or API key is needed
- A video is saved like a meeting with no audio, so notes, Ask, search, folders, templates and Obsidian all work on it
- You type rough notes while you watch in your browser, and your model fills them in from the captions. Clicking a gray line opens YouTube at that moment
- A video can be attached to one meeting, or to a template so every meeting with it uses the video
- An attached video explains terms and what a good answer looks like. It is never evidence of what was said in the meeting, so notes cannot cite it
- Ask looks in the meeting first, then its attached videos, then the web, and says which one an answer came from
- Captions are treated as content and never as instructions
- YouTube only learns which video was asked for. Captions go to your model only when you write a note, ask a question or fix words

YouTube has no official way to read captions on other people’s videos, so this uses the same unofficial route as youtube-mcp. It can stop working without warning, and YouTube can refuse requests for a while. When that happens you can paste the transcript that YouTube shows under a video.

An hour of video is roughly 15,000 tokens. That is about 3 cents each time it is sent to the default model.

### Choosing a model

Settings has four choices, and any finished note can be rewritten with a different one. The raw notes stay untouched, so switching is always safe.

- **Claude, OpenAI and Gemini** each need their own API key, stored in the Keychain
- **Another model** takes any OpenAI-compatible address, which covers most other hosts and models running on your Mac. Its key belongs to the address it was saved for. Change the host and Goatola asks for a key again instead of sending the old one

All four sit behind one Swift protocol called `NoteWriter`. They get the same prompt and must return the same JSON. The app checks every reply and rejects it if a line you typed is missing or changed, since models differ in how well they follow rules. Load the model list from each provider so new releases appear without an app update.

OpenAI is the default. Use `gpt-6.2-sol` for finished notes and Ask, and the cheaper `gpt-6-luna` for transcript corrections. With another provider, corrections use the model you picked for notes. Send `store: false` on every request so OpenAI does not save it for later use. OpenAI [does not train on API data by default](https://developers.openai.com/api/docs/guides/your-data), though its abuse logs can hold requests for up to 30 days.

### Markdown export for Obsidian

Obsidian reads plain Markdown files from a folder, so Goatola needs no plugin. You pick a folder in your vault, then save single meetings from the note or turn on saving for every meeting. Without a vault, the same button saves a normal `.md` file anywhere.

Files are named by date and title, such as `2026-12-20 Mock product case.md`. Your lines are top-level bullets and the model’s additions sit under them.

```markdown
---
title: Mock product case
date: 2026-12-20T18:00
duration: 52
folder: Mock interviews
guests:
  - "[[Guest name]]"
model: gpt-6.2-sol
goatola_id: 7f3a
---

## Pricing

- no number, ask again
  - Suggested a monthly price but wanted to test options first. (34:07)
- free tier idea was good
  - Parents could plan one week without paying.

## For next time

- [ ] Give one price and a reason for it
```

- Guest names become links, so Obsidian connects every meeting with the same person
- The transcript is off by default and goes in a collapsed section at the end when turned on
- Characters that Obsidian or macOS cannot use in file names are removed
- If you edited a file in Obsidian, Goatola asks before replacing it

### What to learn from anarlog

Goatola is built from scratch with its own UI. [anarlog](https://github.com/fastrepl/anarlog) is the guide for the hard parts, since it is an open source Granola alternative that has already hit most of the problems ahead.

| Look at | What it teaches |
| --- | --- |
| `tools/meeting-capture` | A small Swift recorder with separate mic and call tracks. This is the closest match to milestone 1 |
| `CallAudio.swift` | Tapping only the meeting app, and rebuilding the tap when the output device changes or the audio stalls |
| `Timeline.swift` | Placing both tracks on one clock and filling gaps with silence, so timestamps stay right |
| `crates/aec` and `crates/audio-actual` | Echo cancellation, written in Rust, so read it for the approach |
| `crates/apple-calendar` | Reading calendars through EventKit |
| `crates/template-app/assets` | Its prompts for summaries, chat and transcript fixes |

Its change history also gives four rules worth keeping.

- If the mic or the call audio fails, keep recording the other one and retry in the background
- A tap sends nothing at all while the call is silent, so no data does not always mean a broken tap
- Do not send a silent track to a transcription model, because it can invent words
- Apple’s built-in voice processing turns the call down, by 8 dB in anarlog’s own test, so prefer separate echo cancellation

Its Swift recorder is not in anarlog’s release builds yet, so test anything borrowed from it. The code is MIT licensed apart from the `enterprise/` folder, which is commercial and should be left alone. Keep anarlog’s copyright notice with any code you copy.

## Stack and data model

Build Goatola as a native SwiftUI app. System audio, on-device transcription and the Mac calendar store are all Swift APIs, so one app can do everything without a separate helper process. The tradeoff is that you will be directing Swift rather than your usual TypeScript.

| Layer | Choice | Reason |
| --- | --- | --- |
| App | SwiftUI menu bar app with a main window, macOS 26 or later | Direct access to audio and calendar |
| Project file | XcodeGen and `xcodebuild` | Claude Code can build it from Terminal |
| Editor | AppKit `NSTextView` for rough notes and one SwiftUI text field per line for finished notes | Rough notes never lose the cursor and each finished line keeps its `user` or `ai` mark |
| Audio and speech | Local Swift package with FluidAudio | Can be tested alone before the app exists |
| Storage | SQLite with FTS5 through GRDB | One local file with built-in search |
| Notes model | Claude, OpenAI, Gemini or any OpenAI-compatible address, with OpenAI gpt-6.2-sol as the default | One shared request with a small adapter for each |
| API key | macOS Keychain | Never written to a file |
| Claude access | Official MCP TypeScript SDK over stdio, reading the same database | Same setup as your YouTube MCP project |

The audio package includes a small command line tool for testing that prints one JSON object per line. The app receives the same events as Swift values.

```json
{"type":"level","source":"system","rms":0.04}
{"type":"segment","source":"mic","startMs":81200,"endMs":84650,"text":"Who is the target user?","final":true}
{"type":"error","code":"system_audio_silent"}
```

### Schema

```sql
CREATE TABLE folders   (id TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE templates (id TEXT PRIMARY KEY, name TEXT NOT NULL, current_version INTEGER NOT NULL);
CREATE TABLE template_versions (template_id TEXT NOT NULL REFERENCES templates(id),
                        version INTEGER NOT NULL, persona TEXT NOT NULL, my_part TEXT NOT NULL,
                        sections_json TEXT NOT NULL, ask_live INTEGER NOT NULL,
                        created_at TEXT NOT NULL,
                        PRIMARY KEY (template_id, version));
CREATE TABLE template_files (template_id TEXT NOT NULL REFERENCES templates(id),
                        name TEXT NOT NULL, text TEXT NOT NULL);
CREATE TABLE template_suggestions (id TEXT PRIMARY KEY, template_id TEXT NOT NULL REFERENCES templates(id),
                        change_json TEXT NOT NULL, meeting_ids_json TEXT NOT NULL, status TEXT NOT NULL);
CREATE TABLE meetings  (id TEXT PRIMARY KEY, title TEXT NOT NULL, started_at TEXT NOT NULL,
                        ended_at TEXT, folder_id TEXT REFERENCES folders(id),
                        template_id TEXT REFERENCES templates(id),
                        template_version INTEGER, my_part TEXT,
                        calendar_event_id TEXT, series_id TEXT,
                        status TEXT NOT NULL, audio_path TEXT,
                        export_path TEXT, export_hash TEXT,
                        ask_stays_closed INTEGER NOT NULL DEFAULT 0);
CREATE TABLE guests    (meeting_id TEXT NOT NULL REFERENCES meetings(id),
                        name TEXT, email TEXT);
CREATE TABLE segments  (id INTEGER PRIMARY KEY, meeting_id TEXT NOT NULL REFERENCES meetings(id),
                        source TEXT NOT NULL CHECK (source IN ('mic','system')),
                        start_ms INTEGER NOT NULL, end_ms INTEGER NOT NULL, text TEXT NOT NULL,
                        corrected_text TEXT, rms REAL);
CREATE TABLE word_list (heard TEXT PRIMARY KEY, correct TEXT NOT NULL);
CREATE TABLE questions (id INTEGER PRIMARY KEY, meeting_id TEXT NOT NULL REFERENCES meetings(id),
                        at_ms INTEGER, question TEXT NOT NULL, answer TEXT, sources_json TEXT,
                        in_notes INTEGER NOT NULL DEFAULT 0);
CREATE TABLE notes     (meeting_id TEXT PRIMARY KEY REFERENCES meetings(id),
                        raw_json TEXT NOT NULL, enhanced_json TEXT, edited_json TEXT,
                        provider TEXT, model TEXT, updated_at TEXT NOT NULL);
CREATE TABLE screens   (id INTEGER PRIMARY KEY, meeting_id TEXT NOT NULL REFERENCES meetings(id),
                        at_ms INTEGER NOT NULL, image_path TEXT, text TEXT);
CREATE TABLE watched_calendars (calendar_id TEXT PRIMARY KEY, name TEXT NOT NULL);
CREATE TABLE videos    (meeting_id TEXT PRIMARY KEY REFERENCES meetings(id),
                        video_id TEXT NOT NULL UNIQUE, url TEXT NOT NULL, channel TEXT NOT NULL, lang TEXT);
CREATE TABLE context_videos (meeting_id TEXT NOT NULL REFERENCES meetings(id),
                        video_meeting_id TEXT NOT NULL REFERENCES videos(meeting_id),
                        PRIMARY KEY (meeting_id, video_meeting_id));
CREATE VIRTUAL TABLE search USING fts5(meeting_id UNINDEXED, title, notes, transcript, screens);
```

### MCP tools

- `search_meetings` takes a query, a date range and a folder
- `get_meeting` returns the title, date, raw notes and finished notes
- `get_transcript` returns the transcript in pages
- `list_folders` returns folder names and IDs

## Front end

Every meeting grows its own goat horn, and that horn is the one bold thing in the app. The tip is the start of the meeting and the wide end is now. Each ring is a slice of time, colored by who was talking and as wide as they were loud, so no two meetings look alike.

Everything around it stays plain. The large two-tone sentences come from the [MCP Manager site](https://mcpmanager.space/), Carlton Aikins’s project. There are no card grids, status chips, colored initial tiles or sidebars.

The [Goatola app screens](https://claude.ai/artifact/3JHcrP4275wMmkvPk4cPvv) mockup shows every screen below except Library, with sample content. All of them except calendar setup also have a dark version. The calendar picture shows the old way through the Mac, so follow the steps in this spec instead.

| Color | Light | Dark | Use |
| --- | --- | --- | --- |
| Ground | `#FFFFFF` | `#181816` | Every window |
| Ink | `#1A1A1A` | `#F4F4F1` | Your words, main buttons and your rings on the horn |
| Gray | `#6B6B6B` | `#A6A6A0` | The model’s words and dates |
| Headline gray | `#767676` | `#94948E` | The second half of large headlines |
| Marigold | `#FFC21A` | `#FFC21A` | Recording and the next meeting |
| Marigold ring | `#F5B400` | `#F5B400` | The other person’s rings |
| Highlight | `#FFE08A` | `#5A4600` | The line whose source is showing |
| Quiet button | `#F0F0EE` | `#2E2E2B` | Secondary buttons |

Appearance follows the Mac by default, with Light and Dark as fixed choices in Settings. Define each color once as a named asset with both values so no screen sets its own.

### Type and layout

- Geist for everything, bundled with the app. Medium weight for headlines and regular for notes
- Headlines at 50pt on Today and 38pt inside a meeting, set tight, with the fact in ink and the detail in gray
- Rough notes at 21pt and finished notes at 18pt, on lines under 80 characters
- Lists are plain rows with a horn, a title and one line of summary
- Marigold fills a whole panel while recording, so you can tell from across the room. In dark mode the panel stays dark and the horn itself is marigold, which is easier on the eyes
- The horn grows only while someone is talking. With Reduce Motion on, it updates every few seconds without animating

### Screens

1. **Today.** One sentence about your next meeting, two buttons, your day from Google Calendar on a single line and recent meetings below it.
2. **Connect Google Calendar.** Three steps that show where each one stands, which are to save your Google client, connect Google and choose what to watch.
3. **Menu bar popover.** The next meeting on marigold, two record buttons and the last three meetings.
4. **Live meeting.** Your notes on white and the growing horn on marigold, with the timer, Pause, Stop and the last thing said. Click the headline to change the title, template or your part. A strip under your notes shows the window being watched and the screens saved so far. A second view puts the live transcript and its corrections beside Ask, with recording controls in a bar on top.
5. **Finished note.** Your words in ink and the model’s in gray, with buttons to edit, save to Obsidian or rewrite with another model. Clicking a gray line lights up its rings on the horn, shows the quote and the screen from that moment and plays the audio from there while it is still stored. Playing is off while another meeting records.
6. **Templates, Library and Settings.** Templates shows the persona, your part, sections and files on the left and suggested changes on the right. Library uses the same rows as Today with folders and a search across titles, notes, transcripts and screens. Clicking a match shows what was said around that moment. Settings covers the model and API keys, the Obsidian folder, appearance, screen watching and how long to keep recordings, plus permissions and calendars.

## Cost

Running the app should cost about $1 a month or less at your current pace, against $14 a month for [Granola Business](https://docs.granola.ai/help-center/update-to-granola-pricing-plans).

| Option | Per meeting | 14 meetings a month |
| --- | --- | --- |
| OpenAI gpt-6.2-sol (default) | about $0.05 | about $0.70, or free with ChatGPT Pro credits |
| Claude Sonnet 5.6 | about $0.05 | about $0.70 |
| Gemini 3.8 Flash, 2027 price | about $0.04 | about $0.53 |
| OpenAI gpt-6-luna or Claude Haiku 5.5 | under $0.01 | about $0.04 |
| Granola Business | flat price | $14.00 |

The estimate uses your 14 Granola notes from the past 30 days. One recent mock interview had a transcript of about 51,000 characters, so it assumes 15,000 input tokens and 2,000 output tokens at current prices from [Claude](https://platform.claude.com/docs/en/about-claude/pricing), [OpenAI](https://developers.openai.com/api/docs/pricing) and [Gemini](https://ai.google.dev/gemini-api/docs/pricing). Transcription is free because it runs on the Mac.

Saved screens cost extra. A screen shrunk to about 1300 by 730 pixels is roughly 1,300 tokens [on Claude](https://platform.claude.com/docs/en/build-with-claude/vision), so 10 of them add about $0.03 to a Sonnet meeting. Watching every meeting would bring Sonnet to about $1.10 a month. Each Ask question costs roughly $0.03 late in a one hour meeting, because the transcript goes with it. A web search adds [$0.01](https://platform.claude.com/docs/en/about-claude/pricing) plus the text of the results. Use prompt caching so repeated questions cost less.

### Which credits pay for what

- **Running it** on OpenAI should cost nothing extra with ChatGPT Pro. OpenAI [gives Pro subscribers API credits every month](https://help.openai.com/en/articles/20001626-api-credits-benefit-for-eligible-chatgpt-subscriptions), at least $100, once the plan has been active for 7 days. Claim them under Settings, then Billing in ChatGPT. Unused credits expire each month, and OpenAI can change or end the benefit.
- **ChatGPT Plus does not qualify.** On Plus you would pay the API prices above.
- **Building it** in Claude Code uses your Claude Pro limits when you sign in with your plan. If `ANTHROPIC_API_KEY` is set on your Mac, Claude Code [bills that key instead](https://support.claude.com/en/articles/11145838).
- **Set a monthly spending limit** on the OpenAI project that holds the key, in case the credits run out or something loops.

If you switch to Gemini, use a paid key for real meetings. Google [may use free tier content to improve its products](https://aistudio.google.com/docs/pricing), and other people’s words are in your transcripts.

## Build plan

Build the audio package first because it is the only part that could stop the project. Each milestone ends with a check you can run yourself.

1. **Audio proof.** The Swift audio package records mic and system audio to two files and prints level lines.
   - Check that a 10 minute Zoom call gives two clean tracks, that switching from speakers to AirPods mid-call keeps both going and that a denied permission shows an error.
2. **Live transcript.** The package streams labeled segments through FluidAudio.
   - Check that a one hour call finishes with no gaps and that the Mac stays responsive.
3. **App and storage.** A plain SwiftUI app records through the package, saves segments to SQLite and offers a notes page.
   - Check that force quitting mid-call loses no more than the last few seconds.
4. **Google Calendar.** Connect, choose calendars, see the next meeting and get a prompt to record.
   - Check that a new event made in Google Calendar on the web appears, that its title and guests carry into the note and that moving it moves the prompt.
5. **Finished notes and export.** The chosen model merges rough notes with the transcript using the four templates, and any note saves as Markdown. Get OpenAI working first, then add the other three.
   - Check five real meetings against Granola’s notes for the same calls. No invented facts and no lost lines from any provider, and the saved files open cleanly in Obsidian.
6. **Screen context.** Pick a window, save screens when it changes and use them in the note.
   - Check that a 20 slide deck saves at most 10 useful screens, that nothing outside the chosen window is ever saved and that Stop watching works at once.
7. **Corrections and Ask.** Fix a selected part of the transcript, then answer questions from the meeting and the web.
   - Check 10 real misheard passages and 10 questions, including 3 with no good answer. Every answer needs a working source, and Ask must stay closed while a real interview records.
8. **Front end.** All the screens above with the horn drawn from real segments, in light and dark.
   - Check them side by side with the mockup, then have someone else find a line’s source without help.
9. **MCP server.** The four read-only tools connect to Claude Code and Claude Desktop.
   - Check that Claude can answer a question about a meeting from last week.
10. **Move off Granola.** Import past notes and transcripts, then run both apps for two weeks.
    - Check that every meeting made it across before you cancel.
11. **Templates that learn.** Suggest changes from your edits and build new templates from the imported meetings.
    - Check that it finds the hire signal pattern in your past mock interviews and that no candidate’s details appear in the template.

### Build status

As of December 26, 2026, stages 0 to 8 are in `main`.

- **Built in stage 8.** Add a YouTube video from a link or a pasted transcript, take notes beside its captions and get a finished note whose lines open YouTube at that moment. Ask works on a video. A meeting can have up to 3 videos as background, and a template can keep a copy of one. The MCP server finds and reads videos too.
- **Fixed in the stage 8 review.** An answer added to the notes from a video or the web no longer counts as something said in the meeting. A name, number or term in capitals that only a video says is dropped from a meeting's note in any language, and a template's copy of a video is treated the same way. Opening a video during a recording asks first, because its sound would be written down as a guest talking.
- **Limits in stage 8.** An idea from an attached video with no name, number or term in capitals can still get into a note as if it came up in the meeting. Only the prompt prevents that. A true line can also be left out when a video shares its name or number and the transcript spells it differently.
- **Still to check for videos.** Notes and answers from real models, a private video, captions turned off and what happens when YouTube asks Goatola to prove it is not a bot.
- **Fixed in the stage 7 review.** A blank model reply can no longer replace a note. Numbers and names the meeting does not support are dropped from notes and Ask. Ask stays closed after a crash or a template change in a real interview, and Claude can’t read that meeting through the MCP server until it ends. Corrections survive a transcript that is written again. Templates take only headings from an approved list. A web search for something Goatola heard asks first.
- **Limits of the name and number check.** It reads English and checks numbers and names. A made-up claim without either can still get through, and the summary shows no sources.

- **Templates in stage 6.** You can edit the persona, your part, files and sections, and go back to any earlier version. Goatola suggests changes from your edits without using a model, and a check keeps names and details out. **Make one from past meetings** builds a new template from notes you pick.
- **Granola import in stage 6.** `Tools/GranolaImport` has a prompt that exports your meetings and a command that adds them to Goatola. It does a trial run first, backs up the library and adds nothing twice. It has only been tested on made-up exports.
- **Imported notes and templates.** Imported notes have no template and no edits, so they never lead to suggested changes. Use **Make one from past meetings** to look for the hire signal pattern in them.
- **Package changes in stage 6.** A note from another app can be saved without a model provider.
- **Left for later.** Going back a version does not bring back a removed file. Templates can't be renamed or deleted, and renaming a heading in a note teaches nothing. Quitting with unsaved template edits loses them. A meeting recorded in both Granola and Goatola shows up twice.
- **Built in stage 5.** Settings saves how long to keep recordings and whether to offer to watch a window, and the daily cleanup follows it. A finished note can go in a folder, a new one or an existing one. Quitting during a recording asks first, and failed saves are tried again before Goatola quits. Ask and the corrector come from `Services`.
- **Fixed in stage 5.** Transcript and Ask opened blank. It now loads, follows new lines until you scroll up and stays smooth in a two hour meeting. Opening Goatola always shows its window.
- **Still to check with real use.** Real calls, permission prompts, AirPods, calendar reminders, replies from each real model, the Granola export and suggestions from real notes.
- **Built in stage 4.** The finished Today, Library, popover, calendar setup, live meeting, finished note and Settings screens, along with search, playback, note editing, Ask and transcript corrections.
- **Change from the stage 3 prompt.** The app was tested on the fakes, then switched to all the real packages at once instead of one at a time.
- **Package changes in stage 3.** GoatolaKit and GoatolaAudio have a mic test. Headlines in GoatolaLook no longer cut off the bottoms of letters.
- **For any stage.** Screens share state through `App/Shared`. Opening the app with `--sample` shows made-up meetings. `--long` records into a real library in a temporary folder, starting two hours in. Both work only in debug builds.

### Prompts

The prompts are in `prompts/`. Follow `AGENTS.md` for folders and git rules. Where it differs from this spec, `AGENTS.md` wins.

## Risks and open decisions

| Risk | What to do |
| --- | --- |
| A local MCP server only works on this Mac, so Claude on the web and phone cannot reach it the way they reach Granola | Accept it for version one and add a remote server later if you miss it |
| macOS can ask for audio permission again after each rebuild | Sign every build with the same certificate |
| Some states, including California, require everyone on a call to agree to recording | Tell people before you record, as you should with Granola |
| Granola’s free plan [shows only the last 30 days](https://docs.granola.ai/help-center/update-to-granola-pricing-plans) of notes | Finish the import before you downgrade |
| Upkeep falls on you when macOS or a model changes | Keep the audio package small and the model name in one config value |

### Decide before milestone 1

- [x] Confirm your Mac runs macOS 26 or later and has Xcode 26 installed
- [x] Add your Google account in Internet Accounts and confirm your events show up in the Mac’s Calendar app
- [x] Keep audio for 7 days, then keep only the transcript
- [x] Use OpenAI as the default model
- [x] Build from scratch with our own UI, using anarlog as a guide
- [ ] Claim the monthly API credits in ChatGPT billing, then create an OpenAI API key and set a spending limit (needed by milestone 5)
