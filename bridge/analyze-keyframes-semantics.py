"""Classify extracted keyframes against caller-provided semantic labels."""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--frames-directory", required=True)
    parser.add_argument("--labels", required=True, help="Comma-separated labels or a JSON array file")
    parser.add_argument("--output", required=True)
    parser.add_argument("--model", default="openai/clip-vit-base-patch32")
    parser.add_argument("--cache-dir", default=r"D:\ai-toolkit\models\huggingface")
    parser.add_argument("--top-k", type=int, default=5)
    parser.add_argument("--local-only", action="store_true")
    args = parser.parse_args()
    frames_dir = Path(args.frames_directory).expanduser().resolve()
    output = Path(args.output).expanduser().resolve()
    labels_path = Path(args.labels).expanduser()
    if labels_path.is_file():
        labels = json.loads(labels_path.read_text(encoding="utf-8"))
    else:
        labels = [item.strip() for item in args.labels.split(",") if item.strip()]
    labels = [str(item) for item in labels]
    if not frames_dir.is_dir() or not labels:
        raise SystemExit("frames-directory must exist and labels must not be empty")
    frame_files = sorted(path for path in frames_dir.iterdir() if path.suffix.lower() in {".png", ".jpg", ".jpeg", ".webp"})
    result: dict[str, object] = {"status": "unavailable", "frames_directory": str(frames_dir), "model": args.model, "labels": labels, "keyframes": []}
    try:
        import torch
        from PIL import Image
        from transformers import CLIPModel, CLIPProcessor
    except ImportError as exc:
        result["detail"] = f"Install transformers, torch and pillow to enable semantic analysis: {exc}"
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
        return 0
    device = "cuda" if torch.cuda.is_available() else "cpu"
    try:
        processor = CLIPProcessor.from_pretrained(args.model, cache_dir=args.cache_dir, local_files_only=args.local_only)
        model = CLIPModel.from_pretrained(args.model, cache_dir=args.cache_dir, local_files_only=args.local_only).to(device)
    except Exception as exc:
        result["detail"] = f"Semantic model is unavailable or could not be downloaded: {exc}"
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
        return 0
    model.eval()
    text = [f"a video frame showing {label}" for label in labels]
    keyframes: list[dict[str, object]] = []
    for frame_path in frame_files:
        image = Image.open(frame_path).convert("RGB")
        inputs = processor(text=text, images=image, return_tensors="pt", padding=True).to(device)
        with torch.no_grad():
            logits = model(**inputs).logits_per_image[0]
            scores = torch.softmax(logits, dim=0).detach().cpu().tolist()
        ranked = sorted(zip(labels, scores), key=lambda item: item[1], reverse=True)[: max(1, args.top_k)]
        keyframes.append({"image": str(frame_path), "content": {"tags": [label for label, score in ranked if score >= 0.05], "scores": [{"label": label, "confidence": round(float(score), 6)} for label, score in ranked], "model": args.model}})
    result.update({"status": "ok", "device": device, "keyframes": keyframes})
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
