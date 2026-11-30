[CmdletBinding()]
param(
    [string]$Environment = '.lipsync-venv',
    [string]$Model = 'tiny',
    [string]$ModelCache = '',
    [string]$Language = '',
    [switch]$DownloadModel
)

$ErrorActionPreference = 'Stop'
$python312 = (& uv python find 3.12).Trim()
if (-not $python312 -or -not (Test-Path -LiteralPath $python312)) {
    throw 'Python 3.12 is required. Install it with: uv python install 3.12'
}

& uv venv --python $python312 $Environment
$python = Join-Path (Resolve-Path -LiteralPath $Environment) 'Scripts\python.exe'
$env:UV_CACHE_DIR = Join-Path (Get-Location) '.uv-cache'
& uv pip install --reinstall --link-mode copy --python $python `
    --index-url 'https://download.pytorch.org/whl/cpu' `
    'torch==2.8.0' 'torchaudio==2.8.0'
& uv pip install --python $python --index-url 'https://pypi.org/simple' `
    -r (Join-Path $PSScriptRoot '..\requirements-lipsync.txt')

Write-Output "Lipsync environment ready: $python"
Write-Output "Run: $python bridge\transcribe-master-audio.py <audio> --output-json <json> --model tiny"
if ($DownloadModel) {
    $downloadArgs = @('--model', $Model, '--device', 'cpu', '--compute-type', 'int8')
    if ($Language) { $downloadArgs += @('--language', $Language) }
    if ($ModelCache) { New-Item -ItemType Directory -Force -Path $ModelCache | Out-Null; $downloadArgs += @('--cache-dir', $ModelCache) }
    & $python (Join-Path $PSScriptRoot 'download-whisperx-model.py') @downloadArgs
    if ($LASTEXITCODE -ne 0) { throw "WhisperX model download failed." }
    Write-Output "WhisperX model cached: $Model"
}
