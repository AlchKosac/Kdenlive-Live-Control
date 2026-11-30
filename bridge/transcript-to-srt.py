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
    parser.add_argument("--alignment", type=int, choices=range(1, 10), help="ASS alignment anchor 1-9")
    parser.add_argument("--position-x", type=int, default=None, help="ASS absolute X position in project pixels")
    parser.add_argument("--position-y", type=int, default=None, help="ASS absolute Y position in project pixels")
    args = parser.parse_args()
    data = json.loads(Path(args.transcript).read_text(encoding="utf-8"))
    blocks = []
    for index, segment in enumerate(data.get("segments", []), start=1):
        text = " ".join(str(segment.get("text", "")).split())
        if not text or segment.get("start") is None or segment.get("end") is None:
            continue
        overrides = []
        if args.alignment is not None:
            overrides.append(f"\\an{args.alignment}")
        if args.position_x is not None and args.position_y is not None:
            overrides.append(f"\\pos({args.position_x},{args.position_y})")
        if overrides:
            text = "{" + "".join(overrides) + "}" + text
        blocks.append(f"{index}\n{timestamp(segment['start'])} --> {timestamp(segment['end'])}\n{text}\n")
    output = Path(args.output).expanduser().resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text("\n".join(blocks), encoding="utf-8-sig")
    print(json.dumps({"status": "ok", "output": str(output), "subtitle_count": len(blocks)}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
