# capture

Your folder: `Packages/GoatolaAudio`

Read the spec sections Capture, What to learn from anarlog, and Stack and data model. Clone anarlog to `~/Projects/Other/anarlog` if it is not there, and study `tools/meeting-capture` before you write anything. It is the closest working example of this exact job.

## Build

- Record the mic and the system audio to two separate files on one shared clock, and save as you record so a crash loses seconds at most
- Follow the Mac's current mic and speakers. Switching to AirPods, unplugging a headset or audio restarting must rebuild that track and never end the recording. Gaps become silence so both files stay the same length
- If one track fails, keep the other going and retry in the background
- Record the mic as it is, without Apple's voice processing, because that turns the call down. Echo is handled later by the transcript agent
- Support mic only, for lectures
- Send level events for both tracks about once a second
- A setup test that plays a sound from another process and checks that the system track hears it. Exact silence means permission is missing, so send `system_audio_silent`. A quiet call during a real recording is normal and is not an error

## Test tool

A command line tool that prints one JSON line per event in the spec's format, with `check`, `start`, `stop` and `status`.

macOS gives audio permission to the app that launched a command, so a plain tool run from Terminal can record silence. Wrap the recorder in a small signed app bundle with its own permission texts, open it with `open`, and have the commands talk to it.

## Test

Cover the clock, gaps, sample rate changes, pause and resume, and device switches with generated audio and fake devices. Then write the exact commands for a real call in your report.
