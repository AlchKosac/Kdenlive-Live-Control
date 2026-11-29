"""Windows live projection helpers for the Kdenlive MCP server."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

from mcp_kdenlive.errors import ProjectError


BRIDGE = Path(__file__).resolve().parent / "open-kdenlive-project.ps1"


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
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(BRIDGE), "-Project", str(path), "-Kdenlive", str(exe)],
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
