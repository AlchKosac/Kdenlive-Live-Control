[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$MasterAudio,

    [Parameter(Mandatory = $true)]
    [string]$TakeVideo,

    [double]$TakeStartSeconds = 0,
    [double]$WindowSeconds = 4,
    [double]$SearchStepSeconds = 0.10,
    [int]$SampleRate = 2000,
    [string]$OutputJson
)

$ErrorActionPreference = 'Stop'

function Resolve-Tool([string]$Name) {
    $found = Get-Command $Name -ErrorAction SilentlyContinue
    if ($found) { return $found.Source }
    $fallback = Join-Path 'C:\Program Files\Kdenlive\bin' "$Name.exe"
    if (Test-Path -LiteralPath $fallback) { return $fallback }
    throw "$Name.exe was not found in PATH or C:\Program Files\Kdenlive\bin."
}

function ConvertTo-Samples([byte[]]$Bytes) {
    if (($Bytes.Length % 2) -ne 0) { throw 'Decoded PCM has an odd byte count.' }
    $count = [int]($Bytes.Length / 2)
    $samples = New-Object 'System.Int16[]' $count
    [Buffer]::BlockCopy($Bytes, 0, $samples, 0, $Bytes.Length)
    return $samples
}

function Get-NormalizedCorrelation([int16[]]$Reference, [int16[]]$Candidate, [int]$Offset) {
    $n = $Reference.Length
    $sumRef = [double]0
    $sumCand = [double]0
    for ($i = 0; $i -lt $n; $i++) {
        $sumRef += $Reference[$i]
        $sumCand += $Candidate[$Offset + $i]
    }
    $meanRef = $sumRef / $n
    $meanCand = $sumCand / $n
    $numerator = [double]0
    $refEnergy = [double]0
    $candEnergy = [double]0
    for ($i = 0; $i -lt $n; $i++) {
        $a = [double]$Reference[$i] - $meanRef
        $b = [double]$Candidate[$Offset + $i] - $meanCand
        $numerator += $a * $b
        $refEnergy += $a * $a
        $candEnergy += $b * $b
    }
    if ($refEnergy -le 0 -or $candEnergy -le 0) { return 0.0 }
    return $numerator / [math]::Sqrt($refEnergy * $candEnergy)
}

$ffmpeg = Resolve-Tool 'ffmpeg'
$ffprobe = Resolve-Tool 'ffprobe'
$master = (Resolve-Path -LiteralPath $MasterAudio).Path
$take = (Resolve-Path -LiteralPath $TakeVideo).Path
$fpsText = & $ffprobe -v error -select_streams v:0 -show_entries stream=r_frame_rate -of default=noprint_wrappers=1:nokey=1 $take | Select-Object -First 1
$takeFps = 0.0
if ($fpsText -match '^([0-9]+)/([0-9]+)$' -and [double]$Matches[2] -ne 0) {
    $takeFps = [math]::Round(([double]$Matches[1] / [double]$Matches[2]), 6)
}
$temp = Join-Path ([IO.Path]::GetTempPath()) ("kdenlive-audio-sync-" + [guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($temp) | Out-Null
$masterPcm = Join-Path $temp 'master.pcm'
$takePcm = Join-Path $temp 'take.pcm'

try {
    & $ffmpeg -hide_banner -loglevel error -y -i $master -vn -map 0:a:0 -ac 1 -ar $SampleRate -f s16le $masterPcm
    if ($LASTEXITCODE -ne 0) { throw "Could not decode master audio: $master" }
    & $ffmpeg -hide_banner -loglevel error -y -ss $TakeStartSeconds -i $take -vn -map 0:a:0 -t $WindowSeconds -ac 1 -ar $SampleRate -f s16le $takePcm
    if ($LASTEXITCODE -ne 0) { throw "Could not decode take audio: $take" }

    $masterSamples = ConvertTo-Samples ([IO.File]::ReadAllBytes($masterPcm))
    $takeSamples = ConvertTo-Samples ([IO.File]::ReadAllBytes($takePcm))
    $windowSamples = [math]::Min($takeSamples.Length, [int]($WindowSeconds * $SampleRate))
    if ($windowSamples -lt ($SampleRate * 1)) { throw 'The take does not contain at least one second of audio.' }
    if ($masterSamples.Length -lt $windowSamples) { throw 'Master audio is shorter than the matching window.' }

    $bestScore = -2.0
    $bestOffset = 0
    $step = [math]::Max(1, [int]($SearchStepSeconds * $SampleRate))
    $ref = New-Object 'System.Int16[]' $windowSamples
    [Array]::Copy($takeSamples, 0, $ref, 0, $windowSamples)
    for ($offset = 0; $offset -le ($masterSamples.Length - $windowSamples); $offset += $step) {
        $score = Get-NormalizedCorrelation $ref $masterSamples $offset
        if ($score -gt $bestScore) {
            $bestScore = $score
            $bestOffset = $offset
        }
    }
    $result = [ordered]@{
        master_audio = $master
        take_video = $take
        take_start_seconds = $TakeStartSeconds
        take_window_seconds = $windowSamples / $SampleRate
        master_start_seconds = $bestOffset / $SampleRate
        offset_seconds = ($bestOffset / $SampleRate) - $TakeStartSeconds
        offset_frames_at_24fps = [math]::Round((($bestOffset / $SampleRate) - $TakeStartSeconds) * 24, 3)
        take_fps = $takeFps
        correlation = [math]::Round($bestScore, 6)
        confidence = if ($bestScore -ge 0.85) { 'high' } elseif ($bestScore -ge 0.60) { 'medium' } else { 'low' }
        method = 'normalized_pcm_cross_correlation'
        sample_rate = $SampleRate
    }
    $json = $result | ConvertTo-Json -Depth 4
    if ($OutputJson) {
        $json | Set-Content -LiteralPath $OutputJson -Encoding UTF8
    }
    $json
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue }
}
