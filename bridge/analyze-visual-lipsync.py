"""Estimate visual mouth activity to refine audio-based lipsync candidates."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--video", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--sample-seconds", type=float, default=0.1)
    parser.add_argument("--scale", type=float, default=0.5)
    args = parser.parse_args()
    source = Path(args.video).expanduser().resolve()
    destination = Path(args.output).expanduser().resolve()
    if not source.is_file():
        raise SystemExit(f"Video does not exist: {source}")
    if args.sample_seconds <= 0 or args.scale <= 0:
        raise SystemExit("sample-seconds and scale must be positive")
    try:
        import cv2
    except ImportError:
        result = {"status": "unavailable", "video": str(source), "samples": [], "confidence": 0.0, "detail": "Install opencv-python in the lipsync environment."}
        destination.parent.mkdir(parents=True, exist_ok=True)
        destination.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
        return 0
    capture = cv2.VideoCapture(str(source))
    if not capture.isOpened():
        raise SystemExit(f"Could not open video: {source}")
    fps = float(capture.get(cv2.CAP_PROP_FPS) or 0.0)
    frame_count = int(capture.get(cv2.CAP_PROP_FRAME_COUNT) or 0)
    if fps <= 0:
        capture.release()
        raise SystemExit("Video has no usable FPS")
    step = max(1, round(fps * args.sample_seconds))
    cascade = cv2.CascadeClassifier(str(Path(cv2.data.haarcascades) / "haarcascade_frontalface_default.xml"))
    samples: list[dict[str, object]] = []
    previous_roi = None
    frame_index = 0
    while True:
        ok, frame = capture.read()
        if not ok:
            break
        if frame_index % step:
            frame_index += 1
            continue
        if args.scale != 1.0:
            frame = cv2.resize(frame, None, fx=args.scale, fy=args.scale, interpolation=cv2.INTER_AREA)
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        faces = cascade.detectMultiScale(gray, scaleFactor=1.1, minNeighbors=4, minSize=(40, 40))
        sample: dict[str, object] = {"frame": frame_index, "time_seconds": frame_index / fps, "face_found": False, "mouth_motion": 0.0, "confidence": 0.0}
        if len(faces):
            x, y, width, height = max(faces, key=lambda item: int(item[2]) * int(item[3]))
            roi_y = y + int(height * 0.52)
            roi = gray[roi_y:roi_y + max(1, int(height * 0.34)), x:x + width]
            if roi.size:
                roi = cv2.GaussianBlur(cv2.resize(roi, (64, 32), interpolation=cv2.INTER_AREA), (5, 5), 0)
                motion = 0.0 if previous_roi is None else float(cv2.absdiff(roi, previous_roi).mean() / 255.0)
                previous_roi = roi
                face_ratio = min(1.0, (width * height) / float(max(1, frame.shape[0] * frame.shape[1]) * 0.08))
                sample.update({"face_found": True, "mouth_motion": round(motion, 6), "confidence": round(0.45 + 0.45 * face_ratio, 6)})
        samples.append(sample)
        frame_index += 1
    capture.release()
    active = [sample for sample in samples if sample["face_found"] and float(sample["mouth_motion"]) >= 0.025]
    result = {"status": "ok", "video": str(source), "fps": fps, "frame_count": frame_count, "sample_seconds": args.sample_seconds, "samples": samples, "active_samples": len(active), "confidence": round(sum(float(sample["confidence"]) for sample in samples) / max(1, len(samples)), 6), "note": "Visual mouth motion is a correction signal; audio/WhisperX remains the primary lipsync clock."}
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main())
