[CmdletBinding()]
param(
    [string]$QtRoot = 'D:\ai-toolkit\qt',
    [string]$QtVersion = '6.8.3'
)

$ErrorActionPreference = 'Stop'
if (-not (Get-Command uvx -ErrorAction SilentlyContinue)) { throw 'uvx is required. Install uv or provide a Qt SDK manually.' }
New-Item -ItemType Directory -Force -Path $QtRoot | Out-Null
& uvx --from aqtinstall aqt install-qt windows desktop $QtVersion win64_msvc2022_64 -O $QtRoot
if ($LASTEXITCODE -ne 0) { throw "Qt download failed with exit code $LASTEXITCODE." }
Write-Output ("qt_root=" + (Join-Path $QtRoot ($QtVersion + '\msvc2022_64')))
