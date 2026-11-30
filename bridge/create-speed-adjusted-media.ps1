[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$InputVideo,
    [Parameter(Mandatory = $true)] [string]$OutputVideo,
    [Parameter(Mandatory = $true)] [double]$Speed,
    [switch]$MuteAudio
)

$ErrorActionPreference = 'Stop'
if ($Speed -le 0) { throw 'Speed must be greater than zero.' }
$inputPath = (Resolve-Path -LiteralPath $InputVideo).Path
$outputPath = [IO.Path]::GetFullPath($OutputVideo)
if ([IO.Path]::GetExtension($outputPath).ToLowerInvariant() -notin @('.mp4', '.mov', '.mkv', '.webm')) { throw 'OutputVideo must be a video file.' }
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ffmpeg -and (Test-Path -LiteralPath 'C:\Program Files\Kdenlive\bin\ffmpeg.exe')) { $ffmpeg = 'C:\Program Files\Kdenlive\bin\ffmpeg.exe' }
if (-not $ffmpeg) { throw 'ffmpeg was not found.' }
$parent = Split-Path -Parent $outputPath
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$videoFilter = "setpts=PTS/$Speed"
$args = @('-hide_banner', '-loglevel', 'error', '-y', '-i', $inputPath, '-vf', $videoFilter)
if ($MuteAudio) {
    $args += @('-an')
} else {
    $audioFilters = [System.Collections.Generic.List[string]]::new()
    $remaining = $Speed
    while ($remaining -gt 2.0) { $audioFilters.Add('atempo=2.0'); $remaining /= 2.0 }
    while ($remaining -lt 0.5) { $audioFilters.Add('atempo=0.5'); $remaining /= 0.5 }
    $audioFilters.Add("atempo=$remaining")
    $args += @('-af', ($audioFilters -join ','), '-c:a', 'aac', '-b:a', '192k')
}
$args += @('-c:v', 'libx264', '-preset', 'medium', '-crf', '18', '-pix_fmt', 'yuv420p', $outputPath)
& $ffmpeg @args
if ($LASTEXITCODE -ne 0) { throw 'Speed-adjusted media creation failed.' }
[pscustomobject]@{ status = 'ok'; input = $inputPath; output = $outputPath; speed = $Speed; audio = if ($MuteAudio) { 'muted' } else { 'time_scaled' } } | ConvertTo-Json
