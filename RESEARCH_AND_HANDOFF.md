# UtterMutter — Research & Build Handoff

> **⚠️ STATUS (built): superseded in parts.** The app is now built and running.
> FluidAudio moved to **v0.15.4**, whose API differs from the 0.4 examples
> below: `initialize(models:)` → `loadModels(_:)`, and
> `transcribe(url, source:)` → `transcribe(url, decoderState: &state, language:)`
> (the `source:` arg is gone; a `TdtDecoderState` is required). Build via
> `./build_app.sh` (Swift Package — **no Xcode needed**). See `README.md` for
> the authoritative, current instructions. Keep this file for the research
> rationale (engine choice, architecture).

> **Purpose of this document.** This is a self-contained brief for an
> autonomous coding agent (or a developer) tasked with building **UtterMutter
> Local**, an on-device push-to-talk dictation app for macOS. It captures the
> goal, the researched technology decisions, the architecture, the exact
> third-party API surface, the build steps, known caveats, and a concrete task
> list. You should not need any external conversation history to proceed.
> Research current as of **July 2026**.

---

## 1. Goal

Build a native macOS app, similar in spirit to **Wispr Flow**, that lets the
user:

1. Press/hold a key anywhere in the system,
2. Speak,
3. Have the speech transcribed and inserted into whatever app currently has
   focus.

**Hard requirement:** transcription must run **fully locally / offline** — no
audio or text sent to any cloud service. (Note: Wispr Flow itself is *not*
fully local; it does cloud processing. The local-only requirement is the main
differentiator of this project.)

**Target activation UX for v1:** hold **Right ⌥ (Option)** to record, release
to transcribe and paste (push-to-talk).

---

## 2. Feasibility summary

Fully local dictation on Mac is a solved, mature problem in 2026. On Apple
Silicon there are several production-grade on-device speech-to-text engines
that require zero network access after an initial one-time model download.
Multiple open-source apps (VoiceInk, Spokenly, MacParakeet, TypeWhisper, Hex)
already ship this exact pattern.

The speech-to-text itself is roughly 10% of the work — it's a library call.
The other 90% is the macOS integration: a reliable global hotkey, microphone
capture, injecting text into the focused app, permissions, and menu-bar UX.

---

## 3. Technology decisions (with rationale)

### Chosen STT engine: FluidAudio + Parakeet TDT v3

- **FluidAudio** is an open-source (Apache-2.0) Swift SDK by FluidInference
  that runs speech models as CoreML on the **Apple Neural Engine (ANE)**,
  minimizing CPU/GPU use. It integrates in a few lines.
- It runs **NVIDIA's Parakeet TDT v3** (0.6B params), a Token-Duration
  Transducer model. Parakeet is the fastest local option for push-to-talk —
  roughly **~80ms latency** on Apple Silicon and very high real-time factor
  (~110× on an M4 Pro in batch mode) — and leads English word-error-rate
  benchmarks. v3 covers 25 European languages (plus Japanese/Chinese in newer
  builds) with auto language detection.
- This is the same stack VoiceInk and Spokenly use for local dictation.

### Alternatives considered

| Engine | Runtime | Strength | Why not (for v1) |
| --- | --- | --- | --- |
| **WhisperKit** (Argmax) | CoreML/ANE | ~99 languages, streaming, translation | Higher latency than Parakeet (150–300ms); pick this if broad non-European language coverage matters. |
| **Apple SpeechAnalyzer** | Built-in (macOS 26+) | Zero model download, minimal footprint | Newer API; less control; good lightweight fallback. |
| **parakeet-mlx / swift-parakeet-mlx** | MLX (GPU) | Same model | FluidInference archived their MLX Swift port; MLX runs on GPU and was too resource-heavy. Prefer the CoreML/ANE path (FluidAudio). |
| **whisper.cpp** | CPU/Metal | Runs on Intel Macs too | Slower; only needed if Intel support is required. |

**Language/hardware trade-off:** Parakeet requires Apple Silicon (or an NVIDIA
GPU). For non-European languages (Arabic, Hindi, etc.) or Intel Macs, swap to
WhisperKit or whisper.cpp.

---

## 4. Architecture

Flow: **hotkey down → start mic capture → hotkey up → stop capture →
transcribe file → paste text into focused app.**

Components (each a small Swift file, all included in this project):

- **UtterMutterApp.swift** — SwiftUI `@main` app. Renders a `MenuBarExtra`
  (menu-bar-only, no Dock icon) showing status and instructions. Uses an
  `AppDelegate` (`NSApplicationDelegateAdaptor`) to run setup at launch.
