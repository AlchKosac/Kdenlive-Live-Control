param(
    [string]$Melt = "",
    [string]$Json = ""
)

$ErrorActionPreference = 'Stop'
if (-not $Melt) {
    $meltCommand = Get-Command melt -ErrorAction SilentlyContinue
    if ($meltCommand) {
        $Melt = $meltCommand.Source
    } elseif (Test-Path -LiteralPath 'C:\Program Files\Kdenlive\bin\melt.exe') {
        $Melt = 'C:\Program Files\Kdenlive\bin\melt.exe'
    } else {
        throw 'melt was not found; pass -Melt with the installed executable path.'
    }
}

function Get-CapabilityNames([string]$Kind) {
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $lines = & $Melt -query $Kind 2>&1 | ForEach-Object { "$($_)" }
    } finally {
        $ErrorActionPreference = $previousPreference
    }
    if ($LASTEXITCODE -ne 0) { throw "melt -query $Kind failed." }
    @($lines | ForEach-Object {
        if ($_ -match '^\s+-\s+(.+?)\s*$') { $Matches[1] }
    })
}

$result = [ordered]@{
    generated_at = [DateTime]::UtcNow.ToString('o')
    melt = $Melt
    filters = @(Get-CapabilityNames 'filters')
    transitions = @(Get-CapabilityNames 'transitions')
}

if ($Json) {
    $result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $Json -Encoding utf8
    Write-Output "Wrote $Json"
} else {
    [pscustomobject]@{
        Melt = $result.melt
        Filters = $result.filters.Count
        Transitions = $result.transitions.Count
    } | Format-List
    "`nTransitions:"
    $result.transitions
}
