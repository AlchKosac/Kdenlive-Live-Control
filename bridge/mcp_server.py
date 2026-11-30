"""Local MCP entry point with project-specific Kdenlive extensions.

The upstream server remains the source of truth for normal project editing. This
wrapper adds the capabilities that belong to this repository and keeps the live
projection step in the same MCP transaction when requested.
"""

from __future__ import annotations

import json
import os
import subprocess
from pathlib import Path
from typing import Any

from mcp_kdenlive import live
from mcp_kdenlive.errors import ProjectError
from mcp_kdenlive.server import build_server


ROOT = Path(__file__).resolve().parent.parent
TRANSITION = ROOT / "bridge" / "add-track-transition.ps1"
PLAN = ROOT / "bridge" / "plan-edit-from-scenario.ps1"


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

    return server


if __name__ == "__main__":
    build_extended_server().run("stdio")
