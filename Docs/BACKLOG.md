# Backlog

Open work from the review of 2026-12-27, last checked against the code on 2026-12-31. Remove an item when it is fixed. Numbers are not reused.

Priorities are a first suggestion: **P1** next, **P2** soon, **P3** when convenient.

This file is public. Leave out personal file names, keys and other private details.

| # | Priority | Item | Done when |
|---|---|---|---|
| O2 | P2 | No signed release has been made yet. The [script and guide](RELEASING.md) are ready, but need a paid Apple Developer membership and a Developer ID certificate | A signed, notarized version is on GitHub |
| O3 | P3 | Usage statistics (`TelemetryService`) are collected in memory but never shown or saved | They are shown in the app, or removed |
| O4 | P3 | `FileOrganizerApp.xcodeproj` points to five deleted files and lacks most of the current ones | The project builds, or it is removed |
| A3 | P3 | iCloud File Browser is in the sidebar but does nothing | It is hidden until it works |
| A5 | P3 | `ABTestingService` is not used by the app | It is used for tuning, as planned in the evaluation design, or removed |

See also the [known gaps](../FileOrganizerApp/Docs/Architecture/DESIGN_DOCUMENT.md#12-known-gaps) in the design document.
