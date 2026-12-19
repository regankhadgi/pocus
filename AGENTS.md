# Pocus project instructions

Pocus is a Pomodoro timer for macOS 14+ with a Safari companion and a native app for iOS 17+. It uses Apple frameworks and has no third-party dependencies.

Update this file and any affected scoped `AGENTS.md` alongside changes to project layout, timer behavior, sync protocols, build commands, verification steps, or releases.

## Project layout

- `Pocus/` contains the shared Swift sources, assets, Info.plist, and platform entitlements. See [Pocus/AGENTS.md](Pocus/AGENTS.md) for timer and sync behavior.
- `PocusPhone/` and `PocusLiveActivity/` implement the **Pocus Wi-Fi** iPhone scheme. Keep both targets compatible with Personal Team signing. The phone app presents the Mac-hosted companion and supplies the last synced deadline to the Live Activity and completion alerts. iOS can suspend Wi-Fi polling while the app is in the background.
- The **Pocus Standalone** iPhone scheme reuses the shared native dashboard and keeps its timer and history in the phone's app container. Use Personal Team signing, a separate bundle identifier, and no iCloud entitlement.
- `Pocus.xcodeproj/` defines the shared `Pocus` scheme for Mac and iPhone with CloudKit, plus the Wi-Fi iPhone app and its embedded Live Activity extension. Add new source files and assets to the build phases of their owning targets.
- `scripts/build-local-mac.sh` packages the Mac app with device-local storage and opt-in Wi-Fi pairing. `.build/` and `DerivedData/` contain generated output.
- `README.md` documents Mac builds and installation, Wi-Fi pairing, iPhone installation, and the optional iCloud setup.

## Build and verify

- Run `./scripts/build-local-mac.sh` from the project root to compile and package the Mac app with Apple's command-line tools. The result is `.build/Pocus.app`.
- If macOS blocks the downloaded Mac app and **Open Anyway** is missing, use the local build. In Finder, press **⌘⇧G** and open the project’s `.build` folder. Select **Pocus.app**, press **⌘C**, open **Applications** with **⌘⇧A**, and press **⌘V**. Choose **Replace** if prompted, then launch Pocus from **Applications**. Keep these steps in [the README](README.md#if-macos-blocks-the-downloaded-app).
- Build the `Pocus Standalone` scheme for local iPhone changes. Verify that the app can start, pause, resume, and finish a focus session offline and that history survives reopening.
- Build the `Pocus Wi-Fi` scheme to check the native Wi-Fi app and its extension. Test audible alerts, vibration, the Lock Screen, and the Dynamic Island on a physical iPhone when changing those features.
- For timer changes, check start, pause, resume, reset, and focus-to-break completion. For Wi-Fi sync changes, check that both clients see the same timer and log each completed focus session once. For iCloud sync, use signed `Pocus` builds with the same container, environment, and iCloud account.
- For focus sound changes, verify that Off is the default, selection is device-local, and playback follows a running focus deadline through start, pause, resume, reset, and completion. Check that the Mac and iPhone builds bundle the same loops. Test screen lock on a physical iPhone when changing background audio.
- For Mac Focus changes, check that the selected Shortcuts run on focus start and resume and end on pause, reset, completion, or quit. Use test shortcuts or a test runner to avoid changing a user's active Focus during verification.
- For Mac window changes, click the menu bar timer with the dashboard behind another app, minimized, hidden, or closed. Check that Pocus becomes active and shows one dashboard.
- For focus history dashboard changes, verify day, week, and month boundaries, previous and next navigation, and period and all-time totals in the native dashboard and Wi-Fi companion.
- Test history deletion with sample sessions. Check that cancelling preserves the log, clearing syncs to the other client, and the running deadline stays the same.
- Report which checks ran and identify the device and sync mode used.

## GitHub releases

- Keep Xcode's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` aligned with `CFBundleShortVersionString` and `CFBundleVersion` in the standalone Mac build.
- Package the Mac app from the tagged commit as a universal ZIP for arm64 and x86_64. Verify the extracted app's version, minimum macOS version, architectures, code signature, and the uploaded ZIP's SHA-256 checksum.
- Include the supported macOS versions, the signing and notarization status, and the Finder install and local build fallback in the release notes.

Prefer lean-ctx tools for file reads, code search, and shell commands when available in the agent session.
