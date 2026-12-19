# Pocus app source instructions

## Where changes belong

- `TimerState.swift` owns the Codable timer model, phase transitions, duration validation, and focus-session accounting. Keep state transitions driven by an explicit date so they can be checked without waiting for a real timer.
- `TimerStorage.swift` owns device-local persistence and the private CloudKit database. `TimerController.swift` coordinates loading, writes, and changes to the iCloud account. Route timer commands from the UI through the controller.
- `FocusSound.swift` plays bundled loops from `FocusSounds/` on Mac and native iPhone. Keep loop selection device-local and base playback on a running focus deadline. The Safari companion uses the same assets through the authenticated Wi-Fi server.
- `FocusHistory.swift` groups completed sessions by their recorded finish date in local time. Keep Monday-start weeks and half-open date ranges consistent with the Wi-Fi companion. Preserve the all-time total and the scope of Clear History.
- `Dashboard.swift` contains the countdown, settings, and history. Keep controls and countdown values accessible, and check both wide and compact layouts when editing the dashboard.
- The **Pocus Standalone** iPhone target uses `Standalone-Info.plist` and local storage. Keep the shared iPhone dashboard usable with no Mac pairing or iCloud account.
- `PocusApp.swift` selects storage from the app configuration. Keep Apple-platform-specific APIs behind the appropriate platform checks.
- `MacFocus.swift` runs the locally selected macOS Shortcuts in sequence for a running focus timer. Keep the integration opt-in and keep the cleanup shortcut available until it succeeds.
- `PocusMacDelegate.swift` owns the Mac timer's app-level polling, menu bar, and local notifications. Keep these active with the dashboard minimized or closed. Use the existing dashboard when the menu bar timer is clicked and bring the running app to the foreground. Derive the menu bar countdown and notification time from the shared timer deadline.
- `WiFiSyncServer.swift` and `WiFiSyncSheet.swift` enable opt-in iPhone pairing for the local Mac build. `PhoneCompanion.html` serves both Safari and the native iPhone app. Authenticate API requests with the pairing key and route web commands through the shared controller. Use the timer revision for timer commands and the history revision for Clear History and refreshing the phone's log.

## Timer and sync invariants

- A running timer stores an absolute deadline. The UI derives the countdown from that deadline. A paused timer stores the remaining interval and resumes with the same session ID.
- A finished phase prepares the next one for manual start. Only completed focus sessions contribute to focus history and total time. Preserve the original deadline as the completion timestamp when an expired timer is processed later.
- Save the completed focus entry and the next timer state together. CloudKit uses the timer record's change tag and an atomic write in the shared record zone to protect against concurrent changes. Keep the focus session ID stable so retries cannot add a second entry.
- Confirm Clear History before writing. Delete only completed focus records, refresh the totals and history on both devices, and preserve the active countdown and timer settings.
- Preserve compatibility with persisted Codable payloads and CloudKit record names when changing the model. Keep an already loaded countdown visible during a connection loss, with cloud controls available after reconnecting.
