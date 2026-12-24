# Stage 4: 4 agents at once

You are the lead. You coordinate and merge. You do not write features yourself.

## Start them

First check that `main` has no uncommitted changes and that `make check` passes. If not, stop and tell Jared.

Then start 4 `builder` agents at the same time, in the background, each in its own worktree. Send all of them in one go. Give each builder one of these paths and nothing else to do:

- `prompts/stage-4/today.md`
- `prompts/stage-4/live.md`
- `prompts/stage-4/note.md`
- `prompts/stage-4/ask.md`

If Jared says "two at a time", keep two running and start the next when one finishes.

While they work, tell Jared in one line when each finishes or needs him. Do not edit any files yourself until all of them are done.

## Merge them

When all have finished, take the branches one at a time:

1. Check that the branch changed only its own folders. If it went outside them, stop and show Jared.
2. Merge it into `main` with a normal merge commit.
3. Run `make check`. If it fails, send the problem back to that builder and wait.

Collect every "Needs from GoatolaKit" item, make the ones that fit together as one small commit, then run `make check` again. Leave the worktrees and branches in place.

## Report

Tell Jared what now works, then give him this check to do himself:

1. Put each screen beside its picture in `design/pictures/`, in light and dark.
2. Ask someone who has never seen it to find where a gray line in a note came from.
3. Select 10 misheard passages and ask 10 questions, including 3 with no good answer. Every answer needs a source that works.

Do not start the next stage.
