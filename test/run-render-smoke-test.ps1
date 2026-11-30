$ErrorActionPreference = 'Stop'

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "RENDER SMOKE TEST FAILED: $Message" }
}

$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$project = Join-Path $root 'test\2\youtube_short_24fps_match_final.kdenlive'
$melt = if ($env:KDENLIVE_MCP_MELT) { $env:KDENLIVE_MCP_MELT } else { 'C:\Program Files\Kdenlive\bin\melt.exe' }
$ffprobe = if ($env:KDENLIVE_MCP_FFPROBE) { $env:KDENLIVE_MCP_FFPROBE } else { 'C:\Program Files\Kdenlive\bin\ffprobe.exe' }
$output = Join-Path ([IO.Path]::GetTempPath()) ("kdenlive-render-smoke-" + [guid]::NewGuid().ToString('N') + '.mp4')

try {
    Assert-True ([IO.File]::Exists($project)) "fixture project is missing: $project"
    Assert-True ([IO.File]::Exists($melt)) "melt is missing: $melt"
    Assert-True ([IO.File]::Exists($ffprobe)) "ffprobe is missing: $ffprobe"

    & $melt $project "-consumer" "avformat:$output" vcodec=libx264 acodec=aac f=mp4 *> $null
    Assert-True ($LASTEXITCODE -eq 0) "melt exited with code $LASTEXITCODE"
    Assert-True ([IO.File]::Exists($output)) 'render output was not created'

    $probe = & $ffprobe -v error -show_entries format=duration -show_entries stream=codec_type -of json $output | ConvertFrom-Json
    $streamTypes = @($probe.streams | ForEach-Object codec_type)
    $duration = [double]$probe.format.duration
    Assert-True ($streamTypes -contains 'video') 'render has no video stream'
    Assert-True ($streamTypes -contains 'audio') 'render has no audio stream'
    Assert-True ($duration -gt 0) 'render duration is not positive'
    Write-Output ("render=ok duration_seconds={0:N3} streams={1}" -f $duration, (($streamTypes | Sort-Object -Unique) -join ','))
}
finally {
    Remove-Item -LiteralPath $output -Force -ErrorAction SilentlyContinue
}
