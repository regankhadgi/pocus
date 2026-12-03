# Pocus project instructions

Pocus is a native SwiftUI Pomodoro timer. The shared `Pocus` Xcode scheme targets macOS 14 and iPhone on iOS 17. The project uses Apple frameworks and has no third-party dependencies.

## Project layout

- `Pocus/` contains the shared Swift sources, assets, Info.plist, and platform entitlements. See [Pocus/AGENTS.md](Pocus/AGENTS.md) for timer and sync behavior.
- `PocusPhone/` and `PocusLiveActivity/` implement the free **Pocus Wi-Fi** iPhone scheme. Keep them compatible with Personal Team signing. Derive the Lock Screen and Dynamic Island countdown from the Mac deadline received by the phone app.
- `Pocus.xcodeproj/` defines the shared target and scheme. Add new app sources to its Sources build phase so they compile on both platforms.
- `scripts/build-local-mac.sh` packages a Mac app with device-local storage. `.build/` and `DerivedData/` contain generated output.
- `README.md` documents local builds, Finder installation, iCloud signing and configuration, and the two-device sync check.

## Build and verify

- Run `./scripts/build-local-mac.sh` from the project root to compile and package the Mac app with Apple's command-line tools. The result is `.build/Pocus.app`.
- If macOS blocks the downloaded Mac app and **Open Anyway** is missing, use the local build. In Finder, press **⌘⇧G** and open the project’s `.build` folder. Select **Pocus.app**, press **⌘C**, open **Applications** with **⌘⇧A**, and press **⌘V**. Choose **Replace** if prompted, then launch Pocus from **Applications**. Keep these steps in [the README](README.md#if-macos-blocks-the-downloaded-app).
- With Xcode and the iOS SDK available, build the `Pocus` scheme for an iPhone simulator to check the iOS target. Use the same iCloud container, CloudKit environment, and iCloud account for signed sync testing on a Mac and iPhone.
- For timer changes, check start, pause, resume, reset, and focus-to-break completion. For sync changes, follow the two-device check in the README and verify that each completed focus session appears exactly once on both devices.
- For Mac window changes, click the menu bar timer with the dashboard behind another app, minimized, hidden, or closed. Check that Pocus becomes active and shows one dashboard.
- Report which checks ran and whether signed two-device sync was verified. The local Mac build exercises device-local storage.

## GitHub releases

- Keep Xcode's `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` aligned with `CFBundleShortVersionString` and `CFBundleVersion` in the standalone Mac build.
- Package the Mac app from the tagged commit as a universal ZIP for arm64 and x86_64. Verify the extracted app's version, minimum macOS version, architectures, code signature, and the uploaded ZIP's SHA-256 checksum.
- Include the supported macOS versions, the signing and notarization status, and the Finder install and local build fallback in the release notes.

Prefer lean-ctx tools for file reads, code search, and shell commands when available in the agent session.
