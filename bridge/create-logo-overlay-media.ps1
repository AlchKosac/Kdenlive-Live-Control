[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$InputVideo,
    [Parameter(Mandatory = $true)] [string]$Logo,
    [Parameter(Mandatory = $true)] [string]$OutputVideo,
    [int]$X = 20,
    [int]$Y = 20,
    [int]$Width = 0,
    [int]$Height = 0,
    [double]$Opacity = 1.0
)

$ErrorActionPreference = 'Stop'
if ($Opacity -lt 0 -or $Opacity -gt 1) { throw 'Opacity must be between 0 and 1.' }
$inputPath = (Resolve-Path -LiteralPath $InputVideo).Path
$logoPath = (Resolve-Path -LiteralPath $Logo).Path
$outputPath = [IO.Path]::GetFullPath($OutputVideo)
$ffmpeg = (Get-Command ffmpeg -ErrorAction SilentlyContinue).Source
if (-not $ffmpeg -and (Test-Path -LiteralPath 'C:\Program Files\Kdenlive\bin\ffmpeg.exe')) { $ffmpeg = 'C:\Program Files\Kdenlive\bin\ffmpeg.exe' }
if (-not $ffmpeg) { throw 'ffmpeg was not found.' }
$parent = Split-Path -Parent $outputPath
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$scale = if ($Width -gt 0 -and $Height -gt 0) { ",scale=$Width`:$Height" } elseif ($Width -gt 0) { ",scale=$Width`:-1" } else { '' }
$filter = "[1:v]format=rgba$scale,colorchannelmixer=aa=$Opacity[logo];[0:v][logo]overlay=$X`:$Y"
$args = @('-hide_banner','-loglevel','error','-y','-i',$inputPath,'-i',$logoPath,'-filter_complex',$filter,'-map','0:v:0','-map','0:a?','-c:v','libx264','-preset','medium','-crf','18','-pix_fmt','yuv420p','-c:a','aac','-b:a','192k',$outputPath)
& $ffmpeg @args
if ($LASTEXITCODE -ne 0) { throw 'Logo overlay creation failed.' }
[pscustomobject]@{ status='ok'; input=$inputPath; logo=$logoPath; output=$outputPath; x=$X; y=$Y; width=$Width; height=$Height; opacity=$Opacity } | ConvertTo-Json
