#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
PYTHON_BIN="${PYTHON_BIN:-python3}"

echo "==> Checking prerequisites..."
if ! command -v "$PYTHON_BIN" >/dev/null 2>&1; then
    echo "Error: python3 not found. Install Python 3.10+ first." >&2
    exit 1
fi
if ! command -v swiftc >/dev/null 2>&1; then
    echo "Error: swiftc not found. Install Xcode Command Line Tools with: xcode-select --install" >&2
    exit 1
fi

echo "==> Creating Python virtual environment in $PROJECT_DIR/.venv..."
if [[ ! -d "$PROJECT_DIR/.venv" ]]; then
    "$PYTHON_BIN" -m venv "$PROJECT_DIR/.venv"
fi

echo "==> Installing OpenAI Whisper & dependencies..."
"$PROJECT_DIR/.venv/bin/pip" install --upgrade pip
"$PROJECT_DIR/.venv/bin/pip" install -r "$PROJECT_DIR/requirements.txt"

echo "==> Building and installing /Applications/Whisper.app..."
"$PROJECT_DIR/scripts/build_app.sh" --install

echo ""
echo "Done! Launch Whisper from /Applications/Whisper.app or Spotlight."
