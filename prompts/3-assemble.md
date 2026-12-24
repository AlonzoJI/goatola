# Stage 3: put the working parts together

One agent, working alone in the main folder on `main`. You may edit `App/`, `project.yml` and any package where the parts do not fit.

Replace the fakes with the real packages, one at a time, and run `make check` after each.

## Build a plain app that works

It needs to work, not look finished. Stage 4 brings the real screens.

- Menu bar item with the next meeting, Record and Stop
- First run steps for the mic and system audio permissions and for connecting Google Calendar, each with its real test
- A meeting page with rough notes, the live transcript, the watched window and Stop
- When a meeting stops, one request writes the finished note. A failure keeps everything and shows Try again
- Settings for the model, API key, Obsidian folder, appearance and calendars. The Google Calendar part is already in `App/Screens/Settings`, so keep it working
- A folder for each screen in `App/Screens/` with a placeholder: `Today`, `Library`, `Popover`, `CalendarSetup`, `Live`, `Note`, `Settings`, `Templates` and `Ask`. Keep navigation and shared state outside those folders, so four agents can replace the screens at the same time

## Done when

`make check` passes and the app opens. Commit to `main`, then ask Jared to do this:

1. Add the OpenAI key in Settings. He types it himself
2. Record a short call and compare the note with Granola's for the same call
3. Force quit during a second call and check that it comes back
4. Save a note to Obsidian and open it there

Fix what he finds before stage 4.
