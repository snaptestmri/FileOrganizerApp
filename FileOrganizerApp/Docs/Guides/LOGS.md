# Logs

The app keeps three kinds of logs. All of them stay on your Mac.

| Log | What it is for | Where | On |
|---|---|---|---|
| **Error log** | What went wrong | `~/Library/Logs/FileOrganizerApp/errors.log` | Always |
| **Debug log** | Every step of a run | `~/Library/Logs/FileOrganizerApp/debug.log` | Only while you turn it on |
| **Move logs** | Undo | `.fileorganizer/` in each folder you organize | Always |

To see the error and debug logs, open **Settings** and press **Show Logs**. A log appears only once there is something to write. To see a `.fileorganizer` folder in Finder, press **Cmd+Shift+.**

## Finding out what went wrong

1. In **Settings**, turn on **Debug Logging**. It is off by default and works at once, without a restart.
2. Repeat what went wrong.
3. Press **Show Logs** and open `debug.log`.
4. Turn **Debug Logging** off again. The file stays until you delete it.

Each item has a number, so you can follow it through a run:

```text
item 4: type public.plain-text, 22 characters of text, 0.00 s
item 4: asking the AI, prompt of 8729 characters
item 4: ERROR Asking the AI: temporary, HTTP 429
item 4: held for review, no answer
item 3: answer Finance/Bills, confidence 0.95, 0.00 s
item 3: moved
Move finished: 2 moved, 0 skipped, 0 already there, 0 failed, 0.00 s
```

A file keeps its number from the dry run through the move. A new dry run starts again at 1, and undo has its own numbering. Times are in UTC.

## What the logs hold

| | Holds | Never holds |
|---|---|---|
| **Error log** | Time, task and an error code | File names, contents, keys, what a service wrote back |
| **Debug log** | App and macOS version, service and model, file types, times, retries, HTTP status, category and confidence, why an item was held or not moved, counts | Names of files, folders or people, paths, file text, prompts, the AI's reasoning, keys |
| **Move logs** | Where each item came from and went, so they do hold file names and paths | File contents, keys |

You can share the error and debug logs. Look through a move log before you share it.

When you start the app with `swift run`, it also prints messages with file names in Terminal. The app does not save those.

## Size and number of files

| File | Starts a new one above | Older file kept |
|---|---|---|
| `errors.log` | 512 KB | `errors.old.log` |
| `debug.log` | 5 MB | `debug.old.log` |

The next change of file replaces the older one. So there are never more than four files, about 11 MB together. Nothing is deleted because of its age.

Move logs have no limit. Each run that moves something adds one, and it is deleted when the run has been fully undone. They are small. If you delete one, that run can no longer be undone.

## For developers

`ErrorLog` and `DebugLog` write through `LogFile`, which makes the files readable only by the user and starts new ones. All three are in `Models/Utilities/`.

- Record a failure with `ErrorLog.shared.record("Doing something", error)`. It keeps the kind of error only, because descriptions can name files. It goes in the debug log too.
- Record a step with `DebugLog.shared.write("…")`. The text is not worked out while the log is off.
- Never write a name, a path, file text or a key. `DebugLogTests` and `ErrorLogTests` check this for a whole run.
- Tests never write to the user's logs: nothing is written until the app calls `keep(in:)` or `turnOn(in:)`.
