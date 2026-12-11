# Whisper for iPhone (iOS App + Catppuccin Keyboard)

On-device OpenAI Whisper for iPhone powered by [WhisperKit](https://github.com/argmaxinc/WhisperKit) (Apple Neural Engine / Core ML) with a matching **Catppuccin** custom keyboard extension.

## What's Inside

- **`WhisperiOS`** — Main iOS app running OpenAI Whisper models (`tiny`, `base`, `small`, `large-v3 turbo`) 100% locally on your iPhone's Neural Engine, with a **Zero-Hop Background Audio Session** (`UIBackgroundModes: audio` + auto-sleep timer), live waveform recording, history, and all 4 Catppuccin flavors.
- **`WhisperKeyboard`** — Full Catppuccin daily-driver iOS Keyboard Extension (`UIInputViewController`) featuring:
  - **Full QWERTY + Numbers (`123`) + Symbols (`#+=`)** with Shift, Caps Lock, auto-capitalization, double-space `. `, haptic key feedback, and press-and-hold Backspace.
  - **On-Device Swipe-to-Type (Glide Typing):** Drag across letters with a glowing Mauve→Sapphire trail to swipe words (including contractions like `don't`, `I'm`, `that's`), with 3 live tap-to-swap suggestion chips and iOS `UITextChecker` completions.
  - **Zero-Hop Whisper Dictation Bar:** Compact top bar with one-tap **Speak** (morphs into a live pulsing waveform + **Insert** / **Cancel** strip without leaving your app), **Undo**, and **Insert Last**.

## Deploy to Your iPhone (Xcode)

1. Install **Xcode** from the Mac App Store (free).
2. Open **`ios/WhisperiOS.xcodeproj`** in Xcode (Xcode will automatically fetch the `WhisperKit` Swift Package).
3. Select the **WhisperiOS** project in the sidebar → **Signing & Capabilities**:
   - Select your Apple ID under **Team** for **both** the `WhisperiOS` and `WhisperKeyboard` targets.
   - *(Optional — Paid Apple Developer account only)*: Add the **App Groups** capability (`group.com.runyourluck.whisperios`) to both targets for instant zero-clipboard handoff. *(Free Apple ID builds work automatically via URL scheme + clipboard fallback.)*
4. Connect your iPhone, choose it as the Run destination, and press **`⌘R`** to install.
5. On your iPhone:
   - Trust your developer certificate once under **Settings → General → VPN & Device Management**.
   - Enable the keyboard under **Settings → General → Keyboard → Keyboards → Add New Keyboard… → Whisper**, then tap **Whisper → Allow Full Access → ON**.
   - Tap the **🌐 Globe** key in any app (Messages, Slack, Safari, Notes, Mail) to use your Catppuccin Whisper keyboard!

## Privacy & Offline Architecture

- **100% On-Device:** All speech recognition runs locally on your iPhone's Apple Neural Engine via WhisperKit. Temporary `.wav` recordings are deleted immediately after each transcription.
- **Zero Cloud Servers:** After the one-time Core ML model download, dictation works completely offline — even in Airplane Mode.
- **Why "Allow Full Access" is needed:** iOS requires **Allow Full Access** for local App Group IPC, clipboard fallback, and opening `WhisperiOS` — `WhisperKeyboard` contains zero networking code and never sends audio or text over the internet.

## Regenerating the Xcode Project

If you edit `ios/project.yml`, regenerate `WhisperiOS.xcodeproj` with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd ios && xcodegen generate
```
