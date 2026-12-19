# Pocus

Pocus is a Pomodoro timer for macOS 14+ with a Safari companion for iPhone and an optional native iOS 17+ build. Focus and break default to 25 and 5 minutes. Adjust both in Timer settings. Start, pause, resume, or reset the running timer from either connected device.

Finishing a focus session adds its duration and completion time to Focus history. Total focus time adds up all completed focus sessions. Each completed phase prepares the other phase for you to start.

On Mac, the Pocus icon in the menu bar shows the live countdown while the timer runs, even with the window minimized. Click it to reopen the timer. At the end of focus, Pocus prompts you to take a break. At the end of a break, it prompts you to start focusing again.

## Screenshots

**Mac dashboard**

![Pocus on Mac with a running focus timer and weekly focus history](docs/screenshots/mac-dashboard.png)

**Pocus Local on iPhone**

<p>
  <img src="docs/screenshots/iphone-timer.png" alt="Pocus Local on iPhone with a running focus timer" width="260">
  <img src="docs/screenshots/iphone-history.png" alt="Pocus Local on iPhone showing the weekly focus history dashboard" width="260">
</p>

History screenshots use sample sessions.

## Run on this Mac

If you downloaded a Mac release ZIP, unzip it in Finder, drag **Pocus.app** into **Applications**, and double-click it there.

### If macOS blocks the downloaded app

