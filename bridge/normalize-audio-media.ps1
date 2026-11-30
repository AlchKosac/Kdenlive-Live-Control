[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$InputMedia,
    [Parameter(Mandatory = $true)] [string]$OutputMedia,
    [double]$IntegratedLoudness = -16.0,
    [double]$TruePeak = -1.5,
    [double]$LoudnessRange = 11.0
)

$ErrorActionPreference = 'Stop'
if ($IntegratedLoudness -gt -5 -or $IntegratedLoudness -lt -40) { throw 'IntegratedLoudness must be between -40 and -5 LUFS.' }
if ($TruePeak -gt 0 -or $TruePeak -lt -10) { throw 'TruePeak must be between -10 and 0 dBTP.' }
if ($LoudnessRange -lt 1 -or $LoudnessRange -gt 30) { throw 'LoudnessRange must be between 1 and 30 LU.' }
$inputPath = (Resolve-Path -LiteralPath $InputMedia).Path
$outputPath = [IO.Path]::GetFullPath($OutputMedia)
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ffmpeg -and (Test-Path -LiteralPath 'C:\Program Files\Kdenlive\bin\ffmpeg.exe')) { $ffmpeg = 'C:\Program Files\Kdenlive\bin\ffmpeg.exe' }
if (-not $ffmpeg) { throw 'ffmpeg was not found.' }
$parent = Split-Path -Parent $outputPath
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$filter = "loudnorm=I=$IntegratedLoudness`:TP=$TruePeak`:LRA=$LoudnessRange"
$args = @('-hide_banner','-loglevel','error','-y','-i',$inputPath,'-map','0:v?','-map','0:a?','-c:v','copy','-af',$filter,'-c:a','aac','-b:a','192k',$outputPath)
& $ffmpeg @args
if ($LASTEXITCODE -ne 0) { throw 'Audio normalization failed.' }
[pscustomobject]@{ status='ok'; input=$inputPath; output=$outputPath; integrated_loudness=$IntegratedLoudness; true_peak=$TruePeak; loudness_range=$LoudnessRange } | ConvertTo-Json
