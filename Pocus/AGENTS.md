# Pocus app source instructions

## Where changes belong

- `TimerState.swift` owns the Codable timer model, phase transitions, duration validation, and focus-session accounting. Keep state transitions driven by an explicit date so they can be checked without waiting for a real timer.
- `TimerStorage.swift` owns device-local persistence and the private CloudKit database. `TimerController.swift` coordinates loading, writes, and changes to the iCloud account. Route timer commands from the UI through the controller.
- `Dashboard.swift` contains the countdown, settings, and history. Keep controls and countdown values accessible, and check both wide and compact layouts when editing the dashboard.
- `PocusApp.swift` selects storage from the app configuration. Keep Apple-platform-specific APIs behind the appropriate platform checks.
- `PocusMacDelegate.swift` owns the Mac timer's app-level polling, menu bar, and local notifications. Keep these active with the dashboard minimized or closed. Use the existing dashboard when the menu bar timer is clicked and bring the running app to the foreground. Derive the menu bar countdown and notification time from the shared timer deadline.
- `WiFiSyncServer.swift` and `WiFiSyncSheet.swift` enable opt-in iPhone pairing for the local Mac build. `PhoneCompanion.html` uses the Mac's timer and history. Authenticate API requests with the pairing key, keep web commands routed through the shared controller, and reject commands based on an older timer revision.

## Timer and sync invariants

- A running timer stores an absolute deadline. The UI derives the countdown from that deadline. A paused timer stores the remaining interval and resumes with the same session ID.
- A finished phase prepares the next one for manual start. Only completed focus sessions contribute to focus history and total time. Preserve the original deadline as the completion timestamp when an expired timer is processed later.
- Save the completed focus entry and the next timer state together. CloudKit uses the timer record's change tag and an atomic write in the shared record zone to protect against concurrent changes. Keep the focus session ID stable so retries cannot add a second entry.
- Preserve compatibility with persisted Codable payloads and CloudKit record names when changing the model. Keep an already loaded countdown visible during a connection loss, with cloud controls available after reconnecting.
