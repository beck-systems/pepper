#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/build"
APP_NAME="Whisper"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
VENV_PYTHON="$PROJECT_DIR/.venv/bin/python"

echo "==> Building $APP_NAME.app in $BUILD_DIR"
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

# 1. Generate macOS .icns bundle icon + all 5 Catppuccin dog icon variants for live Dock switching
ICONS_SRC="$PROJECT_DIR/assets/icons"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONS_SRC/dog-mocha.png" "$RESOURCES_DIR/Whisper.icns" "$RESOURCES_DIR/icon-mocha.png"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONS_SRC/dog-macchiato.png" /dev/null "$RESOURCES_DIR/icon-macchiato.png"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONS_SRC/dog-frappe.png" /dev/null "$RESOURCES_DIR/icon-frappe.png"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONS_SRC/dog-latte.png" /dev/null "$RESOURCES_DIR/icon-latte.png"
swift "$PROJECT_DIR/scripts/generate_icon.swift" "$ICONS_SRC/dog-mocha-deep.png" /dev/null "$RESOURCES_DIR/icon-midnight.png"

# 2. Copy Python worker into bundle Resources
cp "$PROJECT_DIR/backend/whisper_worker.py" "$RESOURCES_DIR/whisper_worker.py"
chmod +x "$RESOURCES_DIR/whisper_worker.py"

# 3. Compile SwiftUI macOS native executable
echo "==> Compiling Swift sources..."
swiftc \
  -O \
  -parse-as-library \
  -target arm64-apple-macosx14.0 \
  -framework SwiftUI \
  -framework AppKit \
  -framework AVFoundation \
  -framework ApplicationServices \
  -framework Carbon \
  -framework UniformTypeIdentifiers \
  "$PROJECT_DIR/Sources/WhisperApp/Models.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/CatppuccinTheme.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/TranscriptExporter.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/TextInjector.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/WhisperEngine.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/AudioRecorder.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/AudioPlayer.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/DictationHUD.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/FnDictationManager.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/MenuBarController.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/DashboardViews.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/ContentView.swift" \
  "$PROJECT_DIR/Sources/WhisperApp/WhisperAppMain.swift" \
  -o "$MACOS_DIR/$APP_NAME"

# 4. Write Info.plist
cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>Whisper</string>
    <key>CFBundleExecutable</key>
    <string>Whisper</string>
    <key>CFBundleIconFile</key>
    <string>Whisper</string>
    <key>CFBundleIdentifier</key>
    <string>com.local.openai-whisper-desktop</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Whisper</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.productivity</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSMicrophoneUsageDescription</key>
    <string>Whisper needs microphone access to record live audio and transcribe it locally on your Mac.</string>
    <key>WhisperPythonPath</key>
    <string>$VENV_PYTHON</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Audio File</string>
            <key>CFBundleTypeRole</key>
            <string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.audio</string>
                <string>public.movie</string>
                <string>public.mpeg-4</string>
                <string>com.apple.quicktime-movie</string>
                <string>public.mp3</string>
                <string>com.microsoft.waveform-audio</string>
                <string>public.mpeg-4-audio</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# 5. Ad-hoc codesign bundle (required on Apple Silicon macOS)
echo "==> Signing $APP_NAME.app..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "==> Build complete: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    echo "==> Installed successfully to /Applications/$APP_NAME.app"
fi
