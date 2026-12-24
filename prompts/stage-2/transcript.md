# transcript

Your folder: `Packages/GoatolaAudio`. Recording already works there, so do not change how it records.

Read the spec sections Transcription, Capture and What to learn from anarlog. Read FluidAudio's current README and license before you use it.

## Build

- Live transcription of both tracks through FluidAudio, sent as the spec's `segment` events. Draft text may change until `final` is true
- `mic` is Me and `system` is Them
- Never send silence to the model, because it can invent words
- Echo. On speakers, the other person's voice reaches the mic. Remove it before transcribing, using the system track as the reference. Skip this on headphones. Check the license of any library you use. If none fits, drop mic segments that repeat a system segment at the same moment, and say in your report that you took this route
- Finish a transcript later from the saved files if the app quit or the Mac was busy
- Download the speech model once, show progress and explain a failed download
- Keep the Mac responsive. Measure CPU and memory during a long file and report the numbers

## Test

Generate speech with the Mac's `say` command to make two-track test files, including people talking over each other, long silence and echo. Check a one hour file end to end for gaps.