Try opening Pocus from **Applications**, click **Done** on the warning, and go straight to **System Settings → Privacy & Security**. Scroll down to **Security** and look for **Open Anyway** next to the message about Pocus. [Apple’s instructions](https://support.apple.com/en-us/102445#if-you-want-to-open-an-app-that-hasnt-been-notarized-or-is-from-an-unidentified-developer)

If **Open Anyway** is missing, build a copy from this project on your Mac. With Apple’s command-line tools installed, run this once from the project folder in Terminal:

~~~sh
./scripts/build-local-mac.sh
~~~

The script creates `.build/Pocus.app` inside the project folder. Install it from Finder:

1. Press **⌘⇧G** and enter the full path to the project folder with `/.build` appended.
2. Select **Pocus.app** and press **⌘C**.
3. Press **⌘⇧A** to open **Applications**, then press **⌘V**. Choose **Replace** if Finder asks.
4. Double-click **Pocus** in **Applications**. You can also launch it from Spotlight.

To run the local build directly from the project folder, use `open .build/Pocus.app`. The local build saves its timer, settings, and history on your Mac. It shows a Pocus popup near the menu bar at the end of each phase.

## Use a macOS Focus with Pocus

1. Open **Shortcuts** on your Mac and create two shortcuts. In the first, add **Set Focus** and turn on your preferred Focus, such as **Work** or **Do Not Disturb**, until turned off. In the second, add **Set Focus** and turn off that same Focus. Give them unique names, such as **Pocus Focus On** and **Pocus Focus Off**.
2. In Pocus, open **Timer settings → Mac Focus → Set Up**. Turn on the option, select your start and end shortcuts, then click **Save**.

Pocus runs the start shortcut when you start or resume focus and the end shortcut when you pause, reset, finish, or quit. A focus timer started from a paired iPhone also triggers the Mac shortcut. Breaks do not turn on a macOS Focus. This setting is saved on the Mac and is off by default.

Use shortcuts that run without asking for input. If a shortcut fails, check it in Shortcuts and use **Retry shortcut** in Pocus. macOS can share a Focus with your other Apple devices when **Share Across Devices** is enabled. [Apple’s Mac Focus guide](https://support.apple.com/guide/mac-help/mchl613dc43f/mac)

## Free iPhone sync over Wi-Fi

1. Open the local Mac build, click **iPhone**, and select **Start Wi-Fi sync** while both devices are on the same private Wi-Fi network.
2. Scan the QR code with your iPhone Camera and open the link in Safari. The page shows your Mac's countdown, timer controls, and focus history.
3. To launch Pocus from your Home Screen, use Safari's **Share → Add to Home Screen**. If Safari offers **Open as Web App**, turn it on.

The Mac keeps the timer and history, including sessions already recorded in the local Mac build. Keep Pocus running on your Mac while using the companion. If you quit Pocus or move to another network, start Wi-Fi sync again. If the Mac's address changes, use the new QR code. The link gives access to the timer and history over your local network, so share it only with devices you trust. **New link** revokes the old link and **Stop sharing** closes access.

## Install the free iPhone build with Live Activities

1. On a Mac with full Xcode installed, open **Pocus.xcodeproj**. Add your Apple Account in **Xcode → Settings → Apple Accounts**.
2. Under **Signing & Capabilities**, select your **Personal Team** and enable automatic signing on both the **Pocus Wi-Fi** and **PocusLiveActivity** targets. If the bundle identifier is taken, change **POCUS_PHONE_BUNDLE_ID** in **PocusPhone/Signing.xcconfig**. The extension uses the same base identifier with a suffix.
3. Connect your iPhone, enable Developer Mode if prompted, select the **Pocus Wi-Fi** scheme and your iPhone, then press **⌘R**. Apple’s free provisioning expires after seven days. Run the scheme again to reinstall.
4. In the local Mac app, choose **iPhone → Start Wi-Fi sync**. In the iPhone app installed by Xcode, choose **Scan Mac pairing code** or paste the link. Allow local network access when iOS asks.
5. Start a focus or break on either device while Pocus is open on the iPhone. When the app says **Live Activity on**, lock the phone to see the countdown. iPhones with a Dynamic Island can also show it there.

The Live Activity counts down to the last deadline received from the Mac. At zero, the Dynamic Island shows **Done** and the Lock Screen shows which phase finished. Open Pocus on the iPhone to pick up changes made on the Mac while iOS had the iPhone app suspended.

In the paired iPhone app, tap **Alerts** to choose what happens when a timer finishes. **Alarm** uses iOS 26 or later and can ring while the iPhone is locked. Allow alarm access when asked. Under **Alarm sound**, choose the system default, Chime, Bell, or Pulse. Tap **Preview sound** to hear a bundled tone. **Vibration** provides haptic feedback while the iPhone app is open. **Off** leaves the Live Activity as the completion cue. The alarm uses the last deadline the iPhone received, so reopen Pocus after changing the timer from the Mac while the iPhone app is suspended.

If you can't see the countdown in the Dynamic Island, open Pocus while the timer is running. Tap the Live Activity status at the bottom and choose **Restart Live Activity**, then swipe to the Home Screen. If Pocus reports **Live Activities are off**, use **Open iPhone Settings** and allow them for Pocus.

**Ring + Vibrate · 10 sec** plays the chosen Chime, Bell, or Pulse once through an iPhone notification. Allow notifications and sounds for Pocus. Pocus plays its ten-second vibration pattern while the app is open. When it's locked, iOS controls vibration and whether the notification makes a sound.

[Apple’s free signing rules](https://developer.apple.com/help/account/basics/about-your-developer-account/) · [Apple’s Live Activities guide](https://developer.apple.com/documentation/ActivityKit/displaying-live-data-with-live-activities)

## Standalone iPhone app

**Pocus Local** runs the focus and break timer on your iPhone. Its timer, settings, and history are stored on the phone and are separate from the Wi-Fi companion and Mac history.

1. Open **Pocus.xcodeproj**, select the **Pocus Standalone** scheme, and choose your connected iPhone as the run destination.
2. In **Signing & Capabilities** for **Pocus Standalone**, select your Personal Team and enable automatic signing. If the bundle identifier is taken, edit `POCUS_STANDALONE_BUNDLE_ID` in `PocusPhone/Signing.xcconfig`.
3. Press **⌘R** to install and open **Pocus Local**. Follow any developer trust prompt on the phone.
4. Close the Mac app or disconnect from Wi-Fi. Start a focus session in **Pocus Local**, then check **History** when it finishes.

## Focus history dashboard

Open **History** on iPhone or in the Wi-Fi companion. On a wide Mac window, the dashboard sits beside the timer. Choose **Day**, **Week**, or **Month**, then use the arrows to browse earlier periods. Week and Month also show daily totals. The all-time total stays visible beneath the period summary.

Pocus counts each completed focus session on the date it finished in your device’s local time. Weeks run from Monday to Sunday.

## Focus sounds

Focus sound is **Off** by default. Choose **Clock ticking**, **Campfire**, **Rain**, or **Brown noise** on any device where you want to hear it. Each device remembers its own selection.

- **Mac and the iCloud iPhone build** — Open **Timer settings**, choose a **Focus sound**, and click **Save**.
- **Pocus Wi-Fi for iPhone** — Tap **Sounds** and choose a **Focus sound**.
- **Safari companion** — Expand **Timer settings** and choose a **Focus sound**. Tap **Enable focus sound** if Safari asks.

The sound plays while focus is running and stops on pause, reset, or completion. Breaks stay quiet. On Mac, sound continues with the window minimized. The native iPhone app can keep playing an active focus sound while the screen is locked. Keep the Safari companion visible to hear sound there.

## Optional native iPhone build with iCloud sync

1. Open **Pocus.xcodeproj** in Xcode 16 or later. Under the Pocus target's **Signing & Capabilities**, select a team with CloudKit access and set a unique bundle identifier.
2. Register and select the same **iCloud** container for the Mac and iPhone builds, with **CloudKit** enabled. The **POCUS_CLOUD_CONTAINER** build setting defaults to **iCloud.** followed by the bundle identifier. Set it to the registered container identifier if you use a different one.
3. Run the **Pocus** scheme on **My Mac** and on an iPhone signed into the same iCloud account. Use the same CloudKit environment on both devices. For production distribution, deploy the development schema after the first timer save and a completed focus session create the two record types.

The signed Mac build uses macOS notification banners. Allow notifications when macOS asks after you start a timer. You can adjust banners and sounds under **System Settings → Notifications → Pocus**.

[Configure iCloud in Xcode](https://developer.apple.com/documentation/xcode/configuring-icloud-services) · [Deploy a CloudKit schema](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema)

With both apps open, timer changes propagate on the next iCloud refresh, which runs about every three seconds on an available connection. Both apps display the countdown from the same end time. If the connection drops, an already-loaded countdown continues on screen and timer controls become available again after reconnecting.

### Check on two devices

1. On either device, set both durations to one minute and wait for the other device to pick up the change.
2. Start a focus session from your Mac. On your iPhone, confirm the countdown matches, then pause and resume it. Confirm both actions reach your Mac.
3. Let the timer finish. Both devices should show a break ready to start, with exactly one minute-long entry in Focus history for the session. Complete the break and confirm the focus total is unchanged.