- **AppState.swift** — `@MainActor` `ObservableObject` singleton
  (`AppState.shared`). Wires hotkey callbacks to record → transcribe → paste,
  and publishes `status` / `lastText` / `isListening` for the UI.
- **HotKeyMonitor.swift** — global push-to-talk. Uses
  `NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged)` +
  a local monitor, watching **keyCode 61 (Right Option)**. A modifier key is
  used deliberately so keystrokes never leak into the focused app and no event
  interception is needed. Receiving global key events requires Accessibility
  trust.
- **AudioRecorder.swift** — `AVAudioEngine`; installs a tap on the input node
  and writes to a temp `.caf` file in the hardware's native format. FluidAudio
  down-converts to 16 kHz mono Float32 internally when handed the file URL.
- **Transcriber.swift** — `actor` wrapping FluidAudio's `AsrManager`.
  Lazy-loads the model, exposes `transcribe(url:) -> String`.
- **TextInjector.swift** — pastes into the focused app by stashing the
  clipboard, writing the text, synthesizing **⌘V** via `CGEvent`, then
  restoring the previous clipboard. Requires Accessibility.
- **Permissions.swift** — microphone (`AVCaptureDevice`) and Accessibility
  (`AXIsProcessTrustedWithOptions`) helpers.
- **UtterMutter.entitlements** — App Sandbox **off** (sandbox blocks global
  input + paste), Hardened Runtime audio-input allowed.

---

## 5. Exact FluidAudio API surface (verified)

**Repository:** https://github.com/FluidInference/FluidAudio
**Model card:** https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml
**License:** Apache-2.0 · **Minimum OS:** macOS 14 / iOS 17.

**Swift Package Manager:**
```swift
.package(url: "https://github.com/FluidInference/FluidAudio.git", from: "0.4.0")
```
When adding the package, add the **FluidAudio** *library* product to the app
target.

**Batch transcription (what v1 uses):**
```swift
import FluidAudio

let models = try await AsrModels.downloadAndLoad(version: .v3) // .v2 = English-only, higher recall
let asr = AsrManager()
try await asr.initialize(models: models)

// Handing a URL lets FluidAudio convert to 16 kHz mono Float32 via AudioConverter.
let result = try await asr.transcribe(audioURL, source: .microphone) // see caveat below
print(result.text)      // ASRResult also has .confidence and token timings
```

Other overloads:
```swift
transcribe(_ audioSamples: [Float], source:) async throws -> ASRResult
transcribe(_ buffer: AVAudioPCMBuffer, source:) async throws -> ASRResult
```

**Streaming (for the future live-preview feature):**
```swift
let manager = StreamingEouAsrManager(chunkSize: .ms160, eouDebounceMs: 1280)
try await manager.loadModels(modelDir: modelsURL)
_ = try await manager.process(audioBuffer: buffer)
let transcript = try await manager.finish()
await manager.reset()
// or SlidingWindowAsrManager for overlap + cancellation
```

**Audio format rule (important):** the CoreML models require **16 kHz mono
Float32**. Do **not** hand-decode audio (truncating WAV headers, casting bytes
to Int16) — that silently corrupts input and produces empty transcripts.
Always route through `AudioConverter` (passing a file URL to `transcribe`
handles this for you).

