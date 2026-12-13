# Pepper for Android

On-device dictation and a Catppuccin keyboard for an Android phone. Speech stays on the phone. The only network use is the one-time Whisper model download.

This build targets Android 8.0 and newer, including older 32-bit (`armeabi-v7a`) and 64-bit (`arm64-v8a`) phones. Tiny is the default model.

## Build

From the repository root:

```bash
git submodule update --init --recursive
cd android
./gradlew assembleDebug
```

The debug APK is `android/app/build/outputs/apk/debug/app-debug.apk`.

You need JDK 17 or newer, the Android SDK (API 34), NDK 26.3, and CMake 3.22. Point `android/local.properties` at the SDK:

```properties
sdk.dir=/path/to/Android/Sdk
```

## Install on the phone

1. Copy `app-debug.apk` to the phone, or install it over USB:

   ```bash
   adb install -r app/build/outputs/apk/debug/app-debug.apk
   ```

2. Open **Pepper**. Allow the microphone when asked.
3. On the **Models** tab, leave **Tiny** selected on an older phone and tap **Use Tiny** if needed. The first load downloads the model. Stay on Wi‑Fi until it finishes.
4. On the **Keyboard** tab, tap **Open keyboard settings**, enable **Pepper**, then tap **Switch keyboard** and choose Pepper.
5. In any app, tap **Speak** on the keyboard, talk, and pause. Pepper types the transcript into the text field. Tap **Speak** again to stop sooner.

Swipe across the letter keys to type a word. The three chips above the keys are suggestions.

## What stays on the phone

- Recording and transcription run locally with whisper.cpp.
- Transcripts are stored in the app's private files.
- Internet is used only to download a model file from Hugging Face. After the file is cached, you can turn Wi‑Fi off.

## Models

| Model | File | Download | Suggested RAM |
| --- | --- | --- | --- |
| Tiny | `ggml-tiny-q5_1.bin` | ~31 MB | Any phone that can install the app |
| Base | `ggml-base-q5_1.bin` | ~57 MB | 3 GB or more |
| Small | `ggml-small-q5_1.bin` | ~181 MB | 4 GB or more; slow on older CPUs |
