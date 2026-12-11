#!/usr/bin/env python3
"""Persistent NDJSON worker wrapping OpenAI Whisper (https://github.com/openai/whisper)."""

import json
import os
import shutil
import sys
import time
import traceback
from pathlib import Path
from typing import Any, Dict, List, Optional

# Reserve original stdout strictly for NDJSON protocol frames.
_PROTO_OUT = sys.stdout
sys.stdout = sys.stderr

# Use macOS native Keychain trust store so urllib/requests model downloads work with system/corporate certs.
try:
    import truststore

    truststore.inject_into_ssl()
except Exception as exc:
    print(f"Warning: truststore unavailable: {exc}", file=sys.stderr)


def emit(payload: Dict[str, Any]) -> None:
    """Write a single JSON line to the protocol stdout stream."""
    _PROTO_OUT.write(json.dumps(payload, ensure_ascii=False) + "\n")
    _PROTO_OUT.flush()


def ensure_ffmpeg_on_path() -> Optional[str]:
    """Ensure an `ffmpeg` executable is discoverable on PATH for whisper.audio.load_audio."""
    extra_dirs = [
        str(Path(sys.executable).parent),
        str(Path(sys.executable).resolve().parent),
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/usr/bin",
    ]
    current_path = os.environ.get("PATH", "")
    parts = [p for p in current_path.split(os.pathsep) if p]
    for d in extra_dirs:
        if d not in parts and os.path.isdir(d):
            parts.insert(0, d)
    os.environ["PATH"] = os.pathsep.join(parts)

    existing = shutil.which("ffmpeg")
    if existing:
        return existing

    # Fallback: use imageio-ffmpeg's bundled static binary and symlink as `ffmpeg`.
    try:
        import imageio_ffmpeg

        src = Path(imageio_ffmpeg.get_ffmpeg_exe())
        if src.exists():
            bin_dir = Path(sys.executable).parent
            target = bin_dir / "ffmpeg"
            try:
                if not target.exists():
                    target.symlink_to(src)
                os.environ["PATH"] = str(bin_dir) + os.pathsep + os.environ["PATH"]
                return str(target)
            except OSError:
                # Fallback to a writable cache dir if venv bin isn't writable
                cache_bin = Path.home() / "Library" / "Caches" / "WhisperApp" / "bin"
                cache_bin.mkdir(parents=True, exist_ok=True)
                target = cache_bin / "ffmpeg"
                if not target.exists():
                    target.symlink_to(src)
                os.environ["PATH"] = str(cache_bin) + os.pathsep + os.environ["PATH"]
                return str(target)
    except Exception as exc:
        print(f"Warning: could not configure imageio-ffmpeg: {exc}", file=sys.stderr)
    return None


FFMPEG_PATH = ensure_ffmpeg_on_path()

import importlib
import torch
import tqdm as tqdm_pkg
import whisper
import whisper.tokenizer

_transcribe_mod = importlib.import_module("whisper.transcribe")


MODEL_CATALOG = [
    {"id": "tiny", "label": "Tiny", "size": "75 MB", "note": "Fastest, lowest accuracy"},
    {"id": "base", "label": "Base", "size": "142 MB", "note": "Fast, good everyday accuracy"},
    {"id": "small", "label": "Small", "size": "466 MB", "note": "Balanced speed & accuracy"},
    {"id": "medium", "label": "Medium", "size": "1.5 GB", "note": "High accuracy"},
    {"id": "turbo", "label": "Turbo", "size": "1.5 GB", "note": "Large-v3 speed-optimized"},
    {"id": "large-v3", "label": "Large v3", "size": "2.9 GB", "note": "Highest accuracy"},
]


def get_cache_dir() -> Path:
    default = os.path.join(os.path.expanduser("~"), ".cache")
    return Path(os.path.join(os.getenv("XDG_CACHE_HOME", default), "whisper"))


def get_model_cache_file(model_name: str) -> Optional[Path]:
    url = whisper._MODELS.get(model_name)
    if not url:
        return None
    return get_cache_dir() / os.path.basename(url)


def list_downloaded_models() -> List[str]:
    downloaded = []
    for item in MODEL_CATALOG:
        path = get_model_cache_file(item["id"])
        if path and path.is_file() and path.stat().st_size > 0:
            downloaded.append(item["id"])
    return downloaded


