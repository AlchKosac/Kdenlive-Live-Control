$ErrorActionPreference = 'Stop'

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "SMOKE TEST FAILED: $Message" }
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$diagnostic = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'bridge\diagnose-bridge.ps1') | ConvertFrom-Json

Assert-True ($diagnostic.status -eq 'ready') 'bridge status is not ready'
Assert-True ([bool]$diagnostic.tools.kdenlive) 'Kdenlive executable is not detected'
Assert-True ([bool]$diagnostic.tools.melt) 'MLT melt executable is not detected'
Assert-True ([bool]$diagnostic.tools.ffprobe) 'ffprobe executable is not detected'
Assert-True ($null -ne $diagnostic.render_backends) 'render backend diagnostics are missing'
Assert-True ($null -ne $diagnostic.scripts) 'script diagnostics are missing'

foreach ($required in @(
    'bridge\mcp_server.py',
    'bridge\prepare-lipsync-pipeline.ps1',
    'bridge\normalize-audio-media.ps1',
    'bridge\create-logo-overlay-media.ps1',
    'HELP.md',
    'README.md'
)) {
    Assert-True ([IO.File]::Exists((Join-Path $root $required))) "required file is missing: $required"
}

Write-Output ("smoke=ok status={0} kdenlive_cli={1} melt_fallback={2}" -f `
    $diagnostic.status, $diagnostic.render_backends.kdenlive_cli, $diagnostic.render_backends.melt_fallback)
