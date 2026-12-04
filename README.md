# Volume Mixer

A tiny macOS menu bar app that gives every app its own volume slider and mute button, like the Windows volume mixer.

macOS only has one system-wide volume. Volume Mixer sits in the menu bar (top right), and clicking it shows each app that can play sound with:

- a **volume slider** (0–100%)
- a **mute button**
- a green dot while the app is actually playing

Settings are remembered per app, so a muted app stays muted after it restarts.

## Download

[Download the latest version](https://github.com/Nikita-Shulga/volume-mixer/releases/latest) (`VolumeMixer-1.1-mac-universal.zip`). One app for both Apple Silicon and Intel Macs, macOS 14.2 or later.

Unzip it and drag **Volume Mixer** to Applications. The app isn't signed by Apple yet, so the first time you open it macOS blocks it: go to *System Settings → Privacy & Security* and click *Open Anyway*. If macOS says the app is damaged, run `xattr -cr "/Applications/Volume Mixer.app"` once.

## Which apps are listed

- Open apps that have registered with the macOS audio system (Core Audio)
- Apps that have done so before, remembered across restarts, so they appear as soon as they launch
- Web browsers, always
- Any app whose volume you changed

Apps like Finder or Numbers, which never set up audio, are hidden.

Helper processes are grouped under their app. For example, Chrome's helper processes show as one "Google Chrome" row, and Safari's WebKit audio process shows as "Safari". Sound from the iOS Simulator (including apps and web games running in it) is grouped under **Device Hub** (or **Simulator**), so muting that row silences the simulator.

## Resource usage

Volume Mixer does no polling. macOS notifies it when apps start or stop playing.

| App state | What runs |
|---|---|
| 100% | Nothing, the app's audio is untouched |
| Muted | macOS silences the app at the source; an idle device holds the mute, no audio thread runs |
| Lowered, while playing | One lightweight audio callback that scales the samples |
| Lowered, while silent | Nothing, the audio callback is stopped |

When idle, it uses 0% CPU and about 11 MB of memory.

## Requirements

- macOS 14.2 or later (uses Core Audio process taps)
- Xcode Command Line Tools to build (`xcode-select --install`)

## Build and install

```bash
./build.sh
cp -R "build/Volume Mixer.app" /Applications/
open "/Applications/Volume Mixer.app"
```

On first launch, macOS asks whether **Volume Mixer** may record system audio. Click **Allow**. Mute and volume only work with this permission; the app uses it to route an app's sound through its slider, and nothing is recorded or saved. If it is missing, the popover shows a banner with buttons to ask again or open System Settings.

`build.sh` signs the app ad hoc with a fixed designated requirement (its bundle identifier), so the permission survives rebuilds. If mute ever seems to do nothing, open **System Settings → Privacy & Security → Screen & System Audio Recording** and switch Volume Mixer off and on, or reset it with:

```bash
tccutil reset AudioCapture com.local.VolumeMixer
```

To start it automatically, tick **Launch at login** at the bottom of the popover.

## How it works

For each app you adjust, Volume Mixer creates a private [Core Audio process tap](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) with `muteBehavior = .muted`, which stops the app's sound from reaching the speakers directly:

- **Muted:** the tap is attached to a private aggregate device that is never started. Core Audio only applies a tap's mute once it is attached to a device, so this is what silences the app, at no CPU cost.
- **Lowered:** a private aggregate device reads the tap, multiplies the samples by the slider value (with a short ramp to avoid clicks), and plays them on the current output device.

Core Audio reuses process object IDs when one process exits and another starts, so Volume Mixer identifies each tapped process by object ID *and* PID. That way a restarted app (or a game reloaded in the simulator) is muted again straight away.

Taps and aggregate devices are private to the process, so if Volume Mixer quits or crashes, every app's sound goes back to normal.

| File | Purpose |
|---|---|
| `Sources/AppTap.swift` | Tap, aggregate device and real-time gain callback |
| `Sources/Mixer.swift` | App discovery, grouping, settings, applying taps |
| `Sources/MixerView.swift` | SwiftUI popover |
| `Sources/main.swift` | Menu bar item and app entry point |
| `build.sh` | Compiles, bundles, renders the icon and signs |

### Diagnostics

```bash
"/Applications/Volume Mixer.app/Contents/MacOS/VolumeMixer" --list
```

prints the apps Volume Mixer currently lists.

```bash
open -n "/Applications/Volume Mixer.app" --args --test-mute com.apple.dt.Devices 5 /tmp/mute.txt
```

mutes one app for a few seconds without changing saved settings, and logs what Volume Mixer saw. Core Audio confirms each mute in the system log (`log show --last 1m --predicate 'process == "coreaudiod" AND eventMessage CONTAINS "Muter"'`).

## Known limitations

- When a lowered app starts playing, there can be a very short moment of silence while its audio path starts.
- When a muted app starts a new audio process (for example, a game restarting), its first fraction of a second can be heard before the new process is muted.

## License

MIT. See [LICENSE](LICENSE).