class WhisperWorker:
    def __init__(self) -> None:
        self.loaded_model_name: Optional[str] = None
        self.loaded_device: Optional[str] = None
        self.model: Any = None
        self.current_job_id: Optional[str] = None
        self._install_progress_hooks()

    def _install_progress_hooks(self) -> None:
        """Intercept whisper's download & transcribe tqdm progress bars to stream UI progress."""
        worker = self
        orig_download_tqdm = getattr(whisper, "tqdm", tqdm_pkg.tqdm)
        orig_transcribe_tqdm = getattr(_transcribe_mod.tqdm, "tqdm", tqdm_pkg.tqdm)

        class DownloadTqdm(orig_download_tqdm):  # type: ignore[misc,valid-type]
            def __init__(self, *args: Any, **kwargs: Any) -> None:
                super().__init__(*args, **kwargs)
                self._last_emit = 0.0

            def update(self, n: int = 1) -> Optional[bool]:
                res = super().update(n)
                now = time.monotonic()
                if self.total and (now - self._last_emit >= 0.15 or self.n >= self.total):
                    self._last_emit = now
                    pct = min(1.0, max(0.0, float(self.n) / float(self.total)))
                    mb_done = self.n / (1024 * 1024)
                    mb_total = self.total / (1024 * 1024)
                    emit(
                        {
                            "event": "progress",
                            "id": worker.current_job_id,
                            "stage": "downloading",
                            "percent": round(pct, 4),
                            "message": f"Downloading model... {mb_done:.0f} / {mb_total:.0f} MB ({int(pct * 100)}%)",
                        }
                    )
                return res

        class TranscribeTqdm(orig_transcribe_tqdm):  # type: ignore[misc,valid-type]
            def __init__(self, *args: Any, **kwargs: Any) -> None:
                kwargs["disable"] = False
                super().__init__(*args, **kwargs)
                self._last_emit = 0.0

            def update(self, n: int = 1) -> Optional[bool]:
                res = super().update(n)
                now = time.monotonic()
                if self.total and (now - self._last_emit >= 0.15 or self.n >= self.total):
                    self._last_emit = now
                    pct = min(1.0, max(0.0, float(self.n) / float(self.total)))
                    emit(
                        {
                            "event": "progress",
                            "id": worker.current_job_id,
                            "stage": "transcribing",
                            "percent": round(pct, 4),
                            "message": f"Transcribing audio... {int(pct * 100)}%",
                        }
                    )
                return res

        whisper.tqdm = DownloadTqdm
        if hasattr(_transcribe_mod, "tqdm") and hasattr(_transcribe_mod.tqdm, "tqdm"):
            import types
            _transcribe_mod.tqdm = types.SimpleNamespace(tqdm=TranscribeTqdm)
        else:
            _transcribe_mod.tqdm = TranscribeTqdm

    def _resolve_device(self, requested: str) -> str:
        # OpenAI Whisper uses sparse tensors / float64 ops that can fail on PyTorch MPS
        # depending on PyTorch build; default 'auto' prefers 'cpu' unless user explicitly picks 'mps'
        # (and even then falls back cleanly to cpu on error).
        if requested == "mps" and torch.backends.mps.is_available():
            return "mps"
        if requested == "cuda" and torch.cuda.is_available():
            return "cuda"
        return "cpu"

    def _ensure_model(self, model_name: str, device: str, job_id: str) -> str:
        if self.model is not None and self.loaded_model_name == model_name and self.loaded_device == device:
            return device

        # Free previous model memory
        self.model = None
        self.loaded_model_name = None
        self.loaded_device = None

        cache_file = get_model_cache_file(model_name)
        is_cached = bool(cache_file and cache_file.is_file() and cache_file.stat().st_size > 0)

        if not is_cached:
            emit(
                {
                    "event": "status",
                    "id": job_id,
                    "stage": "downloading",
                    "message": f"Downloading Whisper '{model_name}' model (first-time setup)...",
                }
            )
        else:
            emit(
                {
                    "event": "status",
                    "id": job_id,
                    "stage": "loading",
                    "message": f"Loading Whisper '{model_name}' model...",
                }
            )

        try:
            self.model = whisper.load_model(model_name, device=device)
            self.loaded_model_name = model_name
            self.loaded_device = device
            return device
        except Exception as exc:
            if device != "cpu":
                print(f"Device '{device}' failed ({exc}), falling back to CPU.", file=sys.stderr)
                emit(
                    {
                        "event": "status",
                        "id": job_id,
                        "stage": "loading",
                        "message": f"Falling back to CPU for '{model_name}'...",
                    }
                )
                self.model = whisper.load_model(model_name, device="cpu")
                self.loaded_model_name = model_name
                self.loaded_device = "cpu"
                return "cpu"
            raise

    def handle_transcribe(self, req: Dict[str, Any]) -> None:
        job_id = str(req.get("id", ""))
        self.current_job_id = job_id
        audio_path = req.get("audio_path", "")
        model_name = req.get("model", "base")
        language = req.get("language") or None
        task = req.get("task", "transcribe")
        requested_device = req.get("device", "auto")
        word_timestamps = bool(req.get("word_timestamps", False))

        if not audio_path or not os.path.isfile(audio_path):
            emit({"event": "error", "id": job_id, "message": f"Audio file not found: {audio_path}"})
            return

        if not shutil.which("ffmpeg"):
            emit(
                {
                    "event": "error",
                    "id": job_id,
                    "message": "FFmpeg was not found. Please install ffmpeg (brew install ffmpeg).",
                }
            )
            return

        t0 = time.monotonic()
        device = self._resolve_device(requested_device)

        try:
            active_device = self._ensure_model(model_name, device, job_id)

            emit(
                {
                    "event": "status",
                    "id": job_id,
                    "stage": "transcribing",
                    "message": f"Transcribing with '{model_name}'...",
                }
            )

            options: Dict[str, Any] = {
                "task": task,
                "fp16": active_device == "cuda",
                "verbose": False,
                "word_timestamps": word_timestamps,
            }
            if language and language != "auto":
                options["language"] = language

            try:
                result = self.model.transcribe(audio_path, **options)
            except Exception as exc:
                if active_device != "cpu":
                    print(f"Transcribe on '{active_device}' failed ({exc}), retrying on CPU.", file=sys.stderr)
                    active_device = self._ensure_model(model_name, "cpu", job_id)
                    options["fp16"] = False
                    result = self.model.transcribe(audio_path, **options)
                else:
                    raise

            elapsed = time.monotonic() - t0
            segments = []
            max_end = 0.0
            for idx, seg in enumerate(result.get("segments", [])):
                start = float(seg.get("start", 0.0))
                end = float(seg.get("end", 0.0))
                if end > max_end:
                    max_end = end
                segments.append(
                    {
                        "id": idx,
                        "start": round(start, 3),
                        "end": round(end, 3),
                        "text": str(seg.get("text", "")).strip(),
                    }
                )

            lang_code = str(result.get("language", language or "unknown"))
            lang_name = whisper.tokenizer.LANGUAGES.get(lang_code, lang_code).title()

            emit(
                {
                    "event": "result",
                    "id": job_id,
                    "text": str(result.get("text", "")).strip(),
                    "language": lang_code,
                    "language_name": lang_name,
                    "duration": round(max_end, 2),
                    "elapsed": round(elapsed, 2),
                    "device_used": active_device,
                    "model": model_name,
                    "task": task,
                    "segments": segments,
                    "downloaded": list_downloaded_models(),
                }
            )
        except Exception as exc:
            traceback.print_exc(file=sys.stderr)
            emit({"event": "error", "id": job_id, "message": str(exc)})
        finally:
            self.current_job_id = None

    def handle_preload(self, req: Dict[str, Any]) -> None:
        model_name = req.get("model", "base")
        cache_file = get_model_cache_file(model_name)
        # Only preload models that are already cached locally so startup never surprises with a large download.
        if not (cache_file and cache_file.is_file() and cache_file.stat().st_size > 0):
            return
        try:
            device = self._resolve_device(req.get("device", "auto"))
            self._ensure_model(model_name, device, job_id="")
            emit({"event": "preloaded", "model": model_name, "device": self.loaded_device})
        except Exception as exc:
            print(f"Preload failed for '{model_name}': {exc}", file=sys.stderr)

    def handle_delete_model(self, req: Dict[str, Any]) -> None:
        model_name = req.get("model", "")
        path = get_model_cache_file(model_name)
        if path and path.is_file():
            path.unlink()
        if self.loaded_model_name == model_name:
            self.model = None
            self.loaded_model_name = None
            self.loaded_device = None
        emit(
            {
                "event": "models",
                "models": MODEL_CATALOG,
                "downloaded": list_downloaded_models(),
                "cache_dir": str(get_cache_dir()),
            }
        )

    def run(self) -> None:
        emit(
            {
                "event": "ready",
                "version": getattr(whisper, "__version__", "unknown"),
                "ffmpeg": FFMPEG_PATH or "",
                "mps_available": bool(torch.backends.mps.is_available()),
                "models": MODEL_CATALOG,
                "downloaded": list_downloaded_models(),
                "cache_dir": str(get_cache_dir()),
            }
        )

        for raw_line in sys.stdin:
            line = raw_line.strip()
            if not line:
                continue
            try:
                req = json.loads(line)
            except json.JSONDecodeError as exc:
                emit({"event": "error", "id": "", "message": f"Invalid JSON request: {exc}"})
                continue

            cmd = req.get("cmd")
            if cmd == "ping":
                emit(
                    {
                        "event": "pong",
                        "models": MODEL_CATALOG,
                        "downloaded": list_downloaded_models(),
                        "loaded_model": self.loaded_model_name,
                        "mps_available": bool(torch.backends.mps.is_available()),
                    }
                )
            elif cmd == "list_models":
                emit(
                    {
                        "event": "models",
                        "models": MODEL_CATALOG,
                        "downloaded": list_downloaded_models(),
                        "cache_dir": str(get_cache_dir()),
                    }
                )
            elif cmd == "transcribe":
                self.handle_transcribe(req)
            elif cmd == "preload":
                self.handle_preload(req)
            elif cmd == "delete_model":
                self.handle_delete_model(req)
            elif cmd == "quit":
                break
            else:
                emit({"event": "error", "id": str(req.get("id", "")), "message": f"Unknown command: {cmd}"})


if __name__ == "__main__":
    WhisperWorker().run()
