# Local test fixtures

The test project files and generated media in this directory are local-only
fixtures. They are ignored by Git because they are generated during Kdenlive
MCP testing and may contain machine-specific media paths.

Run the bridge smoke test from the repository root:

```powershell
.\test\run-smoke-tests.ps1
```

It checks the installed Kdenlive/MLT/ffprobe tools, render backend diagnostics,
script registration and required repository files without modifying a project.

Run the end-to-end render check separately:

```powershell
.\test\run-render-smoke-test.ps1
```

It renders a checked-in fixture through MLT, validates video/audio streams and
duration with ffprobe, and removes its temporary output afterward.
