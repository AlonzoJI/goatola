# claude

Your folder: `mcp`

Read the spec's Videos and MCP tools sections.

## Build

- The server stays read-only
- `search_meetings` includes videos and can be limited to meetings or videos. A video's result says that it is one and gives its channel and link
- `get_meeting` gives a video's channel and link, and lists the videos attached to a meeting
- `get_transcript` says Video in place of Me and Them. Its description says that times count from the start of the video
- Tool descriptions say that a video is something Jared watched and not a meeting he was in
- A library that the app has not updated yet has no video tables. Everything must still work with one
- A real interview that is recording is still held back, and so is its list of attached videos

## Test

Use a made-up library with a video, a meeting with one attached and an old library with no video tables. Check the server with a real MCP client over stdio.
