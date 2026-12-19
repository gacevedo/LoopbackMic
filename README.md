# LoopbackMic

A tiny macOS menu-bar app that exposes **system audio as a 2-channel input device** called
“LoopbackMic”, so Zoom, browsers and other apps that only read inputs 1-2 can capture what your
computer is playing.

- No driver to install: it uses a Core Audio process tap (macOS 26+) wrapped in a public aggregate device.
- Playback is **not** diverted: audio keeps going to your normal output (e.g. MOTU M4 headphones).
- The device exists only while the app is running and enabled.
- Capture everything except chosen apps (Zoom is excluded by default, so the call doesn't hear itself),
  or only chosen apps (e.g. just your instrument app, so notifications and browser audio stay out).

## Install

Requires macOS 26 or later.

1. Download `LoopbackMic.zip` from the [latest release](https://github.com/gacevedo/LoopbackMic/releases/latest).
2. Unzip it and move `LoopbackMic.app` to `/Applications`.
3. Remove the quarantine mark macOS put on the download:

   ```sh
   xattr -dr com.apple.quarantine /Applications/LoopbackMic.app
   ```

4. Open LoopbackMic. It runs in the menu bar, so it has no Dock icon.

LoopbackMic isn't signed with an Apple Developer ID, so without step 3 macOS refuses to open it
("Apple could not verify LoopbackMic is free of malware…"). Instead of the command, you can try
to open the app once, then go to System Settings → Privacy & Security, click **Open Anyway**
next to the LoopbackMic message, and confirm with your password.

**Updating:** quit LoopbackMic, replace the app in `/Applications` with the new one, and run the
`xattr` command again. macOS may ask for System Audio Recording permission again after an
update. If the device records silence after updating, turn LoopbackMic's permission off and on
in System Settings → Privacy & Security → Screen & System Audio Recording.

## Build from source

```sh
make app        # builds release binary, assembles + ad-hoc signs LoopbackMic.app
make run        # build and open
make test       # run unit tests
make zip        # build LoopbackMic.zip for a release
make version    # print the version the build will get
make icon       # regenerate Resources/AppIcon.icon from Tools/make-icon.swift
```

LoopbackMic asks for **System Audio Recording** permission when capture is first enabled (at
launch, by default). If it's denied, capture stays disabled and the menu offers **Open Privacy
Settings…** (System Settings → Privacy & Security → Screen & System Audio Recording).
If you rebuild and the device suddenly records silence, toggle that permission off and on.

Copy `LoopbackMic.app` to `/Applications` and turn on **Launch at login** in Settings to start
it automatically.

## Use

In Zoom: Settings → Audio → Microphone → **LoopbackMic**. In Chrome or other web apps, pick
LoopbackMic as the microphone.

Menu-bar icon (waveform): the waveform turns red when enabled.
- **Level meters**: while the menu is open, L/R meters show what the device is capturing and the
  icon's bars move with the audio. They read the device beside other apps, so they add no latency.
- **Enabled** (⌘E, or right-click the icon): enable or disable capture (creates or removes the device).
- **Capture**: *All apps (except …)* or *Only …*, switching between the two app lists.
- **Settings…** (⌘,): opens the Settings window.
- **Reload Config** (⌘R): picks up changes made to the config file by hand.

Settings window:
- **Launch at login**: adds LoopbackMic to System Settings → General → Login Items. Move the app
  to `/Applications` first. If you turn it off in System Settings, Settings offers a link back there.
- **Enable capture when LoopbackMic starts** (`startOnLaunch`).
- **Device name**: the input other apps see. Click the pencil to rename; Return saves, Escape
  cancels. The device is renamed in place, so apps using it keep it, though some show the new name
  only after they refresh their device list.
- **Capture**: *All apps except* or *Only these apps*, with the list of apps for that mode.
  **Add App** offers Zoom, Teams, Chrome, Safari, Firefox (for exclusion) and any running app;
  **Choose App…** picks any app from disk.
- Changes are saved to the config file and apply live, and keep applying when an app relaunches.

## Config

Settings are stored in `~/.config/loopbackmic/config.json` (optional; all keys optional). You can edit it by hand and choose **Reload Config**:

```json
{
  "deviceName": "LoopbackMic",
  "mode": "all",
  "exclude": ["us.zoom.xos"],
  "include": [],
  "startOnLaunch": true
}
```

`mode` is `"all"` (capture everything except `exclude`) or `"only"` (capture just `include`).
Both lists take bundle IDs (find one with `osascript -e 'id of app "AppName"'`).
Some apps play audio from a helper process instead of the app itself; LoopbackMic matches the
helper too for Safari (`com.apple.WebKit.GPU`, which also covers Mail and other WebKit-based apps),
Chrome and Arc. A site in an excluded browser can still use LoopbackMic as its microphone.

## Notes

- LoopbackMic only carries system audio, not your microphone.
- **Every app that records from LoopbackMic needs System Audio Recording permission**, not just
  LoopbackMic itself. Without it the app can select the device but receives silence. Add the app in
  System Settings → Privacy & Security → Screen & System Audio Recording → System Audio Recording
  Only, then restart it. For a website, add the browser.
- To test capture from a browser, run `make test-page` and open
  `http://localhost:8765/capture-test.html`. It shows input levels and checks whether the
  browser's own audio leaks into the capture.
- Code: `Sources/LoopbackMic/TapDevice.swift` (tap + aggregate device), `ConfigController.swift`
  (shared state: saves and applies changes), `StatusMenu.swift` (menu bar), `SettingsView.swift` and
  `SettingsWindow.swift` (Settings), `LaunchAtLogin.swift`, `AppCatalog.swift`, `Config.swift`, `main.swift`.

## Releasing

Versions follow `MAJOR.MINOR.PATCH` and come from git tags; nothing in the repo needs bumping.
Tag a commit on `main` and push the tag:

```sh
git tag v0.2.0
git push origin v0.2.0
```

The Release workflow tests and builds the app, stamps it with version `0.2.0` and build number
(the commit count), ad-hoc signs it, and publishes a GitHub release with `LoopbackMic.zip` and
notes generated from the commits since the last tag. Untagged local builds get a version like
`0.2.0-dev+abc1234`.

## License

Apache License 2.0. See [LICENSE](LICENSE).
