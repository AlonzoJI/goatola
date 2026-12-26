# watch

Your folders: `App/Screens/Video`, `App/Screens/Library` and `App/Screens/Note`

Read the spec's Videos and Front end sections. There is no picture of these screens. Look at `Live` and `Note` in `design/pictures/` and make them feel like the same app.

## Build

- **Add a video** in Library. Paste a link and press Add. If a YouTube link is on the clipboard, offer it, but never add it without a press. While it loads, say so. When it fails, show the fetcher's own message, Try again and a place to paste the transcript instead
- **The video page.** The title in ink and the channel and length in gray. Jared's rough notes on the left, saved as he types, with the same editor as a live meeting. The transcript on the right with its times. Clicking a time opens YouTube in his browser at that second
- Open the video in the browser. Do not put a player inside Goatola
- Buttons for Write the note, Transcript and Ask, the folder and the template. Video notes is the template at first. The question about being the interviewer or the candidate never shows for a video
- **The finished note.** A gray line shows its quote and a button that opens YouTube at that moment, in place of Play. Rewriting, editing, folders and Obsidian work as they do for a meeting. He can still go back and add to his rough notes, and the next rewrite uses them
- **Library.** Videos sit beside meetings with the channel in their line. Add links for All, Meetings and Videos that work together with folders and search. Clicking a search match shows that moment. Today and the menu bar popover show meetings only
- Put `VideoContext` on the note page of a meeting, never on a video. Another agent is building what is inside it

Use only the colors, type and controls in GoatolaLook. If one is missing, build it inside your own folder and mention it.

## Test

Take pictures of your screens in light and dark with the sample video. Check loading, each kind of failure, a video with no notes, a two hour video, a very long title, larger text, keyboard use and VoiceOver labels.
