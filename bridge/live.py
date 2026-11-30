"""Windows live projection helpers for the Kdenlive MCP server."""

from __future__ import annotations

import os
import json
import subprocess
from pathlib import Path

from mcp_kdenlive.errors import ProjectError


BRIDGE = Path(__file__).resolve().parent / "kdenlive-container.ps1"
PLUGIN_REQUEST = Path(__file__).resolve().parent / "live-plugin-request.ps1"


def open_project(project: str, kdenlive: str) -> dict[str, str]:
    path = Path(project).expanduser().resolve()
    exe = Path(kdenlive).expanduser().resolve()
    if os.name != "nt":
        raise ProjectError("live_windows_only", "The live Kdenlive bridge currently supports Windows only.", "Run the standard file-based tools on Linux.")
    if path.suffix.lower() != ".kdenlive" or not path.is_file():
        raise ProjectError("invalid_project", f"Project does not exist or is not a .kdenlive file: {path}", "Pass an existing absolute .kdenlive path.")
    if not exe.is_file():
        raise ProjectError("kdenlive_missing", f"Kdenlive executable was not found: {exe}", "Set KDENLIVE_MCP_KDENLIVE to the installed executable.")
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(BRIDGE), "-Project", str(path), "-Kdenlive", str(exe),
             "-ContainerRoot", os.environ.get("KDENLIVE_MCP_CONTAINER_ROOT", str(Path(__file__).resolve().parent.parent / "container"))],
            capture_output=True,
            text=True,
            timeout=45,
            check=False,
        )
    except OSError as exc:
        raise ProjectError("live_bridge_failed", str(exc), "Check that Windows PowerShell is available.") from exc
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("live_bridge_failed", detail or "The Kdenlive live bridge failed.", "Keep Kdenlive running and retry.")
    return {"project": str(path), "status": "opened_in_kdenlive", "detail": result.stdout.strip()}


def _discover_live_endpoint() -> tuple[str, str] | None:
    candidates: list[Path] = []
    explicit = os.environ.get("KDENLIVE_MCP_LIVE_ENDPOINT")
    if explicit:
        candidates.append(Path(explicit).expanduser())
    executable = os.environ.get("KDENLIVE_MCP_KDENLIVE")
    if executable:
        candidates.extend(Path(executable).expanduser().resolve().parent.glob("kdenlive-live-control-*.json"))
    runtime_root = Path(__file__).resolve().parent.parent / "container" / "versions"
    candidates.extend(runtime_root.glob("*/runtime/bin/kdenlive-live-control-*.json"))
    for endpoint in sorted({path.resolve() for path in candidates if path.is_file()}, key=lambda path: path.stat().st_mtime, reverse=True):
        try:
            payload = json.loads(endpoint.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        pipe, token = payload.get("pipe"), payload.get("token")
        if isinstance(pipe, str) and isinstance(token, str) and pipe and token:
            return pipe, token
    return None


def invoke_plugin(method: str, params: dict[str, object], pipe_name: str = "", token: str = "", timeout_ms: int = 3000) -> dict[str, object]:
    allowed_methods = {"capabilities", "get_timeline", "insert_clip", "move_clip", "trim_clip", "remove_clip", "add_mix", "set_effect"}
    if method not in allowed_methods:
        raise ProjectError("live_plugin_method_invalid", f"Unsupported live plugin method: {method}", "Use a documented timeline method.")
    if not pipe_name or not token:
        discovered = _discover_live_endpoint()
        if discovered:
            pipe_name, token = discovered
    if not pipe_name or not token:
        raise ProjectError("live_plugin_not_configured", "Live plugin pipe or token is missing.", "Start the custom Kdenlive runtime or set KDENLIVE_MCP_LIVE_PIPE and KDENLIVE_MCP_LIVE_TOKEN.")
    request = json.dumps({"id": "mcp", "method": method, "params": params}, ensure_ascii=False)
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(PLUGIN_REQUEST),
             "-PipeName", pipe_name, "-Token", token, "-RequestJson", request, "-TimeoutMilliseconds", str(timeout_ms)],
            capture_output=True, text=True, timeout=max(5, timeout_ms / 1000 + 2), check=False,
        )
    except OSError as exc:
        raise ProjectError("live_plugin_failed", str(exc), "Check PowerShell and the plugin pipe.") from exc
    if result.returncode:
        detail = (result.stderr or result.stdout).strip()
        raise ProjectError("live_plugin_failed", detail or "Live plugin request failed.", "Check the plugin process and token.")
    try:
        response = json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise ProjectError("live_plugin_invalid_output", "Live plugin returned invalid JSON.", "Inspect the plugin response.") from exc
    if not response.get("ok"):
        raise ProjectError("live_plugin_rejected", str(response.get("error", "unknown_error")), "Inspect the plugin request and current timeline state.")
    return response
