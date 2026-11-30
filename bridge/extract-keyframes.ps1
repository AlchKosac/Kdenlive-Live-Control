[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Video,

    [Parameter(Mandatory = $true)]
    [string]$OutputDirectory,

    [double]$IntervalSeconds = 2,
    [int]$Width = 384,
    [string]$OutputJson
)

$ErrorActionPreference = 'Stop'
function Resolve-Tool([string]$Name) {
    $found = Get-Command $Name -ErrorAction SilentlyContinue
    if ($found) { return $found.Source }
    $fallback = Join-Path 'C:\Program Files\Kdenlive\bin' "$Name.exe"
    if (Test-Path -LiteralPath $fallback) { return $fallback }
    throw "$Name.exe was not found."
}

$ffmpeg = Resolve-Tool 'ffmpeg'
$path = (Resolve-Path -LiteralPath $Video).Path
if ($IntervalSeconds -le 0) { throw 'IntervalSeconds must be positive.' }
if ($Width -lt 64) { throw 'Width must be at least 64 pixels.' }
$out = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Force -Path $out | Out-Null
$stem = [IO.Path]::GetFileNameWithoutExtension($path)
$pattern = Join-Path $out ($stem + '-%05d.jpg')
$fps = 1.0 / $IntervalSeconds
& $ffmpeg -hide_banner -loglevel error -y -i $path -vf "fps=$fps,scale=${Width}:-2:force_original_aspect_ratio=decrease" -q:v 3 $pattern
if ($LASTEXITCODE -ne 0) { throw "Keyframe extraction failed: $path" }
$files = @(Get-ChildItem -LiteralPath $out -Filter ($stem + '-*.jpg') -File | Sort-Object Name)
$frames = [System.Collections.Generic.List[object]]::new()
for ($i = 0; $i -lt $files.Count; $i++) {
    $frames.Add([ordered]@{
        index = $i
        time_seconds = [math]::Round($i * $IntervalSeconds, 3)
        file = $files[$i].FullName
    })
}
$result = [ordered]@{
    video = $path
    output_directory = $out
    interval_seconds = $IntervalSeconds
    width = $Width
    keyframe_count = $frames.Count
    keyframes = $frames
    method = 'ffmpeg_periodic_keyframes'
}
$json = $result | ConvertTo-Json -Depth 6
if ($OutputJson) {
    $parent = Split-Path -Parent $OutputJson
    if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $json | Set-Content -LiteralPath $OutputJson -Encoding UTF8
}
$json
