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
