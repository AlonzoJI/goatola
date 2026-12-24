# ask

Your folders: `Packages/GoatolaAsk` and `App/Screens/Ask`

Read the spec's Ask and Transcript corrections sections. Match `Ask` and `AskDark` in `design/pictures/`. Check each provider's current docs for its web search tool before you use it.

## Build

- `TranscriptCorrector`. Selecting transcript text lists likely misheard words with fixes. Only here and Fix everywhere both work and can both be undone. Accepted words join the personal word list. It fixes what was heard and never what someone meant
- `AskAgent`. Look in the transcript, notes and screens first, then the web. Every answer links to a time or a page. If nothing solid turns up, it says so
- A web search gets only the question. The app must build that search itself in a separate request with no transcript, notes or names in it, so a leak is impossible and not just discouraged
- Questions heard in the meeting appear as suggestions to click
- In a real interview, Ask stays closed until recording stops. Enforce this in `GoatolaAsk` and not only by hiding the view, and test it
- Answers stay out of the notes unless Jared adds them

Use only the colors, type and controls in GoatolaLook. If one is missing, build it inside your own folder and mention it. Keep text to what the pictures show unless a real state needs words.

## Test

Take pictures of your screens in light and dark with the sample meeting, compare them with the design, fix what differs and look again. Also check an empty state, a failed state, a very long title, larger text, keyboard use and VoiceOver labels.
