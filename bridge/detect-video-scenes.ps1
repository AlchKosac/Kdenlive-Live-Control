[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Video,

    [double]$Threshold = 0.35,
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
$ffprobe = Resolve-Tool 'ffprobe'
$path = (Resolve-Path -LiteralPath $Video).Path
$probe = & $ffprobe -v error -show_entries format=duration -of default=noprint_wrappers=1:nokey=1 $path
if ($LASTEXITCODE -ne 0) { throw "Could not read duration: $path" }
$duration = [double]::Parse(($probe | Select-Object -First 1), [Globalization.CultureInfo]::InvariantCulture)

$vf = "select='gt(scene,$Threshold)',showinfo"
$log = & $ffmpeg -hide_banner -loglevel info -i $path -vf $vf -an -f null NUL 2>&1
if ($LASTEXITCODE -ne 0) { throw "Scene analysis failed: $path" }
$cuts = [System.Collections.Generic.List[double]]::new()
foreach ($line in $log) {
    if ($line -match 'pts_time:([0-9]+(?:\.[0-9]+)?)') {
        $cuts.Add([double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture))
    }
}
$unique = @($cuts | Sort-Object -Unique)
$scenes = [System.Collections.Generic.List[object]]::new()
$start = 0.0
foreach ($cut in $unique) {
    if ($cut -gt $start) {
        $scenes.Add([ordered]@{ start_seconds = $start; end_seconds = $cut; duration_seconds = $cut - $start })
    }
    $start = $cut
}
if ($start -lt $duration) {
    $scenes.Add([ordered]@{ start_seconds = $start; end_seconds = $duration; duration_seconds = $duration - $start })
}
$result = [ordered]@{
    video = $path
    duration_seconds = $duration
    threshold = $Threshold
    cut_count = $unique.Count
    cuts_seconds = $unique
    scenes = $scenes
    method = 'ffmpeg_scene_score'
}
$json = $result | ConvertTo-Json -Depth 6
if ($OutputJson) {
    $parent = Split-Path -Parent $OutputJson
    if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $json | Set-Content -LiteralPath $OutputJson -Encoding UTF8
}
$json
