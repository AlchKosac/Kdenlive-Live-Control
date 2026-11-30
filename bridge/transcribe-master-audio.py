"""Optional WhisperX transcript/word-alignment adapter for the lipsync pipeline."""

from __future__ import annotations

import argparse
import importlib.util
import json
import os
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser(description="Transcribe and word-align master audio for lipsync planning.")
    parser.add_argument("audio", help="Master audio or video file")
    parser.add_argument("--output-json", required=True, help="Output transcript JSON")
    parser.add_argument("--model", default="small", help="WhisperX model name")
    parser.add_argument("--model-path", default=None, help="Local Whisper/faster-whisper model directory")
    parser.add_argument("--language", default=None, help="Language code; auto-detect when omitted")
    parser.add_argument("--device", default="cpu", help="WhisperX device, for example cpu or cuda")
    parser.add_argument("--compute-type", default="int8", help="WhisperX compute type")
    parser.add_argument("--batch-size", type=int, default=8)
    parser.add_argument("--cache-dir", default=None, help="Hugging Face cache root for model files")
    args = parser.parse_args()
    if args.cache_dir:
        os.environ["HF_HOME"] = str(args.cache_dir)
    elif not os.environ.get("HF_HOME"):
        default_cache = r"D:\ai-toolkit\models\huggingface"
        if os.path.isdir(default_cache):
            os.environ["HF_HOME"] = default_cache

    if importlib.util.find_spec("whisperx") is None:
        print(
            json.dumps(
                {
                    "status": "transcript_backend_unavailable",
                    "backend": "whisperx",
                    "audio": str(Path(args.audio).resolve()),
                    "message": "WhisperX is not installed in the selected Python environment.",
                    "install": "uv pip install --python <kdenlive-python> whisperx",
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 2

    import whisperx  # type: ignore[import-not-found]

    audio_path = str(Path(args.audio).expanduser().resolve())
    output_path = Path(args.output_json).expanduser().resolve()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    try:
        audio = whisperx.load_audio(audio_path)
        model = whisperx.load_model(args.model_path or args.model, args.device, compute_type=args.compute_type)
        result = model.transcribe(audio, batch_size=args.batch_size, language=args.language)
        language = result.get("language") or args.language
        align_model, metadata = whisperx.load_align_model(
            language_code=language,
            device=args.device,
            model_cache_only=bool(args.cache_dir or os.environ.get("HF_HOME")),
        )
        aligned = whisperx.align(
            result["segments"],
            align_model,
            metadata,
            audio,
            args.device,
            return_char_alignments=False,
        )
    except Exception as exc:  # model download and platform backends vary by machine
        print(
            json.dumps(
                {
                    "status": "transcript_model_unavailable",
                    "backend": "whisperx",
                    "audio": audio_path,
                    "model": args.model_path or args.model,
                    "message": str(exc),
                    "hint": "Download the model while online or pass --model-path to a local model directory.",
                },
                ensure_ascii=False,
                indent=2,
            )
        )
        return 3
    words = []
    for segment in aligned.get("segments", []):
        for word in segment.get("words", []):
            if "start" in word and "end" in word:
                words.append(
                    {
                        "word": word.get("word", "").strip(),
                        "start_seconds": word["start"],
                        "end_seconds": word["end"],
                        "score": word.get("score"),
                    }
                )
    payload = {
        "status": "ok",
        "backend": "whisperx",
        "audio": audio_path,
        "language": language,
        "model": args.model,
        "segments": aligned.get("segments", []),
        "words": words,
    }
    output_path.write_text(json.dumps(payload, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({"status": "ok", "output_json": str(output_path), "word_count": len(words)}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
