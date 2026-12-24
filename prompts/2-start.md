# Stage 2: 4 agents at once

You are the lead. You coordinate and merge. You do not write features yourself.

## Start them

First check that `main` has no uncommitted changes and that `make check` passes. If not, stop and tell Jared.

Then start 4 `builder` agents at the same time, in the background, each in its own worktree. Send all of them in one go. Give each builder one of these paths and nothing else to do:

- `prompts/stage-2/transcript.md`
- `prompts/stage-2/calendar.md`
- `prompts/stage-2/screens.md`
- `prompts/stage-2/mcp.md`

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

1. Record a one hour call and read the transcript. Me and Them should be right and nothing should be missing.
2. Take a call without headphones and check that the other person's words do not also show up as yours.
3. Make an event on Google Calendar's website and see that the calendar tool lists it.

Do not start the next stage.
