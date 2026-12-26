# Start here

1. Move everything in this folder, including the hidden `.claude` folder, into `~/Projects/Personal/2026/goatola`. Press Cmd+Shift+. in Finder to see hidden files.
2. Install Xcode 26 and open it once.
3. In Terminal:

```bash
cd ~/Projects/Personal/2026/goatola
git init -b main
git add .
git commit -m "Add Goatola spec and design"
claude
```

4. Paste one line at a time. Do the check at the end of each stage before you paste the next.

| Stage | Paste this into Claude Code | Agents at once |
| --- | --- | --- |
| 0 | `Read prompts/0-foundation.md and do it.` | 1 |
| 1 | `Read prompts/1-start.md and do it.` | 4 |
| 2 | `Read prompts/2-start.md and do it.` | 4 |
| 3 | `Read prompts/3-assemble.md and do it.` | 1 |
| 4 | `Read prompts/4-start.md and do it.` | 4 |
| 5 | `Read prompts/5-assemble.md and do it.` | 1 |
| 6 | `Read prompts/6-start.md and do it.` | 2 |
| 7 | `Read prompts/7-review.md and do it.` | 4 |
| 8 | `Read prompts/8-videos.md and do it.` | 3 |

Stages 0 to 7 are in `main`, so stage 8 is next. `docs/SPEC.md` lists what is built and what is not under Build status.

Start a new session for each stage by typing `/clear` first.

The full guide is at https://claude.ai/artifact/E2H7wTaTxC8feDiqHGntZL

## What is in here

- `docs/SPEC.md` is the spec
- `design/pictures/` has every screen as a picture
- `design/pages/` has the same screens as web pages you can open
- `design/source/` has the original Claude Design files
- `design/fonts/` has Geist and its license
- `prompts/` has one file per agent
- `AGENTS.md` has the rules every agent follows
