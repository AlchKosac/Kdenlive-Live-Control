"""Local MCP entry point with project-specific Kdenlive extensions.

The upstream server remains the source of truth for normal project editing. This
wrapper adds the capabilities that belong to this repository and keeps the live
projection step in the same MCP transaction when requested.
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from mcp_kdenlive import create, edits, live, timeline_edit, writer
from mcp_kdenlive.errors import ProjectError
from mcp_kdenlive.server import build_server


ROOT = Path(__file__).resolve().parent.parent
TRANSITION = ROOT / "bridge" / "add-track-transition.ps1"
PLAN = ROOT / "bridge" / "plan-edit-from-scenario.ps1"
ANNOTATIONS = ROOT / "bridge" / "apply-content-annotations.ps1"
PIPELINE = ROOT / "bridge" / "prepare-lipsync-pipeline.ps1"
CAPABILITIES = ROOT / "bridge" / "list-mlt-capabilities.ps1"
DIAGNOSE = ROOT / "bridge" / "diagnose-bridge.ps1"
SPEED_MEDIA = ROOT / "bridge" / "create-speed-adjusted-media.ps1"
LOGO_OVERLAY = ROOT / "bridge" / "create-logo-overlay-media.ps1"
NORMALIZE_AUDIO = ROOT / "bridge" / "normalize-audio-media.ps1"


def _run_transition(
    path: str,
    service: str,
    a_track: int,
    b_track: int,
    in_frame: int,
    out_frame: int,
    properties: list[str],
    destination: str,
    overwrite: bool,
) -> dict[str, Any]:
    source = Path(path).expanduser().resolve()
    target = Path(destination).expanduser().resolve()
    if source.suffix.lower() != ".kdenlive" or not source.is_file():
        raise ProjectError("invalid_project", f"Project does not exist: {source}", "Pass an existing .kdenlive file.")
    if target.exists() and not overwrite:
        raise ProjectError("destination_exists", f"Destination already exists: {target}", "Set overwrite=true or choose another destination.")
    target.parent.mkdir(parents=True, exist_ok=True)
    args = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(TRANSITION),
        "-Project", str(source), "-Service", service, "-ATrack", str(a_track),
        "-BTrack", str(b_track), "-InFrame", str(in_frame), "-OutFrame", str(out_frame),
        "-OutputProject", str(target),
    ]
    for item in properties:
        args.extend(["-Property", item])
    result = subprocess.run(args, capture_output=True, text=True, timeout=60, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("transition_failed", detail or "Transition helper failed.", "Check the MLT service and track indexes.")
    lines = [line.strip() for line in result.stdout.splitlines() if line.strip()]
    return {
        "project": str(target),
        "service": service,
        "a_track": a_track,
        "b_track": b_track,
        "in_frame": in_frame,
        "out_frame": out_frame,
        "properties": properties,
        "helper_output": lines,
    }


def _run_plan(manifest: str, scenario: str, destination: str, fps: int) -> dict[str, Any]:
    manifest_path = Path(manifest).expanduser().resolve()
    scenario_path = Path(scenario).expanduser().resolve()
    target = Path(destination).expanduser().resolve()
    if not manifest_path.is_file() or not scenario_path.is_file():
        raise ProjectError("invalid_plan_input", "Manifest or scenario file does not exist.", "Pass existing JSON files.")
    args = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(PLAN),
        "-Manifest", str(manifest_path), "-Scenario", str(scenario_path),
        "-OutputJson", str(target), "-Fps", str(fps),
    ]
    result = subprocess.run(args, capture_output=True, text=True, timeout=60, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("plan_failed", detail or "Edit planner failed.", "Check the manifest and scenario JSON.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("plan_invalid_output", "Edit planner returned invalid JSON.", "Inspect the planner output.") from exc


def _apply_content_annotations(manifest: str, annotations: str, destination: str) -> dict[str, Any]:
    manifest_path = Path(manifest).expanduser().resolve()
    annotations_path = Path(annotations).expanduser().resolve()
    target = Path(destination).expanduser().resolve()
    if not manifest_path.is_file() or not annotations_path.is_file():
        raise ProjectError("invalid_annotation_input", "Manifest or annotation file does not exist.", "Pass existing JSON files.")
    args = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ANNOTATIONS),
        "-Manifest", str(manifest_path), "-Annotations", str(annotations_path),
        "-OutputJson", str(target),
    ]
    result = subprocess.run(args, capture_output=True, text=True, timeout=60, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("content_annotations_failed", detail or "Content annotation merge failed.", "Inspect the annotation and manifest JSON.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("content_annotations_invalid_output", "Content annotation merge returned invalid JSON.", "Inspect the helper output.") from exc


def _run_pipeline(
    master_audio: str,
    takes_folder: str,
    scenario: str,
    output_directory: str,
    fps: int,
    include_scenes: bool,
    annotations: str | None,
    extract_keyframes: bool,
    include_visual_lipsync: bool,
    visual_sample_seconds: float,
    semantic_labels: str | None,
    semantic_model: str,
    semantic_cache: str,
    normalize_master_audio: bool,
    integrated_loudness: float,
    true_peak: float,
    loudness_range: float,
    transcribe_master: bool,
    language: str,
    model: str,
    model_cache: str,
) -> dict[str, Any]:
    args = [
        "powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(PIPELINE),
        "-MasterAudio", str(Path(master_audio).expanduser().resolve()),
        "-TakesFolder", str(Path(takes_folder).expanduser().resolve()),
        "-Scenario", str(Path(scenario).expanduser().resolve()),
        "-OutputDirectory", str(Path(output_directory).expanduser().resolve()),
        "-Fps", str(fps), "-Language", language, "-Model", model, "-ModelCache", model_cache,
    ]
    if include_scenes:
        args.append("-IncludeScenes")
    if annotations:
        args.extend(["-Annotations", str(Path(annotations).expanduser().resolve())])
    if extract_keyframes:
        args.append("-ExtractKeyframes")
    if include_visual_lipsync:
        args.extend(["-IncludeVisualLipsync", "-VisualSampleSeconds", str(visual_sample_seconds)])
    if semantic_labels:
        args.extend(["-SemanticLabels", semantic_labels, "-SemanticModel", semantic_model, "-SemanticCache", semantic_cache])
    if normalize_master_audio:
        args.extend(["-NormalizeMasterAudio", "-IntegratedLoudness", str(integrated_loudness), "-TruePeak", str(true_peak), "-LoudnessRange", str(loudness_range)])
    if transcribe_master:
        args.append("-TranscribeMaster")
    result = subprocess.run(args, capture_output=True, text=True, timeout=900, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("pipeline_failed", detail or "Lipsync pipeline failed.", "Check the media, scenario and model cache.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("pipeline_invalid_output", "Lipsync pipeline returned invalid JSON.", "Inspect the PowerShell helper output.") from exc


def _validate_edit_plan(data: dict[str, Any]) -> dict[str, Any]:
    errors: list[str] = []
    warnings: list[str] = []
    fps = float(data.get("fps", 0) or 0)
    if fps <= 0:
        errors.append("Plan FPS must be positive.")
    planned = [beat for beat in data.get("beats", []) if beat.get("status") == "planned"]
    intervals: list[tuple[int, int, str]] = []
    for index, beat in enumerate(planned):
        label = str(beat.get("id") or beat.get("take_name") or index)
        media = Path(str(beat.get("file", ""))).expanduser()
        if not media.is_file():
            errors.append(f"Beat {label} media does not exist: {media}")
        start = int(beat.get("start_frame", -1))
        end = int(beat.get("end_frame", -1))
        if start < 0 or end <= start:
            errors.append(f"Beat {label} has invalid timeline range {start}:{end}.")
        intervals.append((start, end, label))
        if float(beat.get("take_fps", 0) or 0) <= 0:
            warnings.append(f"Beat {label} has no positive source FPS; project FPS conversion may be approximate.")
    for previous, current in zip(sorted(intervals), sorted(intervals)[1:]):
        if current[0] < previous[1]:
            errors.append(f"Beats {previous[2]} and {current[2]} overlap on the timeline.")
    return {"valid": not errors, "errors": errors, "warnings": warnings}


def _list_capabilities(kind: str = "all", search: str | None = None) -> dict[str, Any]:
    if kind not in {"all", "filters", "transitions"}:
        raise ProjectError("invalid_capability_kind", "kind must be all, filters or transitions.", "Choose a supported capability kind.")
    temp_path = Path(tempfile.gettempdir()) / f"kdenlive-capabilities-{uuid.uuid4().hex}.json"
    args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(CAPABILITIES), "-Json", str(temp_path)]
    try:
        result = subprocess.run(args, capture_output=True, text=True, timeout=60, check=False)
        if result.returncode:
            detail = (result.stderr or result.stdout).strip()
            raise ProjectError("capability_query_failed", detail or "MLT capability query failed.", "Check the installed melt executable.")
        data = json.loads(temp_path.read_text(encoding="utf-8-sig"))
    except json.JSONDecodeError as exc:
        raise ProjectError("capability_invalid_output", "MLT capability query returned invalid JSON.", "Inspect the capability helper output.") from exc
    finally:
        temp_path.unlink(missing_ok=True)
    if kind != "all":
        data = {**data, "filters": data.get("filters", []) if kind == "filters" else [], "transitions": data.get("transitions", []) if kind == "transitions" else []}
    if search:
        needle = search.lower()
        data["filters"] = [item for item in data.get("filters", []) if needle in item.lower()]
        data["transitions"] = [item for item in data.get("transitions", []) if needle in item.lower()]
    data["counts"] = {"filters": len(data.get("filters", [])), "transitions": len(data.get("transitions", []))}
    return data


def _validate_plan_file(plan: str) -> dict[str, Any]:
    plan_path = Path(plan).expanduser().resolve()
    if not plan_path.is_file():
        raise ProjectError("plan_missing", f"Edit plan does not exist: {plan_path}", "Pass an existing edit-plan.json.")
    try:
        data = json.loads(plan_path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as exc:
        raise ProjectError("plan_invalid_json", "Edit plan is not valid JSON.", "Regenerate the plan before validating it.") from exc
    validation = _validate_edit_plan(data)
    master = Path(str(data.get("master_audio", ""))).expanduser()
    if not master.is_file():
        validation["valid"] = False
        validation["errors"].append(f"Master audio does not exist: {master}")
    return {"plan": str(plan_path), "status": "ok" if validation["valid"] else "invalid", **validation}


def _diagnose_bridge(model_cache: str = r"D:\ai-toolkit\models\huggingface") -> dict[str, Any]:
    result = subprocess.run(
        ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(DIAGNOSE), "-ModelCache", model_cache],
        capture_output=True, text=True, timeout=60, check=False,
    )
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("diagnose_failed", detail or "Bridge diagnosis failed.", "Inspect the local PowerShell environment.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("diagnose_invalid_output", "Bridge diagnosis returned invalid JSON.", "Inspect the diagnostic helper output.") from exc


def _diagnose_live_control() -> dict[str, Any]:
    executable = Path(os.environ.get("KDENLIVE_MCP_KDENLIVE", r"C:\Program Files\Kdenlive\bin\kdenlive.exe"))
    adapter = os.environ.get("KDENLIVE_MCP_LIVE_API", "")
    custom_available = bool(adapter and Path(adapter).expanduser().is_file())
    endpoint = live._discover_live_endpoint()
    endpoint_available = endpoint is not None
    return {
        "mode": "in_memory" if endpoint_available else ("custom_adapter" if custom_available else "file_backed"),
        "stock_in_memory_api": False,
        "kdenlive": str(executable),
        "kdenlive_available": executable.is_file(),
        "custom_adapter": str(Path(adapter).expanduser()) if adapter else None,
        "custom_adapter_available": custom_available,
        "live_endpoint_discovered": endpoint_available,
        "fallback": "open_project_live uses the single-instance Open action; edits remain revision-safe file-backed copies.",
        "next_step": "Live in-memory control is ready; use invoke_live_plugin with revision-safe methods." if endpoint_available else ("Set KDENLIVE_MCP_LIVE_API to a compatible adapter executable/script only when a custom Kdenlive scripting build is installed." if not custom_available else "Custom adapter detected; keep file-backed fallback enabled for unsupported operations."),
    }


def _create_speed_media(input_video: str, output_video: str, speed: float, mute_audio: bool) -> dict[str, Any]:
    if speed <= 0:
        raise ProjectError("invalid_speed", "Speed must be greater than zero.", "Use a positive speed factor such as 0.5 or 2.0.")
    args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(SPEED_MEDIA),
            "-InputVideo", str(Path(input_video).expanduser().resolve()), "-OutputVideo", str(Path(output_video).expanduser().resolve()), "-Speed", str(speed)]
    if mute_audio:
        args.append("-MuteAudio")
    result = subprocess.run(args, capture_output=True, text=True, timeout=900, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("speed_media_failed", detail or "Speed-adjusted media creation failed.", "Check the input video and FFmpeg installation.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("speed_media_invalid_output", "Speed helper returned invalid JSON.", "Inspect the FFmpeg helper output.") from exc


def _create_logo_overlay(input_video: str, logo: str, output_video: str, x: int, y: int, width: int, height: int, opacity: float) -> dict[str, Any]:
    args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(LOGO_OVERLAY),
            "-InputVideo", str(Path(input_video).expanduser().resolve()), "-Logo", str(Path(logo).expanduser().resolve()),
            "-OutputVideo", str(Path(output_video).expanduser().resolve()), "-X", str(x), "-Y", str(y),
            "-Width", str(width), "-Height", str(height), "-Opacity", str(opacity)]
    result = subprocess.run(args, capture_output=True, text=True, timeout=900, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("logo_overlay_failed", detail or "Logo overlay creation failed.", "Check the input video, logo and FFmpeg installation.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("logo_overlay_invalid_output", "Logo overlay helper returned invalid JSON.", "Inspect the FFmpeg helper output.") from exc


def _normalize_audio_media(input_media: str, output_media: str, integrated_loudness: float, true_peak: float, loudness_range: float) -> dict[str, Any]:
    args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(NORMALIZE_AUDIO),
            "-InputMedia", str(Path(input_media).expanduser().resolve()), "-OutputMedia", str(Path(output_media).expanduser().resolve()),
            "-IntegratedLoudness", str(integrated_loudness), "-TruePeak", str(true_peak), "-LoudnessRange", str(loudness_range)]
    result = subprocess.run(args, capture_output=True, text=True, timeout=900, check=False)
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("audio_normalization_failed", detail or "Audio normalization failed.", "Check the input media and FFmpeg installation.")
    try:
        return json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("audio_normalization_invalid_output", "Audio normalization returned invalid JSON.", "Inspect the FFmpeg helper output.") from exc


def _append_project_history(target: Path, plan_file: Path, result: dict[str, Any]) -> str:
    history_path = target.with_suffix(".history.json")
    entries: list[dict[str, Any]] = []
    if history_path.is_file():
        try:
            existing = json.loads(history_path.read_text(encoding="utf-8"))
            entries = list(existing.get("entries", []))
        except (OSError, json.JSONDecodeError):
            entries = []
    entries.append({
        "generated_at_utc": datetime.now(timezone.utc).isoformat(),
        "plan": str(plan_file),
        "project_sha256": result.get("saved_sha256"),
        "profile": result.get("profile"),
        "inserted": result.get("inserted", []),
        "unresolved_beats": result.get("unresolved_beats", []),
        "mix_duration": result.get("mix_duration", 0),
        "warnings": result.get("warnings", []),
    })
    history_path.write_text(json.dumps({"project": str(target), "entries": entries}, ensure_ascii=False, indent=2), encoding="utf-8")
    return str(history_path)


def _get_project_history(project: str, max_entries: int = 50) -> dict[str, Any]:
    target = Path(project).expanduser().resolve()
    if target.suffix.lower() != ".kdenlive":
        raise ProjectError("invalid_project", f"Expected a .kdenlive project: {target}", "Pass an existing Kdenlive project path.")
    history_path = target.with_suffix(".history.json")
    if not history_path.is_file():
        raise ProjectError("history_not_found", f"Project history does not exist: {history_path}", "Build the project through the bridge first.")
    try:
        history = json.loads(history_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ProjectError("history_invalid", f"Could not read project history: {history_path}", "Repair or remove the invalid history file.") from exc
    entries = history.get("entries", [])
    if not isinstance(entries, list):
        raise ProjectError("history_invalid", "Project history entries must be a JSON array.", "Repair the history file format.")
    limit = max(1, min(int(max_entries), 500))
    return {
        "project": str(target),
        "history": str(history_path),
        "entry_count": len(entries),
        "entries": list(reversed(entries[-limit:])),
    }


def _resolve_profile(requested: str, planned: list[dict[str, Any]]) -> tuple[str, dict[str, Any]]:
    if requested.lower() != "auto":
        return requested, {"requested": requested, "resolved": requested, "mode": "explicit", "warnings": []}
    media = Path(str(planned[0].get("file", ""))).expanduser().resolve()
    ffprobe = os.environ.get("KDENLIVE_MCP_FFPROBE") or shutil.which("ffprobe") or r"C:\Program Files\Kdenlive\bin\ffprobe.exe"
    args = [str(ffprobe), "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,r_frame_rate,field_order", "-of", "json", str(media)]
    result = subprocess.run(args, capture_output=True, text=True, timeout=30, check=False)
    if result.returncode:
        raise ProjectError("profile_probe_failed", f"Could not inspect the first video take: {media}", "Install ffprobe or pass an explicit profile/template.")
    try:
        stream = json.loads(result.stdout).get("streams", [])[0]
        width = int(stream["width"])
        height = int(stream["height"])
        rate_text = str(stream.get("r_frame_rate", "24/1"))
        numerator, denominator = rate_text.split("/", 1)
        fps = float(numerator) / float(denominator)
    except (IndexError, KeyError, ValueError, json.JSONDecodeError) as exc:
        raise ProjectError("profile_probe_invalid", f"ffprobe returned incomplete video metadata for: {media}", "Pass an explicit profile/template.") from exc
    candidates = {
        (1920, 1080, 24): "atsc_1080p_24", (1920, 1080, 25): "atsc_1080p_25", (1920, 1080, 30): "atsc_1080p_30",
        (1280, 720, 24): "atsc_720p_24", (1280, 720, 25): "atsc_720p_25", (1280, 720, 30): "atsc_720p_30",
        (1080, 1920, 30): "vertical_hd_30", (1080, 1920, 60): "vertical_hd_60",
        (1080, 1080, 30): "square_1080p_30", (1080, 1080, 60): "square_1080p_60",
    }
    rounded_fps = min((24, 25, 30, 60), key=lambda value: abs(value - fps))
    resolved = candidates.get((width, height, rounded_fps))
    warnings: list[str] = []
    if not resolved:
        if height > width:
            resolved = "vertical_hd_30" if rounded_fps < 45 else "vertical_hd_60"
        elif abs(width / max(height, 1) - 1.0) < 0.05:
            resolved = "square_1080p_30" if rounded_fps < 45 else "square_1080p_60"
        elif width >= 1920:
            resolved = "atsc_1080p_30" if rounded_fps >= 28 else "atsc_1080p_25"
        else:
            resolved = "atsc_720p_30" if rounded_fps >= 28 else "atsc_720p_25"
        warnings.append(f"No exact stock profile for {width}x{height} at {fps:.3f} fps; selected nearest profile {resolved}.")
    return resolved, {"requested": requested, "resolved": resolved, "mode": "auto", "source_media": str(media), "width": width, "height": height, "fps": fps, "warnings": warnings}


def _build_project(
    plan_path: str,
    destination: str,
    profile: str,
    overwrite: bool,
    template: str | None = None,
    mix_duration: int = 0,
    open_live: bool = False,
) -> dict[str, Any]:
    plan_file = Path(plan_path).expanduser().resolve()
    target = Path(destination).expanduser().resolve()
    if not plan_file.is_file():
        raise ProjectError("invalid_plan", f"Edit plan does not exist: {plan_file}", "Pass an existing edit-plan.json.")
    if target.exists() and not overwrite:
        raise ProjectError("destination_exists", f"Destination already exists: {target}", "Set overwrite=true or choose another destination.")
    data = json.loads(plan_file.read_text(encoding="utf-8"))
    validation = _validate_edit_plan(data)
    if not validation["valid"]:
        raise ProjectError("invalid_edit_plan", "Edit plan validation failed: " + " | ".join(validation["errors"]), "Fix the plan before building the project.")
    master = Path(data["master_audio"]).expanduser().resolve()
    planned = [beat for beat in data.get("beats", []) if beat.get("status") == "planned"]
    if not master.is_file():
        raise ProjectError("master_audio_missing", f"Master audio does not exist: {master}", "Fix master_audio in the manifest/plan.")
    if not planned:
        raise ProjectError("empty_edit_plan", "The edit plan contains no planned beats.", "Resolve at least one beat before building a project.")
    resolved_profile, profile_info = _resolve_profile(profile, planned)

    target.parent.mkdir(parents=True, exist_ok=True)
    template_path = Path(template).expanduser().resolve() if template else None
    if template_path and not template_path.is_file():
        raise ProjectError("template_missing", f"Template project does not exist: {template_path}", "Pass an existing .kdenlive template.")
    temporary = target.with_name(f".{target.stem}.build-{uuid.uuid4().hex}.kdenlive")
    try:
        if template_path:
            edit = writer.open_for_edit(str(template_path))
            source_project = template_path
        else:
            build_env = dict(os.environ)
            build_env.setdefault("KDENLIVE_MCP_FLATPAK", "off")
            if os.environ.get("KDENLIVE_MCP_MELT"):
                build_env["KDENLIVE_MCP_MELT"] = os.environ["KDENLIVE_MCP_MELT"]
            create.create_project(str(temporary), str(master), profile=resolved_profile, overwrite=True, env=build_env)
            edit = writer.open_for_edit(str(temporary))
            source_project = temporary
        plan_fps = float(data.get("fps", 24))
        project_fps = float(edit.doc.rate.num) / float(edit.doc.rate.den)
        if plan_fps <= 0 or project_fps <= 0:
            raise ProjectError("invalid_fps", "Plan or project has an invalid frame rate.", "Use a positive FPS in the plan and profile.")
        media_paths = sorted({str(Path(beat["file"]).expanduser().resolve()) for beat in planned})
        added = edits.add_media(edit, media_paths)
        bin_ids = {item.media: item.bin_id for item in added}
        inserted = []
        warnings = []
        for beat in planned:
            media = str(Path(beat["file"]).expanduser().resolve())
            bin_id = bin_ids.get(media)
            if bin_id is None:
                raise ProjectError("plan_media_missing", f"Planned media was not added to the bin: {media}", "Check the plan paths.")
            start = int(round(int(beat["start_frame"]) / plan_fps * project_fps))
            end = int(round(int(beat["end_frame"]) / plan_fps * project_fps))
            source_fps = float(beat.get("take_fps") or project_fps)
            source_in = max(0, int(round(float(beat.get("source_in_seconds", 0)) * source_fps)))
            source_out = max(source_in, int(round(float(beat.get("source_out_seconds", 0)) * source_fps)) - 1)
            placement = timeline_edit.insert_clip(edit, bin_id, "V1", start, source_in, source_out, None)
            inserted.append({"id": beat.get("id"), "ref": placement.clips[0].ref, "start_frame": start, "end_frame": end, "source_fps": source_fps, "file": media})
        if mix_duration > 0:
            for current, following in zip(inserted, inserted[1:]):
                if current["end_frame"] != following["start_frame"]:
                    warnings.append(f"Skipped mix after {current['id']}: clips are not adjacent.")
                    continue
                try:
                    timeline_edit.add_mix(edit, current["ref"], edit.sha256, duration=mix_duration)
                except ProjectError as exc:
                    warnings.append(f"Skipped mix after {current['id']}: {exc}")
        saved = writer.save(edit, str(target), overwrite=overwrite)
        result = {
            "status": "ok",
            "project": str(target),
            "profile": resolved_profile,
            "profile_info": profile_info,
            "plan_fps": plan_fps,
            "project_fps": project_fps,
            "template": str(source_project) if template_path else None,
            "master_audio": str(master),
            "inserted": inserted,
            "unresolved_beats": [beat.get("id") for beat in data.get("beats", []) if beat.get("status") == "unresolved"],
            "mix_duration": mix_duration,
        "validation": validation,
            "warnings": profile_info["warnings"] + warnings,
            "saved_sha256": saved.sha256,
        }
        result["history"] = _append_project_history(target, plan_file, result)
        if open_live:
            result["live"] = live.open_project(str(target), os.environ.get("KDENLIVE_MCP_KDENLIVE", "kdenlive.exe"))
        return result
    finally:
        if temporary.exists():
            temporary.unlink()


def build_extended_server():
    server = build_server()

    @server.tool(
        name="add_track_transition",
        title="Add track transition",
        description=(
            "Add an installed MLT transition between two sequence tracks over a frame range. "
            "Writes a verified project copy; use apply_track_transition_live when the result "
            "should also be opened in the visible Kdenlive instance."
        ),
    )
    def add_track_transition(
        path: str,
        service: str,
        a_track: int,
        b_track: int,
        in_frame: int,
        out_frame: int,
        destination: str,
        properties: list[str] | None = None,
        overwrite: bool = False,
    ) -> dict[str, Any]:
        return _run_transition(path, service, a_track, b_track, in_frame, out_frame, properties or [], destination, overwrite)

    @server.tool(
        name="apply_track_transition_live",
        title="Apply track transition live",
        description=(
            "Add an MLT transition to a new project copy and immediately open that copy in the "
            "single visible Kdenlive instance. This is a file-backed live projection: Kdenlive "
            "is refreshed through its normal Open action and the source project is never replaced."
        ),
    )
    def apply_track_transition_live(
        path: str,
        service: str,
        a_track: int,
        b_track: int,
        in_frame: int,
        out_frame: int,
        destination: str,
        properties: list[str] | None = None,
        overwrite: bool = False,
    ) -> dict[str, Any]:
        result = _run_transition(path, service, a_track, b_track, in_frame, out_frame, properties or [], destination, overwrite)
        result["live"] = live.open_project(result["project"], os.environ.get("KDENLIVE_MCP_KDENLIVE", "kdenlive.exe"))
        return result

    @server.tool(
        name="plan_edit_from_scenario",
        title="Plan edit from scenario",
        description=(
            "Choose audio-synchronized takes for scenario beats and write a reviewable edit "
            "plan JSON. Unresolved beats are reported instead of being filled with guesses."
        ),
    )
    def plan_edit_from_scenario(
        manifest: str,
        scenario: str,
        destination: str,
        fps: int = 24,
    ) -> dict[str, Any]:
        return _run_plan(manifest, scenario, destination, fps)

    @server.tool(
        name="apply_content_annotations",
        title="Apply content annotations",
        description=(
            "Merge vision/content annotations into a lipsync manifest by take path or name. "
            "The resulting tags, subjects and actions are consumed by plan_edit_from_scenario."
        ),
    )
    def apply_content_annotations(
        manifest: str,
        annotations: str,
        destination: str,
    ) -> dict[str, Any]:
        return _apply_content_annotations(manifest, annotations, destination)

    @server.tool(
        name="prepare_lipsync_pipeline",
        title="Prepare lipsync pipeline",
        description=(
            "Run take audio matching, optional scene/content analysis, optional WhisperX "
            "transcription and scenario planning as one reproducible operation."
        ),
    )
    def prepare_lipsync_pipeline(
        master_audio: str,
        takes_folder: str,
        scenario: str,
        output_directory: str,
        fps: int = 24,
        include_scenes: bool = False,
        annotations: str | None = None,
        extract_keyframes: bool = False,
        include_visual_lipsync: bool = False,
        visual_sample_seconds: float = 0.10,
        semantic_labels: str | None = None,
        semantic_model: str = "openai/clip-vit-base-patch32",
        semantic_cache: str = r"D:\ai-toolkit\models\huggingface",
        normalize_master_audio: bool = False,
        integrated_loudness: float = -16.0,
        true_peak: float = -1.5,
        loudness_range: float = 11.0,
        transcribe_master: bool = False,
        language: str = "cs",
        model: str = "tiny",
        model_cache: str = r"D:\ai-toolkit\models\huggingface",
    ) -> dict[str, Any]:
        return _run_pipeline(
            master_audio, takes_folder, scenario, output_directory, fps,
            include_scenes, annotations, extract_keyframes, include_visual_lipsync, visual_sample_seconds, semantic_labels, semantic_model, semantic_cache, normalize_master_audio, integrated_loudness, true_peak, loudness_range, transcribe_master, language, model, model_cache,
        )

    @server.tool(
        name="prepare_and_build_lipsync_project",
        title="Prepare and build lipsync project",
        description=(
            "Run the lipsync analysis pipeline and build a Kdenlive project from its edit plan. "
            "Unresolved beats are never filled with guessed media."
        ),
    )
    def prepare_and_build_lipsync_project(
        master_audio: str,
        takes_folder: str,
        scenario: str,
        output_directory: str,
        project_destination: str,
        fps: int = 24,
        profile: str = "auto",
        mix_duration: int = 0,
        overwrite: bool = False,
        template: str | None = None,
        include_scenes: bool = False,
        annotations: str | None = None,
        extract_keyframes: bool = False,
        include_visual_lipsync: bool = False,
        visual_sample_seconds: float = 0.10,
        semantic_labels: str | None = None,
        semantic_model: str = "openai/clip-vit-base-patch32",
        semantic_cache: str = r"D:\ai-toolkit\models\huggingface",
        normalize_master_audio: bool = False,
        integrated_loudness: float = -16.0,
        true_peak: float = -1.5,
        loudness_range: float = 11.0,
        transcribe_master: bool = False,
        language: str = "cs",
        model: str = "tiny",
        model_cache: str = r"D:\ai-toolkit\models\huggingface",
        open_live: bool = False,
    ) -> dict[str, Any]:
        prepared = _run_pipeline(
            master_audio, takes_folder, scenario, output_directory, fps,
            include_scenes, annotations, extract_keyframes, include_visual_lipsync, visual_sample_seconds, semantic_labels, semantic_model, semantic_cache, normalize_master_audio, integrated_loudness, true_peak, loudness_range, transcribe_master, language, model, model_cache,
        )
        built = _build_project(
            prepared["plan"], project_destination, profile, overwrite, template,
            mix_duration, open_live,
        )
        return {"pipeline": prepared, "project": built}

    @server.tool(
        name="list_capabilities",
        title="List MLT capabilities",
        description="List installed MLT filters and transitions, optionally filtered by kind and name.",
    )
    def list_capabilities(
        kind: str = "all",
        search: str | None = None,
    ) -> dict[str, Any]:
        return _list_capabilities(kind, search)

    @server.tool(
        name="validate_edit_plan",
        title="Validate edit plan",
        description="Diagnose an edit plan before building a Kdenlive project; does not write or modify the project.",
    )
    def validate_edit_plan(plan: str) -> dict[str, Any]:
        return _validate_plan_file(plan)

    @server.tool(
        name="diagnose_bridge",
        title="Diagnose bridge environment",
        description="Run a read-only readiness check for Kdenlive, MLT, FFmpeg, WhisperX and cached models.",
    )
    def diagnose_bridge(
        model_cache: str = r"D:\ai-toolkit\models\huggingface",
    ) -> dict[str, Any]:
        return _diagnose_bridge(model_cache)

    @server.tool(
        name="diagnose_live_control",
        title="Diagnose live control",
        description="Report whether direct live timeline control is available and identify the safe file-backed fallback.",
    )
    def diagnose_live_control() -> dict[str, Any]:
        return _diagnose_live_control()

    @server.tool(
        name="invoke_live_plugin",
        title="Invoke live Kdenlive plugin",
        description="Send a revision-safe JSON timeline operation to the optional in-memory Kdenlive plugin; stock installs return a clear configuration error.",
    )
    def invoke_live_plugin(
        method: str,
        params: dict[str, object],
        pipe_name: str | None = None,
        token: str | None = None,
        timeout_ms: int = 3000,
    ) -> dict[str, object]:
        return live.invoke_plugin(
            method, params,
            pipe_name or os.environ.get("KDENLIVE_MCP_LIVE_PIPE", ""),
            token or os.environ.get("KDENLIVE_MCP_LIVE_TOKEN", ""),
            timeout_ms,
        )

    @server.tool(
        name="create_speed_adjusted_media",
        title="Create speed-adjusted media",
        description="Create a rendered slow-motion or fast-motion media copy with optional audio muting.",
    )
    def create_speed_adjusted_media(
        input_video: str,
        output_video: str,
        speed: float,
        mute_audio: bool = False,
    ) -> dict[str, Any]:
        return _create_speed_media(input_video, output_video, speed, mute_audio)

    @server.tool(
        name="create_logo_overlay_media",
        title="Create logo overlay media",
        description="Render a logo/image over video with explicit position, size and opacity.",
    )
    def create_logo_overlay_media(
        input_video: str,
        logo: str,
        output_video: str,
        x: int = 20,
        y: int = 20,
        width: int = 0,
        height: int = 0,
        opacity: float = 1.0,
    ) -> dict[str, Any]:
        return _create_logo_overlay(input_video, logo, output_video, x, y, width, height, opacity)

    @server.tool(
        name="normalize_audio_media",
        title="Normalize audio media",
        description="Render media with loudness normalization using LUFS, true-peak and loudness-range targets.",
    )
    def normalize_audio_media(
        input_media: str,
        output_media: str,
        integrated_loudness: float = -16.0,
        true_peak: float = -1.5,
        loudness_range: float = 11.0,
    ) -> dict[str, Any]:
        return _normalize_audio_media(input_media, output_media, integrated_loudness, true_peak, loudness_range)

    @server.tool(
        name="get_project_history",
        title="Get project history",
        description="Read the bridge-generated project build history without modifying the project or opening Kdenlive.",
    )
    def get_project_history(
        project: str,
        max_entries: int = 50,
    ) -> dict[str, Any]:
        return _get_project_history(project, max_entries)

    @server.tool(
        name="build_kdenlive_project_from_plan",
        title="Build Kdenlive project from edit plan",
        description=(
            "Build a real Kdenlive project from an edit-plan JSON. The master audio is kept on "
            "the audio timeline and planned takes are inserted on V1; unresolved beats are "
            "reported and are never filled with guessed media."
        ),
    )
    def build_kdenlive_project_from_plan(
        plan: str,
        destination: str,
        profile: str = "auto",
        overwrite: bool = False,
        template: str | None = None,
        mix_duration: int = 0,
        open_live: bool = False,
    ) -> dict[str, Any]:
        return _build_project(plan, destination, profile, overwrite, template, mix_duration, open_live)

    return server


if __name__ == "__main__":
    build_extended_server().run("stdio")
