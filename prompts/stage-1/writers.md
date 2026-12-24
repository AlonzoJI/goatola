# writers

Your folder: `Packages/GoatolaNotes`

Read the spec sections Note enhancement, Choosing a model, Markdown export for Obsidian and Cost. Look at the prompts in anarlog's `crates/template-app/assets` for ideas.

Check each provider's current API docs before you write its adapter. Do not work from memory.

## Build

- One request built from rough notes, transcript, screens, title, persona, your part, context files and sections
- `NoteWriter` adapters for OpenAI, Claude, Gemini and any OpenAI-compatible address. OpenAI comes first and is the default, with the models the spec names and `store: false` on every request
- Structured JSON replies with `user` and `ai` blocks and segment IDs
- A check on every reply. Reject it if a typed line is missing, changed or moved, or if an `ai` block cites a segment that does not exist. Retry once, then fail with the raw notes safe
- Load each provider's model list, so new models appear without an update
- Clear errors for a missing key, a refused key, no credit, a rate limit and no network
- `MarkdownExporter` in exactly the spec's format. Clean file names, guest links, optional transcript, and a question before replacing a file that was edited in Obsidian

## Test

Use saved example replies, including bad ones that drop a line, reword a line and invent a source. Never call a real API and never ask for a key. Compare exports with expected files.
