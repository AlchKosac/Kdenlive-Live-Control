[CmdletBinding()]
param(
    [string]$Python = '.lipsync-venv\Scripts\python.exe',
    [string]$ModelCache = 'D:\ai-toolkit\models\huggingface'
)

$ErrorActionPreference = 'Stop'
function Find-Tool([string]$Name, [string]$Fallback) {
    $command = Get-Command $Name -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    if ($Fallback -and (Test-Path -LiteralPath $Fallback)) { return $Fallback }
    return $null
}

$pythonPath = if ([IO.Path]::IsPathRooted($Python)) { $Python } else { Join-Path (Get-Location) $Python }
$tools = [ordered]@{
    kdenlive = Find-Tool 'kdenlive' 'C:\Program Files\Kdenlive\bin\kdenlive.exe'
    melt = Find-Tool 'melt' 'C:\Program Files\Kdenlive\bin\melt.exe'
    ffmpeg = Find-Tool 'ffmpeg' 'C:\Program Files\Kdenlive\bin\ffmpeg.exe'
    ffprobe = Find-Tool 'ffprobe' 'C:\Program Files\Kdenlive\bin\ffprobe.exe'
    kdenlive_render = Find-Tool 'kdenlive_render' 'C:\Program Files\Kdenlive\bin\kdenlive_render.exe'
}
$scripts = @('mcp_server.py', 'prepare-lipsync-pipeline.ps1', 'apply-content-annotations.ps1', 'plan-edit-from-scenario.ps1')
$scriptStatus = [ordered]@{}
foreach ($script in $scripts) { $scriptStatus[$script] = Test-Path -LiteralPath (Join-Path $PSScriptRoot $script) }
$models = [ordered]@{
    asr_tiny = Test-Path -LiteralPath (Join-Path $ModelCache 'hub\models--Systran--faster-whisper-tiny')
    alignment_cs = Test-Path -LiteralPath (Join-Path $ModelCache 'hub\models--comodoro--wav2vec2-xls-r-300m-cs-250')
}
$whisperx = $false
if (Test-Path -LiteralPath $pythonPath) {
    & $pythonPath -c 'import whisperx' 2>$null
    $whisperx = $LASTEXITCODE -eq 0
}
$required = @($tools.kdenlive, $tools.melt, $tools.ffmpeg, $tools.ffprobe, $whisperx, $models.asr_tiny, $models.alignment_cs) + @($scriptStatus.Values)
[ordered]@{
    status = if (@($required | Where-Object { -not $_ }).Count -eq 0) { 'ready' } else { 'incomplete' }
    python = if (Test-Path -LiteralPath $pythonPath) { $pythonPath } else { $null }
    model_cache = $ModelCache
    tools = $tools
    whisperx = $whisperx
    models = $models
    scripts = $scriptStatus
    render_backends = [ordered]@{
        kdenlive_cli = [bool]$tools.kdenlive_render
        melt_fallback = [bool]$tools.melt
    }
} | ConvertTo-Json -Depth 8
