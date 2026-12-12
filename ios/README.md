# Pepper for iPhone (iOS App + Catppuccin Swipe Keyboard)

On-device speech-to-text for iPhone powered by [WhisperKit](https://github.com/argmaxinc/WhisperKit) (OpenAI Whisper on Apple Neural Engine / Core ML) with a full **Catppuccin** QWERTY + Swipe-to-Type custom keyboard extension.

## What's Inside

- **`Pepper`** (`com.runyourluck.pepper`) — Main iOS app running OpenAI Whisper models (`Tiny 39M`, `Base 74M`, `Small 244M`, `Large v3 Turbo 809M`) 100% locally on your iPhone's Neural Engine, with a **Zero-Hop Background Audio Session** (`UIBackgroundModes: audio` + auto-sleep timer), hands-free silence auto-stop (VAD), live waveform recording, history, all 4 Catppuccin flavors, and 5 switchable dog Home Screen icons.
- **`PepperKeyboard`** (`com.runyourluck.pepper.keyboard`) — Full Catppuccin daily-driver iOS Keyboard Extension (`UIInputViewController`) featuring:
  - **Full QWERTY + Numbers (`123`) + Symbols (`#+=`)** with Shift, Caps Lock, auto-capitalization, double-space `. `, haptic key feedback, and press-and-hold Backspace.
  - **120 Hz On-Device Swipe-to-Type (Glide Typing):** Native UIKit touch overlay with a glowing Mauve→Sapphire trail, contraction support (`don't`, `I'm`, `that's`), 3 live tap-to-swap suggestion chips, and iOS `UITextChecker` completions.
  - **Zero-Hop Live Streaming Dictation Bar:** Compact top bar with one-tap **Speak** that streams words directly into your chat box as you talk and auto-stops when you pause, with **Undo** and **Insert Last**.

## Deploy to Your iPhone (Xcode)

1. Install **Xcode** from the Mac App Store (free).
2. Open **`ios/WhisperiOS.xcodeproj`** in Xcode (Xcode will automatically fetch the `WhisperKit` Swift Package).
3. Select the project in the sidebar → **Signing & Capabilities**:
   - Select your Apple ID under **Team** for **both** the `WhisperiOS` (`Pepper`) and `WhisperKeyboard` (`PepperKeyboard`) targets. *(No paid Developer Account or App Groups required — Zero-Hop dictation uses strictly local `127.0.0.1` loopback + private team pasteboard IPC!)*
4. Connect your iPhone, choose it as the Run destination, and press **`⌘R`** to install.
5. On your iPhone:
   - Trust your developer certificate once under **Settings → General → VPN & Device Management**.
   - Enable the keyboard under **Settings → General → Keyboard → Keyboards → Add New Keyboard… → Pepper**, then tap **Pepper → Allow Full Access → ON**.
   - Open **Pepper**, toggle **Zero-Hop Keyboard** ON, then tap the **🌐 Globe** key in any app (Messages, Slack, Safari, Notes, Mail) to use your Catppuccin Pepper keyboard!

## Privacy & Offline Architecture

- **100% On-Device:** All speech recognition runs locally on your iPhone's Apple Neural Engine via WhisperKit.
- **Zero Cloud Servers:** After the one-time Core ML model download, dictation works completely offline — even in Airplane Mode.
- **Why "Allow Full Access" is needed:** iOS requires **Allow Full Access** for local `127.0.0.1` loopback IPC and opening `Pepper` — `PepperKeyboard` contains zero internet networking code and never sends audio or text off your device.

## Regenerating the Xcode Project

If you edit `ios/project.yml`, regenerate `WhisperiOS.xcodeproj` with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
cd ios && xcodegen generate
```
