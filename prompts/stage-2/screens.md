# screens

Your folder: `Packages/GoatolaScreens`

Read the spec's Screen context section.

## Build

- `WindowWatcher` using Apple's `SCContentSharingPicker`. Watching is off until a window is picked
- Look every few seconds and save a picture only when the content really changes, up to 10 per meeting. A blinking cursor, a clock or a playing video is not a change worth saving
- When it reaches 10, keep the most useful ones instead of the first ones
- Read the text in each picture on the Mac with Vision
- Stop at once when asked, when the window closes and when recording stops
- Shrink pictures to about 1300 pixels wide before they are stored or sent
- Delete one saved screen, including its text
- A small test tool that watches a picked window

Nothing outside the chosen window may ever be saved, not even for a moment.

## Test

Use generated slides. 20 slides must save at most 10 screens. Add a page with a clock, a page that scrolls and a window closed midway.
