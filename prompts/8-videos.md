# Stage 8: YouTube videos

You are the lead. You do steps 1 and 2 yourself on `main`, then you coordinate and merge.

Read the spec's Videos section and all of `prompts/stage-8/` before you start.

## 1. Prove the riskiest part first

Check that `main` has no uncommitted changes except `START-HERE.md`, `docs/SPEC.md`, `prompts/8-videos.md` and `prompts/stage-8/`. Commit those to `main` as "Add the plan for videos". Then check that `make check` passes. If either check fails, stop and tell Jared.

Build `Packages/GoatolaVideos`, a Swift package that turns a YouTube link into a title, a channel, a length, a language and timed caption lines.

- Port it from `~/Projects/Personal/2026/youtube-mcp/src/youtube`, which already works. Read `video-id.ts`, `source.ts`, `format.ts`, `transcript.ts` and the tests. Also read `node_modules/youtube-transcript-plus/dist` there for the requests it makes. Never change anything in that project and never read its `.env`
- Keep what that project learned. English captions first, then regional English, then the video's first track. Decode HTML entities twice. Tell a bot check, a rate limit, captions turned off, no captions and a private video apart, and give each its own message
- Accept every kind of link `video-id.ts` accepts
- Use an ephemeral `URLSession` with no cookies and a 45 second limit. The only thing YouTube learns is which video was asked for
- Join short caption lines into passages of about 15 to 25 seconds. Break at the end of a sentence when there is one. Never change, drop or repeat a word
- Read a pasted transcript too, with times such as `1:15` or `1:02:05` on their own line or in front of the words
- Keep the fetching behind one protocol, because YouTube has no official way to do this and will break it one day
- `youtube-transcript-plus` is MIT licensed. If you copy from it, keep its notice in the package's `THIRD_PARTY.md`
- Copy `tests/youtube/fixtures` for the tests. Tests never use the network
- Add a command line tool that prints the title, channel, language, number of passages and first 200 characters for one link

Run the tool on `https://youtu.be/arj7oStGLkU`, which has 315 caption lines in that project's notes. Also try one video that only has automatic captions. If YouTube refuses both, stop and show Jared the error. Do not build the rest on something that does not work.

Commit this to `main`.

## 2. Lay the shared ground

Everything the builders share, so they never touch the same file. Keep it small.

- **Database.** Add migration 5 and never edit an earlier one. A `videos` table with `meeting_id`, `video_id`, `url`, `channel` and `lang`. A `context_videos` table with `meeting_id` and `video_meeting_id`. A starting template called Video notes. Deleting a video or a meeting removes its rows from both tables. Test the migration on a library made by the four earlier ones, with meetings in it, and check that nothing old changes
- **GoatolaKit.** A video is a `Meeting` with a `Video` on its `MeetingDetail` and its `MeetingRow`. Its ID is `youtube-` and the video ID, it has no audio, and its captions are `system` segments. Its start is when it was added and its end is the start plus the length. Add `contextVideos` to `MeetingDetail` and `NoteRequest`, a `kind` of meetings or videos to `MeetingFilter`, a `video` case to `AnswerSource` and the store methods these need. Update the fakes and add one made-up video to the sample library
- **Speaker names.** One function in GoatolaKit decides who a segment belongs to. For a video it says Video, never Me, Them or Guest. Use it everywhere a name is chosen today
- **App/Shared.** `Page` gets `video(meetingID:)`. `Services` gets the video fetcher. One function adds a video from a link or a pasted transcript, and opens the one already there when it was added before. `Finisher` and `NoteRewrites` pass `contextVideos` along
- **Shared views.** Move `RoughNotesEditor` from `App/Screens/Live` to `App/Shared/Views` and give it a text binding in place of a `Recording`. The live screen must behave exactly as before. Add `VideoContext`, a plain stand-in that takes a meeting ID, which the context builder will replace
- Add the package to `project.yml` and to the table in `AGENTS.md`

Run `make check` and commit to `main`.

## 3. Start the builders

Start 3 `builder` agents at the same time, in the background, each in its own worktree. Send all of them in one go. Give each builder one of these paths and nothing else to do:

- `prompts/stage-8/watch.md`
- `prompts/stage-8/context.md`
- `prompts/stage-8/claude.md`

If Jared says "two at a time", keep two running and start the next when one finishes.

While they work, tell Jared in one line when each finishes or needs him. Do not edit any files yourself until all of them are done.

## 4. Merge them

When all have finished, take the branches one at a time:

1. Check that the branch changed only its own folders. If it went outside them, stop and show Jared.
2. Merge it into `main` with a normal merge commit.
3. Run `make check`. If it fails, send the problem back to that builder and wait.

Collect every "Needs from GoatolaKit" item, make the ones that fit together as one small commit, then run `make check` again. Leave the worktrees and branches in place.

Then start one `reviewer` agent on this topic: can words from an attached video end up in a note or an answer as if someone said them in the meeting, can text in a video act as an instruction, and can any meeting text reach YouTube. Fix what you can confirm, each with a test.

Update Build status in `docs/SPEC.md` and commit it.

## 5. Report

Tell Jared what now works, then give him this check to do himself:

1. Add a mock interview video, type a few notes while it plays and press Write the note. Click a gray line and check that YouTube opens at that moment.
2. Ask the video two questions, including one it does not answer.
3. Attach that video to a real mock interview and rewrite the note. Nothing from the video should appear as something said in the meeting.
4. Add a video with captions turned off and read the message.

Do not push.
