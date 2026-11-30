"""Convert WhisperX transcript segments to a standard UTF-8 SRT file."""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def timestamp(seconds: float) -> str:
    total_ms = max(0, round(float(seconds) * 1000))
    hours, remainder = divmod(total_ms, 3_600_000)
    minutes, remainder = divmod(remainder, 60_000)
    secs, millis = divmod(remainder, 1000)
    return f"{hours:02d}:{minutes:02d}:{secs:02d},{millis:03d}"


def main() -> int:
    parser = argparse.ArgumentParser(description="Convert WhisperX JSON transcript to SRT subtitles.")
    parser.add_argument("transcript")
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    data = json.loads(Path(args.transcript).read_text(encoding="utf-8"))
    blocks = []
    for index, segment in enumerate(data.get("segments", []), start=1):
        text = " ".join(str(segment.get("text", "")).split())
        if not text or segment.get("start") is None or segment.get("end") is None:
            continue
        blocks.append(f"{index}\n{timestamp(segment['start'])} --> {timestamp(segment['end'])}\n{text}\n")
    output = Path(args.output).expanduser().resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(blocks), encoding="utf-8-sig")
    print(json.dumps({"status": "ok", "output": str(output), "subtitle_count": len(blocks)}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
