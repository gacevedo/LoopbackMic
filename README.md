# LoopbackMic

A tiny macOS menu-bar app that exposes **system audio as a 2-channel input device** called
“LoopbackMic”, so Zoom, browsers and other apps that only read inputs 1-2 can capture what your
computer is playing.

- No driver to install: it uses a Core Audio process tap (macOS 26+) wrapped in a public aggregate device.
- Playback is **not** diverted: audio keeps going to your normal output (e.g. MOTU M4 headphones).
- The device exists only while the app is running and enabled.
- Apps can be left out of the capture (Zoom is excluded by default, so the call doesn't hear itself).

## Build & run

```sh
make app        # builds release binary, assembles + ad-hoc signs LoopbackMic.app
make run        # build and open
```

On first launch macOS asks for **System Audio Recording** permission: allow it
(System Settings → Privacy & Security → Screen & System Audio Recording, if you missed it).
If you rebuild and the device suddenly records silence, toggle that permission off and on.

Copy `LoopbackMic.app` to `/Applications` and add it under System Settings → General →
Login Items to start it automatically.

## Use

In Zoom: Settings → Audio → Microphone → **LoopbackMic**. In Chrome or other web apps, pick
LoopbackMic as the microphone.

Menu-bar icon (waveform):
- **Level meters**: while the menu is open, L/R meters show what the device is capturing and the
  icon's bars move with the audio. They read the device beside other apps, so they add no latency.
- **Enabled**: create or remove the device.
- **Leave out audio from**: toggle exclusion for Zoom, Teams, Chrome, Safari, Arc and Firefox.
  Changes apply live.
- **Open Config File… / Reload Config**

## Config

`~/.config/loopbackmic/config.json` (optional; all keys optional):

```json
{
  "deviceName": "LoopbackMic",
  "exclude": ["us.zoom.xos"],
  "startOnLaunch": true
}
```

`exclude` takes bundle IDs (find one with `osascript -e 'id of app "AppName"'`).

## Notes

- LoopbackMic only carries system audio, not your microphone.
- Code: `Sources/LoopbackMic/TapDevice.swift` (tap + aggregate device), `StatusMenu.swift` (UI),
  `Config.swift`, `main.swift`.

## License

Apache License 2.0. See [LICENSE](LICENSE).
