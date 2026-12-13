# Pepper

A native SwiftUI **macOS desktop dashboard**, global **`Fn` (🌐)** speech-to-text app, and **zero-hop iPhone keyboard** powered by [OpenAI Whisper](https://github.com/openai/whisper) and styled with [Catppuccin](https://github.com/catppuccin/catppuccin) — running **100% locally & offline** on Apple Silicon.

![macOS](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-cba6f7?style=flat-square&logo=apple&logoColor=1e1e2e)
![iOS](https://img.shields.io/badge/iOS-17%2B%20Keyboard-f5c2e7?style=flat-square&logo=apple&logoColor=1e1e2e)
![SwiftUI](https://img.shields.io/badge/UI-Native%20SwiftUI-89b4fa?style=flat-square&logo=swift&logoColor=1e1e2e)
![OpenAI Whisper](https://img.shields.io/badge/Engine-OpenAI%20Whisper-a6e3a1?style=flat-square)
![Offline](https://img.shields.io/badge/Privacy-100%25%20Offline-94e2d5?style=flat-square)
![License](https://img.shields.io/badge/License-MIT-f9e2af?style=flat-square)

<p align="center">
  <img src="docs/screenshots/studio-mocha.png" alt="Pepper Studio — Catppuccin Mocha" width="100%" />
</p>

---

## Why Pepper Was Built (Privacy-First & 100% Offline)

Most modern dictation tools stream your microphone audio to cloud servers, charge monthly subscriptions, and store your transcripts off-device. **Pepper** was built to deliver the same fast, effortless dictation experience — global **`Fn`** key on macOS and a **full swipe-to-type + zero-hop dictation keyboard** on iPhone — while keeping **every word strictly on your own hardware**:

- **Zero servers, zero cloud APIs, zero telemetry:** No API keys, no analytics, and no outbound networking code (`URLSession` is not used anywhere in Pepper for macOS or iOS).
- **Runs completely offline (even in Airplane Mode):**
  - **macOS:** Runs OpenAI Whisper locally on Apple Silicon via Python + PyTorch (`openai-whisper`).
  - **iOS:** Runs OpenAI Whisper Core ML models locally on the Apple Neural Engine via [WhisperKit](https://github.com/argmaxinc/WhisperKit).
  - **Zero-hop iOS Keyboard IPC:** Communicates strictly on-device via local `127.0.0.1` loopback + private team pasteboard + Darwin notifications (no App Group or paid Apple Developer account required).
- **Only one-time network use:** Internet access is only needed the first time you download a Whisper model weight file (cached locally in `~/.cache/whisper` on Mac and on-device app storage on iPhone). After that, transcription works completely offline.
- **Why iOS prompts for "Allow Full Access":** Apple groups local loopback communication, clipboard access, and opening the companion app under the same "Allow Full Access" toggle as internet access — Pepper's keyboard never connects to the internet.

---

## Screenshots

| Global `Fn` (🌐) Dictation | Local Model Manager |
| :---: | :---: |
| <img src="docs/screenshots/fn-dictation-mocha.png" alt="Pepper Fn Dictation Dashboard" width="100%" /> | <img src="docs/screenshots/models-mocha.png" alt="Pepper Local Model Manager" width="100%" /> |

---

## Highlights

- **Global `Fn` (🌐) Dictation Anywhere (macOS):** Dictate into *any* Mac app (Slack, Notes, Chrome, VS Code, Terminal, Mail) with a floating non-activating HUD pill and automatic cursor paste (with optional clipboard restore). Toggle seamlessly between:
  - **Hold `Fn`** (Push-to-Talk)
  - **Double-tap `Fn`** (Hands-free Toggle; `Esc` cancels)
- **Catppuccin Dashboard (All 4 Flavors + 5 Custom Dog App Icons):** Switch live between **Mocha**, **Macchiato**, **Frappé**, and **Latte** themes and pick from **5 Catppuccin dog app icons** (**Mocha**, **Macchiato**, **Frappé**, **Latte**, and **Deep**) right from the navigation rail (synced live to your macOS Dock & iPhone Home Screen).
- **Studio Workspace:** Side-by-side **Drag & Drop Audio/Video** (`MP3`, `WAV`, `M4A`, `MP4`, `MOV`, `FLAC`, `OGG`, `WebM`, `AAC`, `AIFF`, `MKV`) and **Live Microphone** recording with real-time waveform visualization and built-in audio preview scrubbing.
- **Interactive Transcript Canvas:** Switch between editable **Plain Text** and searchable **Timestamps** (click any timestamp to jump audio playback to that moment). Export to **TXT**, **SRT**, **VTT**, or **JSON**.
- **Local Model Manager with Full Specs:** Compare and manage all 6 OpenAI Whisper models (`tiny` `39M`, `base` `74M`, `small` `244M`, `medium` `769M`, `turbo` `809M`, `large-v3` `1.55B`) with parameter counts, disk/RAM specs, encoder/decoder layer architecture, speed/accuracy meters, live download progress, and cache cleanup.

### 5 Catppuccin App Icons

| Mocha | Macchiato | Frappé | Latte | Deep |
| :---: | :---: | :---: | :---: | :---: |
| <img src="assets/icons/dog-mocha.png" width="84" /> | <img src="assets/icons/dog-macchiato.png" width="84" /> | <img src="assets/icons/dog-frappe.png" width="84" /> | <img src="assets/icons/dog-latte.png" width="84" /> | <img src="assets/icons/dog-mocha-deep.png" width="84" /> |

---

## Quick Install (Apple Silicon macOS)

### Prerequisites
- macOS 14.0+ on Apple Silicon (`arm64`)
- Python 3.10+ (`python3`)
- Xcode Command Line Tools (`xcode-select --install`)

### One-Command Setup
```bash
git clone https://github.com/RunYourLuck/pepper.git
cd pepper
./scripts/setup.sh
```

This creates a local Python `.venv`, installs `openai-whisper` + bundled FFmpeg (`imageio-ffmpeg`), compiles the native SwiftUI app, generates `Pepper.icns`, ad-hoc signs the bundle, and installs **`/Applications/Pepper.app`**.

### Setting Up Global `Fn` (🌐) Dictation
1. Open **Pepper** → **Fn Dictation** tab.
2. Click **Grant Accessibility…** and enable **Pepper** under **System Settings → Privacy & Security → Accessibility**.
3. Click **Keyboard 🌐…** and set **"Press 🌐 key to"** → **Do Nothing** so macOS doesn't trigger the Emoji picker or Apple Dictation.

---

## Keyboard Shortcuts (macOS)

| Shortcut | Action |
| --- | --- |
| **Hold `Fn`** or **Double-tap `Fn`** | Global speech-to-text anywhere on macOS |
| `Esc` | Cancel active `Fn` dictation |
| `⌘O` | Open audio or video file |
| `⇧⌘R` | Start / stop microphone recording in Studio |
| `⌘↩` | Transcribe selected file |

---

## Pepper for iPhone + Custom Keyboard (`ios/`)

This repository also includes a native **iOS 17+ SwiftUI app + Custom Keyboard Extension** in [`ios/`](ios/README.md) powered by [WhisperKit](https://github.com/argmaxinc/WhisperKit) (on-device Apple Neural Engine / Core ML) and styled with the same 4 **Catppuccin** flavors + 5 dog Home Screen icons:

- **Main App (`Pepper`):** Records and transcribes locally on your iPhone's Neural Engine (`Tiny 39M`, `Base 74M`, `Small 244M`, `Large v3 Turbo 809M`), with live waveform visualization, hands-free silence auto-stop (VAD), model specs, history, and keyboard setup playground.
- **Custom Keyboard (`PepperKeyboard`):** A full daily-driver Catppuccin keyboard with **QWERTY**, **Numbers (`123`)**, **Symbols (`#+=`)**, **120 Hz Swipe-to-Type (glide typing)** with a glowing Mauve→Sapphire trail, live top-3 word predictions, auto-capitalization, double-space period, press-and-hold Backspace, and a one-tap **Zero-Hop Speak** bar on top for live streaming in-place dictation.
- **Deploy to your iPhone:** Open `ios/WhisperiOS.xcodeproj` in Xcode, select your Apple ID under **Signing & Capabilities** for both targets, connect your iPhone, and press `⌘R`. See [`ios/README.md`](ios/README.md) for full setup instructions.

---

## Pepper for Android (`android/`)

An older Android phone can run the same idea: on-device Whisper dictation and a Catppuccin keyboard, without a cloud speech API.

- **App:** Record, transcribe with quantized `whisper.cpp` models (`Tiny`, `Base`, `Small`), keep a short history, and switch Mocha / Macchiato / Frappé / Latte.
- **Keyboard:** QWERTY, numbers, symbols, swipe-to-type, prefix suggestions, and a **Speak** key that types the transcript into the focused field. Pause to finish when auto-stop is on.
- **Old phones:** The default model is Tiny (`ggml-tiny-q5_1`, about 31 MB). Use Base if the phone has 3 GB of RAM or more. Android 8.0 (API 26) or newer, 32-bit or 64-bit ARM.

Build and install steps are in [`android/README.md`](android/README.md). The first model download needs Wi‑Fi. After that, dictation works offline.

## Architecture

```text
pepper/
├── Sources/WhisperApp/          # Native SwiftUI + AppKit + AVFoundation macOS app
│   ├── WhisperAppMain.swift     # App lifecycle, hidden titlebar window, menu commands
│   ├── ContentView.swift        # Navigation rail, top bar, Studio dashboard
│   ├── DashboardViews.swift     # Fn Dictation, History, and Models dashboard views
│   ├── CatppuccinTheme.swift    # Mocha, Macchiato, Frappé, Latte palettes + 5 dog icons
│   ├── FnDictationManager.swift # Global Fn (keyCode 63) state machine
│   ├── DictationHUD.swift       # Non-activating floating HUD NSPanel
│   ├── TextInjector.swift       # Accessibility check + Cmd+V paste + clipboard restore
│   ├── MenuBarController.swift  # NSStatusItem menu bar controls
│   ├── WhisperEngine.swift      # Persistent Python OpenAI Whisper worker bridge (NDJSON)
│   ├── AudioRecorder.swift      # AVAudioRecorder with real-time dB metering
│   ├── AudioPlayer.swift        # AVAudioPlayer for segment timestamp playback
│   └── TranscriptExporter.swift # TXT, SRT, VTT, and JSON formatting & NSSavePanel
├── ios/                         # Native iOS 17+ WhisperKit app + Swipe Keyboard Extension
├── android/                     # Android 8+ app + Catppuccin keyboard, whisper.cpp on the CPU
├── assets/icons/                # 5 Catppuccin dog icons (Mocha, Macchiato, Frappé, Latte, Deep)
├── backend/
│   └── whisper_worker.py        # Persistent OpenAI Whisper NDJSON worker + progress hooks
├── scripts/
│   ├── setup.sh                 # One-command venv + build + install
│   ├── build_app.sh             # Swift compiler, Info.plist, icon, codesign & install
│   └── generate_icon.swift      # Native CoreGraphics macOS squircle .icns generator
└── requirements.txt             # openai-whisper, imageio-ffmpeg, truststore
```

---

## Rebuilding After Edits

```bash
./scripts/build_app.sh --install
```

---

## Credits & License

- Speech recognition powered by [OpenAI Whisper](https://github.com/openai/whisper) & [WhisperKit](https://github.com/argmaxinc/WhisperKit) (MIT License)
- Color palettes from [Catppuccin](https://github.com/catppuccin/catppuccin) (MIT License)
- Released under the [MIT License](LICENSE)
