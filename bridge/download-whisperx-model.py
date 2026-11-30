"""Pre-download a WhisperX ASR model into the local Hugging Face cache."""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description="Download/cache a WhisperX ASR model without transcribing audio.")
    parser.add_argument("--model", default="tiny", help="WhisperX model name, for example tiny, base or small")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--compute-type", default="int8")
    parser.add_argument("--cache-dir", default=None, help="Hugging Face cache root for model files")
    args = parser.parse_args()
    if args.cache_dir:
        os.environ["HF_HOME"] = str(args.cache_dir)
    elif not os.environ.get("HF_HOME"):
        default_cache = r"D:\ai-toolkit\models\huggingface"
        if os.path.isdir(default_cache):
            os.environ["HF_HOME"] = default_cache
    if importlib.util.find_spec("whisperx") is None:
        print(json.dumps({"status": "backend_unavailable", "message": "WhisperX is not installed."}, ensure_ascii=False))
        return 2
    import whisperx  # type: ignore[import-not-found]

    try:
        whisperx.load_model(args.model, args.device, compute_type=args.compute_type)
    except Exception as exc:
        print(json.dumps({"status": "download_failed", "model": args.model, "message": str(exc)}, ensure_ascii=False))
        return 3
    print(json.dumps({"status": "ok", "model": args.model, "device": args.device, "compute_type": args.compute_type, "cache_dir": os.environ.get("HF_HOME")}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
