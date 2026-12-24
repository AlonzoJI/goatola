# calendar

Your folder: `Packages/GoatolaCalendar`

Read the spec's Google Calendar section. Look at anarlog's `crates/apple-calendar` for the approach.

## Build

- `CalendarReader` through EventKit, which already holds Google Calendar once the account is added to the Mac
- Ask for access, list calendars, watch only the chosen ones and update when an event changes
- Skip all-day events, declined events and events with no other guests unless they are turned on
- A notification one minute before a meeting with a Record button. It never starts recording by itself. If an event moves, its notification moves
- For a repeating event, return the folder and template used last time
- Clear states for no access, no Google account added and no meetings today
- A small test tool that prints today's events

Never create or change a calendar event.

## Test

Moved, cancelled, declined and repeating events, a time zone change and two meetings at once, all with fake calendars.
