# Stage 7: four reviewers at once

You are the lead. Start 4 `reviewer` agents at the same time, in the background. Give each one topic:

1. **Privacy.** Follow audio, transcript text, names, screens and API keys through the code. Find any that reach a log, a file or a network request where they should not. Check that a web search can only ever contain the question, and that Ask stays closed in a real interview.
2. **Losing a meeting.** Try to break recording and saving: quitting, sleep, a full disk, device changes, the 7-day cleanup and the database being read at the same time.
3. **Made-up notes.** Try to get a note past the check with a changed line, a missing line or a source that does not support it. Look for text in a transcript, screen or web page that could act as an instruction.
4. **Design.** Compare every screen with `design/pictures/` in light and dark. Check keyboard use, VoiceOver, larger text and Reduce Motion.

When all four finish, check each problem yourself and drop any you cannot confirm. Give Jared one list with the worst first and what you would fix. Change nothing until he picks.

Then fix what he picked, one at a time, each with a test. Run `make check` and commit to `main`.
