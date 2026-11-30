param(
    [Parameter(Mandatory=$true)][string]$Reference,
    [Parameter(Mandatory=$true)][string]$Candidate,
    [double]$TolerancePercent = 2.0,
    [string]$Ffmpeg = ""
)

$ErrorActionPreference = 'Stop'
if (-not $Ffmpeg) { $Ffmpeg = (Get-Command ffmpeg -ErrorAction Stop).Source }

foreach ($path in @($Reference, $Candidate)) {
    if (-not [IO.File]::Exists([IO.Path]::GetFullPath($path))) {
        throw "Media file does not exist: $path"
    }
}

$work = Join-Path $PSScriptRoot (".kdenlive-brightness-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null

function Get-LumaStats([string]$Path, [string]$OutputFile) {
    $outputForFilter = $OutputFile.Replace('\', '/').Replace(':', '\:')
    & $Ffmpeg -hide_banner -loglevel error -i ([IO.Path]::GetFullPath($Path)) `
        -vf "signalstats,metadata=print:key=lavfi.signalstats.YAVG:file='$outputForFilter'" `
        -an -f null NUL
    if ($LASTEXITCODE -ne 0) { throw "Could not analyze brightness: $Path" }
    $values = foreach ($line in Get-Content -LiteralPath $OutputFile) {
        if ($line -match 'YAVG=([0-9.]+)') { [double]$Matches[1] }
    }
    if (-not $values) { throw "No luma samples were produced: $Path" }
    return $values
}

try {
    $referenceValues = Get-LumaStats $Reference (Join-Path $work 'reference.log')
    $candidateValues = Get-LumaStats $Candidate (Join-Path $work 'candidate.log')

    $referenceMedian = ($referenceValues | Sort-Object)[[math]::Floor(($referenceValues.Count - 1) / 2)]
    $candidateMedian = ($candidateValues | Sort-Object)[[math]::Floor(($candidateValues.Count - 1) / 2)]
    $factor = $referenceMedian / $candidateMedian
    $needsCorrection = [math]::Abs($factor - 1.0) * 100 -gt $TolerancePercent
    if (-not $needsCorrection) { $factor = 1.0 }

    [pscustomobject]@{
        Reference = $Reference
        Candidate = $Candidate
        ReferenceMedianY = [math]::Round($referenceMedian, 2)
        CandidateMedianY = [math]::Round($candidateMedian, 2)
        BrightnessFactor = [math]::Round($factor, 4)
        NeedsCorrection = $needsCorrection
        Recommendation = if ($needsCorrection) { "Apply Brightness factor $([math]::Round($factor, 4)) to the candidate clip." } else { "No brightness correction needed." }
    } | Format-List
}
finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}