**Offline first-run:** `downloadAndLoad` fetches the ~0.5 GB model from Hugging
Face once. For a truly offline first launch, stage the CoreML bundle yourself
and use `AsrModels.load(...)` (see FluidAudio's "Manual Model Loading" guide).

**Language hint caveat:** as of early 2026, `ASRConfig` / `transcribe()` did
not expose a per-language forcing parameter (v3 auto-detects). This was an open
feature request — check the current API if forcing a language is needed.

---

## 6. Build & setup

### Option A — Xcode app target (recommended; matches included files)

1. Xcode → New → Project → macOS → **App**. Name `UtterMutter`, SwiftUI, Swift.
2. Delete the generated `ContentView.swift` and `UtterMutterApp.swift`, then
   drag in all files from `Sources/`.
3. Add the FluidAudio package (URL above), add the **FluidAudio** library to
   the target.
4. Info.plist keys:
   - `LSUIElement` (Application is agent) = **YES**
   - `NSMicrophoneUsageDescription` = "UtterMutter transcribes your speech on-device."
5. Signing & Capabilities: **remove App Sandbox**, keep Hardened Runtime, set
   *Code Signing Entitlements* to `UtterMutter.entitlements`.
6. Run (⌘R). Approve microphone; grant Accessibility (System Settings →
   Privacy & Security → Accessibility), relaunch. Model downloads once → menu
   shows "Ready".

### Option B — Swift Package (better for CLI/agent builds)

A `Package.swift` executable target can build headlessly with
`swift build`, which is friendlier to an automated environment. Caveats: you
must still supply the `Info.plist` (`LSUIElement`, mic usage string) and
entitlements for a proper `.app` bundle, and code-signing/Accessibility must be
handled for the hotkey + paste to work. If this repo does not yet contain a
`Package.swift`, generate one targeting macOS 14 with the FluidAudio dependency
and an executable target compiling the files in `Sources/`.

---

## 7. Permissions & entitlements

- **Microphone** — TCC prompt via `AVCaptureDevice.requestAccess(for: .audio)`;
  needs `NSMicrophoneUsageDescription`.
- **Accessibility** — required both to receive the global hotkey and to
  synthesize the ⌘V paste. Prompt via `AXIsProcessTrustedWithOptions`. The user
  must enable the app in System Settings → Privacy & Security → Accessibility.
- **App Sandbox must be OFF.** Sandboxed apps cannot monitor global input or
  post synthetic keystrokes.

---

## 8. Known limitations / things to verify in v1

1. **`source:` enum value.** Code uses `.microphone`. FluidAudio's docs
   examples use `.system`. If `.microphone` doesn't resolve on the installed
   version, switch to `.system`. **Action:** confirm the `AudioSource` cases in
   the resolved package and pick the correct one.
2. **First-recording race.** If the user holds the hotkey before the mic
   permission dialog resolves on first launch, `AVAudioEngine.start()` throws.
   Retrying after granting works. Consider gating recording on
   authorization status.
3. **No streaming preview.** v1 transcribes on key release. Live partial text
   requires `StreamingEouAsrManager` / `SlidingWindowAsrManager`.
4. **No text post-processing.** No punctuation cleanup, filler-word removal,
   custom vocabulary, or per-app behavior yet.
5. **Model download on first run.** Not offline until staged manually (§5).
6. **Apple Silicon only** in practice (Parakeet). Intel needs whisper.cpp.

---

## 9. Suggested roadmap (post-v1, effort order)

1. **Live streaming preview** while speaking (FluidAudio streaming managers).
2. **Settings window** to remap the hotkey (and support hold vs. toggle; a
   Carbon `RegisterEventHotKey` toggle is the alternative to the modifier-hold).
3. **Formatting/cleanup** pass (capitalization, punctuation, drop fillers).
4. **Custom vocabulary / word replacement** (e.g. "API", proper nouns).
5. **Per-app behavior** and multi-language selection.
6. Optional: package + notarize a distributable `.app` / DMG.

---

## 10. Agent task list (to reach a running app)

1. Verify environment: macOS 14+ and Apple Silicon; Xcode 15+ (or Swift 6
   toolchain for Package.swift builds).
2. Create the Xcode app target **or** generate `Package.swift` (§6).
3. Add the FluidAudio SPM dependency (`from: "0.4.0"`).
4. Add all `Sources/*.swift` files; set Info.plist keys and entitlements.
5. Resolve the `AudioSource` case (`.microphone` vs `.system`) — build and fix
   if needed (§8.1).
6. Build. Resolve any API drift against the current FluidAudio version using
   the repo/DeepWiki docs.
7. First run: grant Microphone + Accessibility; wait for model download.
8. Smoke test: hold Right Option, speak a sentence, release; confirm text is
   pasted into a focused text field (try TextEdit, then VS Code / browser).
9. Report any compile errors with the offending symbol so the API can be
   re-verified.

---

## 11. Sources (verify current API here)

- FluidAudio SDK — https://github.com/FluidInference/FluidAudio
- FluidAudio API docs — https://github.com/FluidInference/FluidAudio/blob/main/Documentation/API.md
- FluidAudio Getting Started — https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/GettingStarted.md
- Parakeet TDT v3 CoreML model card — https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml
- Whisper→Parakeet on Apple Silicon (background) — https://macparakeet.com/blog/whisper-to-parakeet-neural-engine/
- Engine comparison (Apple / Whisper / Parakeet / Qwen3) — https://dicta.to/blog/speech-to-text-engine-comparison-mac-2026/
- Reference OSS apps: MacParakeet (https://github.com/moona3k/macparakeet), TypeWhisper (https://github.com/TypeWhisper/typewhisper-mac)

*Model names, versions, latency figures, and API details reflect research as of
July 2026 and should be re-verified against the linked sources before/while
building.*
