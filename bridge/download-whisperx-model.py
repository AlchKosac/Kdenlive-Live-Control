"""Pre-download a WhisperX ASR model into the local Hugging Face cache."""

from __future__ import annotations

import argparse
import importlib.util
import json
import sys


def main() -> int:
    parser = argparse.ArgumentParser(description="Download/cache a WhisperX ASR model without transcribing audio.")
    parser.add_argument("--model", default="tiny", help="WhisperX model name, for example tiny, base or small")
    parser.add_argument("--device", default="cpu")
    parser.add_argument("--compute-type", default="int8")
    args = parser.parse_args()
    if importlib.util.find_spec("whisperx") is None:
        print(json.dumps({"status": "backend_unavailable", "message": "WhisperX is not installed."}, ensure_ascii=False))
        return 2
    import whisperx  # type: ignore[import-not-found]

    try:
        whisperx.load_model(args.model, args.device, compute_type=args.compute_type)
    except Exception as exc:
        print(json.dumps({"status": "download_failed", "model": args.model, "message": str(exc)}, ensure_ascii=False))
        return 3
    print(json.dumps({"status": "ok", "model": args.model, "device": args.device, "compute_type": args.compute_type}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
