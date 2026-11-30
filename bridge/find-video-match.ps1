param(
    [Parameter(Mandatory=$true)][string]$Reference,
    [Parameter(Mandatory=$true)][string]$Candidate,
    [int]$StartFrame = 0,
    [int]$EndFrame = 120,
    [int]$Top = 10,
    [string]$Ffmpeg = ""
)

$ErrorActionPreference = 'Stop'

if (-not $Ffmpeg) {
    $Ffmpeg = (Get-Command ffmpeg -ErrorAction Stop).Source
}

foreach ($path in @($Reference, $Candidate)) {
    if (-not [IO.File]::Exists([IO.Path]::GetFullPath($path))) {
        throw "Media file does not exist: $path"
    }
}
if ($StartFrame -lt 0 -or $EndFrame -lt $StartFrame) {
    throw "Invalid frame range: $StartFrame..$EndFrame"
}

$work = Join-Path $PSScriptRoot (".kdenlive-match-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$referenceImage = Join-Path $work 'reference.png'
$statsFile = Join-Path $work 'ssim.log'

try {
    $referencePath = [IO.Path]::GetFullPath($Reference)
    $frameCount = (& ffprobe -v error -select_streams v:0 -count_frames `
        -show_entries stream=nb_read_frames -of default=nw=1:nk=1 $referencePath).Trim()
    $lastFrame = [Math]::Max(0, [int]$frameCount - 1)
    & $Ffmpeg -hide_banner -loglevel error -y -i $referencePath `
        -vf "select=eq(n\,$lastFrame)" -fps_mode vfr -frames:v 1 -update 1 $referenceImage
    if ($LASTEXITCODE -ne 0) { throw "Could not extract the reference frame." }

    $range = "between(n,$StartFrame,$EndFrame)"
    $statsForFilter = $statsFile.Replace('\', '/').Replace(':', '\:')
    $filter = "[0:v]scale=192:344,format=gray[ref];[1:v]select='$range',scale=192:344,format=gray[cand];[ref][cand]ssim=stats_file='$statsForFilter'[out]"
    $framesToCompare = $EndFrame - $StartFrame + 1
    & $Ffmpeg -hide_banner -loglevel error -y -loop 1 -i $referenceImage `
        -i ([IO.Path]::GetFullPath($Candidate)) -filter_complex $filter `
        -map '[out]' -frames:v $framesToCompare -f null NUL
    if ($LASTEXITCODE -ne 0) { throw "Could not compare candidate frames." }

    $results = foreach ($line in Get-Content -LiteralPath $statsFile) {
        if ($line -match 'n:(\d+).*Y:([0-9.]+)') {
            [pscustomobject]@{
                Frame = $StartFrame + [int]$Matches[1]
                Score = [double]$Matches[2]
            }
        }
    }

    $results | Sort-Object Score -Descending | Select-Object -First $Top |
        Format-Table -AutoSize
}
finally {
    if (Test-Path -LiteralPath $work) {
        Remove-Item -LiteralPath $work -Recurse -Force
    }
}
