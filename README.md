# LoopbackMic

A tiny macOS menu-bar app that exposes **system audio as a 2-channel input device** called
“LoopbackMic”, so Zoom, browsers and other apps that only read inputs 1-2 can capture what your
computer is playing.

- No driver to install: it uses a Core Audio process tap (macOS 26+) wrapped in a public aggregate device.
- Playback is **not** diverted: audio keeps going to your normal output (e.g. MOTU M4 headphones).
- The device exists only while the app is running and enabled.
- Capture everything except chosen apps (Zoom is excluded by default, so the call doesn't hear itself),
  or only chosen apps (e.g. just your instrument app, so notifications and browser audio stay out).

## Build & run

```sh
make app        # builds release binary, assembles + ad-hoc signs LoopbackMic.app
make run        # build and open
make test       # run unit tests
```

LoopbackMic asks for **System Audio Recording** permission when capture is first enabled (at
launch, by default). If it's denied, capture stays disabled and the menu offers **Open Privacy
Settings…** (System Settings → Privacy & Security → Screen & System Audio Recording).
If you rebuild and the device suddenly records silence, toggle that permission off and on.

Copy `LoopbackMic.app` to `/Applications` and add it under System Settings → General →
Login Items to start it automatically.

## Use

In Zoom: Settings → Audio → Microphone → **LoopbackMic**. In Chrome or other web apps, pick
LoopbackMic as the microphone.

Menu-bar icon (waveform): the waveform turns red when enabled.
- **Level meters**: while the menu is open, L/R meters show what the device is capturing and the
  icon's bars move with the audio. They read the device beside other apps, so they add no latency.
- **Enabled** (⌘E, or right-click the icon): enable or disable capture (creates or removes the device).
- **Capture**: *All apps except checked* or *Only checked apps*.
- **Leave out audio from** (all-apps mode): toggle exclusion for Zoom, Teams, Chrome, Safari,
  Firefox, any running app, and apps already excluded.
- **Capture audio from** (only mode): toggle any running app, plus apps already included.
- Changes apply live, and keep applying when an app relaunches.
- **Open Config File… / Reload Config**

## Config

`~/.config/loopbackmic/config.json` (optional; all keys optional):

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
- Code: `Sources/LoopbackMic/TapDevice.swift` (tap + aggregate device), `StatusMenu.swift` (UI),
  `Config.swift`, `main.swift`.

## License

Apache License 2.0. See [LICENSE](LICENSE).
