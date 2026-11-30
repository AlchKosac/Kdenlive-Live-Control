[CmdletBinding()]
param(
    [string]$QtRoot = 'D:\ai-toolkit\qt\6.8.3\msvc2022_64',
    [string]$BuildDirectory = "$PSScriptRoot\build"
)

$ErrorActionPreference = 'Stop'
$qtConfig = Join-Path $QtRoot 'lib\cmake\Qt6\Qt6Config.cmake'
if (-not (Test-Path -LiteralPath $qtConfig)) {
    throw "Qt6 development SDK was not found: $qtConfig. Run bootstrap-qt.ps1 or set -QtRoot."
}
$qtDir = Split-Path -Parent $qtConfig
cmake -S $PSScriptRoot -B $BuildDirectory -G 'Visual Studio 17 2022' -A x64 "-DCMAKE_PREFIX_PATH=$QtRoot" "-DQt6_DIR=$qtDir"
if ($LASTEXITCODE -ne 0) {
    throw "CMake configure failed with exit code $LASTEXITCODE."
}
cmake --build $BuildDirectory --config Release
if ($LASTEXITCODE -ne 0) { throw "Plugin build failed with exit code $LASTEXITCODE." }
Write-Output ("plugin_build=" + (Join-Path $BuildDirectory 'Release'))
