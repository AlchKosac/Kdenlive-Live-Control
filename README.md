# Kdenlive Live Control

Windows live-control bridge for [Kdenlive](https://kdenlive.org/) and the
local [`mcp-kdenlive`](https://github.com/mhbxyz/kdenlive-mcp) project tools.

The bridge opens a `.kdenlive` project in the visible Kdenlive application
through Kdenlive's own Windows launcher/IPC. It does not synthesize mouse input
and it does not replace a project file that Kdenlive has open in memory.

## What is included

- `bridge/kdenlive-container.ps1` — versioned side-by-side runtime manager;
  it never modifies the installed Kdenlive and falls back to the stock launcher.
- `bridge/open-kdenlive-project.ps1` — stock Windows launcher helper used by the fallback.
- `bridge/live.py` — Python helper used by the MCP integration.
- `bridge/find-video-match.ps1` — fast frame matching for aligning clips by
  visual similarity.
- `bridge/adaptive-brightness-match.ps1` — automatic brightness comparison
  and correction recommendation for matched clips.
- `bridge/list-mlt-capabilities.ps1` — discovers installed MLT filters and
  transitions.
- `bridge/add-track-transition.ps1` — safely adds a generic MLT transition
  between two sequence tracks over a frame range.
- `bridge/mcp_server.py` — local MCP entry point that preserves upstream tools
  and adds transition plus live-refresh capabilities.
- `bridge/match-master-audio.ps1` — finds the audio offset of a take against a
  master track and reports correlation/confidence as JSON.
- `bridge/analyze-take-folder.ps1` — batch-analyzes a folder of takes and writes
  a ranked lipsync manifest.
- `bridge/detect-video-scenes.ps1` — detects candidate scene boundaries using
  FFmpeg's scene score without requiring Python vision packages.
- `bridge/extract-keyframes.ps1` — exports representative frames and a JSON
  manifest for later vision/content analysis.
- `bridge/apply-content-annotations.ps1` — merges vision annotations into the
  lipsync manifest so scenario planning can score tags, subjects and actions.
- `bridge/transcribe-master-audio.py` — optional WhisperX transcript and
  word-alignment adapter.
- `bridge/analyze-visual-lipsync.py` — optional face/lower-face motion signal
  for refining audio-based lipsync candidates.
- `bridge/analyze-keyframes-semantics.py` — optional local CLIP classifier for
  turning keyframes into caller-defined content tags and confidence scores.
- `bridge/transcript-to-srt.py` — converts WhisperX segments to UTF-8 SRT
  subtitles; subtitle positioning is supported through ASS position tags and
  Kdenlive's upstream title/subtitle tools.
- `bridge/setup-lipsync.ps1` — reproducible Python 3.12/CPU setup for that
  adapter; model weights stay outside Git.
- `bridge/diagnose-bridge.ps1` — read-only readiness check for Kdenlive, MLT,
  FFmpeg, WhisperX and cached models.
- `plugin/` — Qt 6 `QLocalServer` IPC skeleton for a custom Kdenlive build;
  stock Kdenlive continues using the file-backed fallback.
- `container/versions/` — version manifests for compatible in-memory runtimes;
  manifests remain disabled until a matching runtime is installed and validated.
- `bridge/download-whisperx-model.py` — optional explicit model prefetch into
  the local Hugging Face cache; accepts `--cache-dir` for a separate disk.
- `bridge/plan-edit-from-scenario.ps1` — converts a lipsync manifest and
  scenario beats into a reviewable `edit-plan.json`.
- `bridge/prepare-lipsync-pipeline.ps1` — runs take analysis, optional
  keyframe extraction, master-audio normalization, content annotation merge,
  WhisperX transcription and scenario planning as one reproducible command.
- `apply_content_annotations` — MCP capability for attaching external vision
  metadata to takes before planning.
- `prepare_lipsync_pipeline` — MCP capability that runs the complete analysis
  pipeline and returns manifest, transcript and edit-plan paths.
- `include_visual_lipsync=true` — adds timecoded face/mouth-motion evidence to
  each take; it refines audio/WhisperX alignment and does not replace it.
- `prepare_and_build_lipsync_project` — runs the same pipeline and creates the
  Kdenlive project when the plan contains sufficiently confident beats.
- `list_capabilities` — MCP capability catalog for installed MLT filters and
  transitions, with optional name filtering.
- `validate_edit_plan` — read-only diagnostics for media paths, FPS and timeline
  overlaps before a project build.
- `diagnose_bridge` — read-only readiness check for the complete local bridge
  environment.
- `diagnose_live_control` — reports stock file-backed mode or an explicitly
  configured custom live scripting adapter.
- `create_speed_adjusted_media` — renders a slow-motion or fast-motion copy
  with optional audio muting.
- `create_logo_overlay_media` — renders an image/logo over video with explicit
  position, size and opacity.
- For a native separate overlay track, use upstream `add_media_to_bin`,
  `add_track(kind="video")` and `insert_clip`; this keeps the image as its own
  timeline clip without baking it into the source video.
- `normalize_audio_media` — renders media to a target integrated loudness,
  true peak and loudness range.
- `get_project_history` — reads the latest bridge build entries from the
  project's `.history.json` without opening or modifying Kdenlive.
- Upstream `list_effects`, `add_effect`, `update_effect` and `remove_effect`
  cover color correction, postprocessing, crop, transform and mask effects.
- Upstream `add_title` supports text overlays with alignment or exact `x/y`
  position; `set_clip_volume` and `set_clip_fades` control clip audio.
- Upstream `list_render_presets`, `render_project` and `start_render` provide
  final video export with selectable Kdenlive presets; `get_render_job` polls
  asynchronous renders.
- `build_kdenlive_project_from_plan` — MCP capability that turns an edit plan
  into a real Kdenlive project with master audio on A1 and takes on V1; it can
  add adjacent mixes and refresh the visible Kdenlive instance.
- `examples/lipsync-scenario.json` — minimal scenario-beat format.
- `examples/vision-annotations.json` — example content metadata consumed by
  the annotation merge and pipeline.
- `bridge/README.md` — integration notes.
- `HELP.md` — working commands, architecture and development roadmap.
- `test/` — local test fixtures; media and generated project files are ignored
  and are not published.

The main project-editing operations remain provided by `mcp-kdenlive`. The
configured local entry point now starts `bridge/mcp_server.py`, which preserves
the upstream tools and adds the transition, lipsync, capability-catalog and
plan-validation tools listed above. Restart the MCP server (or Codex) after
changing the configuration. The live operation remains file-backed: the
installed stock Kdenlive 26.08.3 has CLI support for opening/importing/rendering,
but no public command for writing a running timeline in memory. The edit and
single-instance Kdenlive refresh therefore happen in one MCP call. Direct
in-memory control would require a custom Kdenlive fork with an exported
scripting API.

## Video match

The bridge can find the nearest matching cut frame between two clips. It
compares the last frame of the reference clip against a configurable range in
the next clip with FFmpeg SSIM, preserves the source frame rate, and reports
the best-ranked candidates for a quick Kdenlive verification. This supports
matching moving subjects such as a character's pose, height, and position
when an exact frame is unavailable.

```powershell
.\bridge\find-video-match.ps1 `
  -Reference test\2\short_1.mp4 `
  -Candidate test\2\short_2.mp4 `
  -StartFrame 0 -EndFrame 80
```

## Implemented editing helpers

| Function | Capability | Result |
| --- | --- | --- |
| Video Match | Finds the nearest visual continuation frame using SSIM | Ranked candidate frames |
| Adaptive Brightness Match | Compares median luma and calculates a correction factor | Kdenlive Brightness factor recommendation |
| Live Single-Instance Open | Reuses the visible Kdenlive window for updates | No new process per project copy |

Brightness matching can be run with:

```powershell
.\bridge\adaptive-brightness-match.ps1 `
  -Reference test\2\short_1.mp4 `
  -Candidate test\2\short_2.mp4
```

## Requirements

- Windows 10/11
- Kdenlive 26.x installed
- Python environment containing `mcp-kdenlive`
- GitHub CLI (`gh`) only when publishing or maintaining the repository

## Configuration

The MCP server needs these environment variables:

```text
KDENLIVE_MCP_KDENLIVE=C:\\Program Files\\Kdenlive\\bin\\kdenlive.exe
KDENLIVE_MCP_LIVE_BRIDGE=C:\\path\\to\\bridge\\open-kdenlive-project.ps1
```

After the live tool is registered in the MCP server, call:

```text
open_project_live(path="C:\\path\\to\\project.kdenlive")
```

The helper starts Kdenlive when it is not running and forwards the project path
to the existing instance when it is already open.

## Safety

Use a new destination file for file-based edits and then project that result
into Kdenlive. This avoids Kdenlive overwriting an externally modified file
from its in-memory state. Do not commit personal Codex configuration, access
tokens, private media, or generated project files.

## License

The code in this repository is MIT licensed. Kdenlive and `mcp-kdenlive` are
separate projects with their own licenses; see their upstream repositories for
their licensing and attribution requirements.
