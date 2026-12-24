# mcp

Your folder: `mcp/`

Read the spec sections MCP tools and Schema, then the real migrations in `Packages/GoatolaStore`. If the two differ, the migrations win.

## Build

- A TypeScript server over stdio with the official MCP SDK and the four tools in the spec
- Open the database read-only and make a write impossible, not just unlikely
- Use corrected text where it exists. Return long transcripts in pages
- Work while the app is recording. If there is no database yet, say so plainly
- Mark transcript and note text as content from a meeting, so it is not read as instructions
- Add the package's tests to `make check` through your own `mcp/` scripts. If that needs a Makefile change, put it in your report

## Test

Use a made-up database built from the real migrations. Cover empty results, bad dates, a very long transcript and a database being written to.

Put the exact command to add this server to Claude Code and the settings for Claude Desktop in your report. Do not change Jared's settings yourself.
