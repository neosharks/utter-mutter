<div align="center">

<img src="Icon/icon_1024.png" width="120" alt="UtterMutter icon" />

# UtterMutter

**On-device push-to-talk dictation for macOS.**
Hold a key, talk, release — your words are typed into whatever app has focus.
Nothing ever leaves your Mac.

`macOS 14+` · `Apple Silicon` · `100% offline after one download`

</div>

---

## Download

**[⬇ Download UtterMutter.dmg](https://github.com/neosharks/utter-mutter/releases/latest/download/UtterMutter.dmg)**  ·  Apple Silicon  ·  macOS 14+

1. Open the DMG, drag **UtterMutter** into **Applications**.
2. **First launch (one time):** right-click **UtterMutter** in Applications → **Open** → **Open** again.
   *(Or in Terminal: `xattr -cr /Applications/UtterMutter.app`.)*
3. Grant **Microphone** + **Accessibility** from the popover, then tap **Download English model**.

> **Why the extra step?** UtterMutter is free and open-source and **not notarized by
> Apple** (that needs the paid Developer Program). macOS quarantines downloaded
> un-notarized apps, so the first open needs a right-click → Open (or the `xattr`
> command) to clear the quarantine — once. After that it launches normally. The app
> itself is fully on-device; nothing leaves your Mac.

Prefer to build it yourself (no unblock step)? See [Build & run](#build--run).

---

## What it is

UtterMutter is a tiny menu-bar app. Press and hold a key (default **Right ⌥ Option**),
speak, let go — the transcription is inserted at your cursor in any app: notes,
browser, chat, code, terminal.

All speech recognition runs **locally on the Apple Neural Engine** using
**FluidAudio + Parakeet TDT**. After a one-time model download it works fully
offline, forever. No account. No cloud. No history. No telemetry.

## Why

- **Private by design.** Your audio and text never touch a network. There's no
  server to trust because there's no server.
- **Simple.** Install, download the model once, pick a hotkey — done. No login,
  no dashboard, no clutter. Two toggles do the whole job.
- **Fast.** Parakeet TDT leads the Open ASR Leaderboard for English while
  running ~10× faster than Whisper Large V3 Turbo — the transcript is usually
  ready before you finish moving your hand off the key.

## Features

- 🎙 **Push-to-talk** (hold) or **toggle** (tap to start/stop).
- ⌨️ **Configurable hotkey** — Right/Left Option, Right Control, Right Command, or Fn.
- 🌊 **Live waveform** overlay that reacts to your voice (Siri-style, colorful).
- 👀 **Optional live preview** — see words appear as you speak (off by default).
- ✍️ **Three insert modes** — paste (⌘V), type-it-out (for paste-blocking apps), or copy-only.
- 🔤 **Text tidy-up** — trims, capitalizes, and applies your custom word fixes (`gpt` → `GPT`).
- 🎚 **Mic picker** — choose any input device; the current mic is shown in the overlay.
- 🔒 **Fully on-device** — the model is cached locally and used offline.

## Requirements

- macOS **14 (Sonoma)** or later (built & tested on macOS 26).
- **Apple Silicon** (M1 or newer).
- The Swift toolchain — full Xcode **or** just the Command Line Tools
  (`xcode-select --install`). **No `.xcodeproj` needed.**

## Build & run

```bash
# One-time: create a stable local signing identity so macOS keeps your
# Microphone/Accessibility grants across rebuilds.
./make_signing_cert.sh

# Build UtterMutter.app (first build compiles FluidAudio — a few minutes) and launch.
./build_app.sh --run
```

`build_app.sh` compiles a Swift Package executable and wraps it into a signed
`UtterMutter.app` with the right `Info.plist` (menu-bar-only agent, mic usage
string) and entitlements (App Sandbox off, mic allowed).

To iterate on code without bundling: `swift build && swift run UtterMutter`.

## First launch (grant two permissions, once)

The app requests these on first run — grant both from the popover's status rows
(tap a ⚠️ row) or in System Settings:

1. **Microphone** — to hear you. (Recording is silent without it.)
2. **Accessibility** — to receive the global hotkey and insert text.

Then tap **Download English model** in the popover (one-time, ~0.6 GB). When the
menu shows **Ready**, you're set — offline from here on.

## Using it

Hold **Right ⌥ Option**, talk, release → text appears at your cursor.
Prefer tapping? Switch to **Toggle** in Settings.

## Settings (⌘,)

| Setting | What it does |
| --- | --- |
| **Microphone** | Which input device to record from. |
| **Push-to-talk key** | Right/Left Option, Right Control, Right Command, or Fn. |
| **Activation** | Hold (push-to-talk) or Toggle (tap to start/stop). |
| **Insert text by** | Paste (⌘V), Type it out, or Copy-only. |
| **Recording overlay** / **sounds** | Toggle the floating waveform and start/stop chimes. |
| **Live preview while speaking** | Show partial text live (uses more power; off by default). |
| **Formatting** | Capitalize the first letter (always trims/de-spaces). |
| **Words** | Whole-word, case-insensitive replacements. |

## How it works

```
hold key → capture mic (AVAudioEngine) → release → Parakeet transcribe → format → insert
```

- **Engine:** [FluidAudio](https://github.com/FluidInference/FluidAudio) runs
  **Parakeet TDT 0.6b v2** (English) as CoreML on the Apple Neural Engine.
- **Insert:** clipboard-stash + synthesized ⌘V (or direct keystrokes / copy-only).
- **Live preview** (optional) uses FluidAudio's sliding-window streaming with a
  small window so partials appear as you talk — while the *inserted* text stays
  the higher-quality batch result.

## Privacy

Everything runs on your Mac. The only network access is the **one-time model
download** from Hugging Face. After that you can pull the plug — it still works.
No analytics, no accounts, no stored history.

## Verify the engine (no mic, headless)

```bash
say -o /tmp/t.aiff "testing one two three, the quick brown fox"
swift run UtterMutterVerify /tmp/t.aiff            # batch
swift run UtterMutterVerify /tmp/t.aiff --stream    # streaming
```

## Project layout (`Sources/`)

| File | Role |
| --- | --- |
| `UtterMutterApp.swift` | Menu-bar entry + Settings scene + launch hook. |
| `MenuContentView.swift` | Popover UI + animated dictation button. |
| `AppState.swift` | Orchestrates record → transcribe → insert. |
| `Transcriber.swift` | FluidAudio / Parakeet wrapper (batch + streaming). |
| `AudioRecorder.swift` | Mic capture, device routing, live level. |
| `AudioDevices.swift` | CoreAudio input-device enumeration. |
| `HotKeyMonitor.swift` | Global push-to-talk modifier key. |
| `TextInjector.swift` | Paste / type / copy delivery. |
| `TextFormatter.swift` | Trim, capitalize, custom replacements. |
| `RecordingHUD.swift` | Floating overlay: waveform + live preview. |
| `WaveViews.swift` | Animated wave-bar & Siri-style wave components. |
| `SettingsStore.swift` / `SettingsView.swift` | Persisted settings + UI. |
| `Sounds.swift` | Synthesized start/stop/error chimes. |
| `Permissions.swift` | Microphone + Accessibility helpers. |

## Limitations

- **English** (Parakeet v2). Other languages would need a different model.
- **Apple Silicon only** (Parakeet requires the Neural Engine / a supported GPU).
- Transcribes on key release; live preview is a best-effort partial view.

## Credits

- [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0) — CoreML ASR SDK.
- NVIDIA **Parakeet TDT** — the speech model.

## License

MIT — see [LICENSE](LICENSE).
