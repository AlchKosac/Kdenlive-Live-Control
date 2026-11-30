[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Manifest,

    [Parameter(Mandatory = $true)]
    [string]$Scenario,

    [Parameter(Mandatory = $true)]
    [string]$OutputJson,

    [int]$Fps = 24
)

$ErrorActionPreference = 'Stop'
$manifestData = Get-Content -Raw -LiteralPath $Manifest | ConvertFrom-Json
$scenarioData = Get-Content -Raw -LiteralPath $Scenario | ConvertFrom-Json
if (-not $scenarioData.beats) { throw 'Scenario must contain a beats array.' }

$takes = @($manifestData.takes | Where-Object { $_.status -eq 'matched' })
$plans = [System.Collections.Generic.List[object]]::new()
function Get-Values($object, [string]$name) {
    if ($null -eq $object) { return @() }
    $value = $object.$name
    if ($null -eq $value) { return @() }
    return @($value | ForEach-Object { ([string]$_).ToLowerInvariant() })
}
function Get-ContentValues($content, [string]$name, [double]$frameStart = -1, [double]$frameEnd = -1) {
    $values = [System.Collections.Generic.List[string]]::new()
    foreach ($value in (Get-Values $content $name)) { $values.Add($value) }
    foreach ($frame in @($content.keyframes)) {
        $include = $true
        if ($frameStart -ge 0 -and $frameEnd -ge 0 -and $null -ne $frame.time_seconds) {
            $time = [double]$frame.time_seconds
            $include = $time -ge $frameStart -and $time -lt $frameEnd
        }
        if ($include) {
            foreach ($value in (Get-Values $frame.content $name)) { $values.Add($value) }
        }
    }
    return @($values)
}
foreach ($beat in $scenarioData.beats) {
    if ($null -eq $beat.start_seconds -or $null -eq $beat.end_seconds) {
        throw "Beat '$($beat.id)' must define start_seconds and end_seconds."
    }
    $preferred = @($beat.preferred_files)
    $wantedTags = @(Get-Values $beat 'tags') + @(Get-Values $beat 'subjects') + @(Get-Values $beat 'actions')
    $candidates = foreach ($take in $takes) {
        $delta = [math]::Abs([double]$take.master_start_seconds - [double]$beat.start_seconds)
        $preferredBonus = if ($preferred -contains $take.name -or $preferred -contains $take.file) { 2.0 } else { 0.0 }
        $confidenceBonus = switch ($take.confidence) { 'high' { 2.0 } 'medium' { 1.0 } default { 0.0 } }
        $content = $take.content
        $sourceStart = [double]$beat.start_seconds - [double]$take.master_start_seconds
        $sourceEnd = [double]$beat.end_seconds - [double]$take.master_start_seconds
        $takeTags = @(Get-ContentValues $content 'tags' $sourceStart $sourceEnd) + @(Get-ContentValues $content 'subjects' $sourceStart $sourceEnd) + @(Get-ContentValues $content 'actions' $sourceStart $sourceEnd)
        $tagMatches = @($wantedTags | Where-Object { $takeTags -contains $_ } | Select-Object -Unique).Count
        $contentScore = [double]$tagMatches * 1.5
        [pscustomobject]@{
            take = $take
            score = $preferredBonus + $confidenceBonus + $contentScore - $delta
            delta_seconds = $delta
            content_matches = $tagMatches
        }
    }
    $best = $candidates | Sort-Object score -Descending | Select-Object -First 1
    if ($null -eq $best -or $best.score -lt -5) {
        $plans.Add([ordered]@{
            id = $beat.id
            status = 'unresolved'
            start_frame = [math]::Round([double]$beat.start_seconds * $Fps)
            end_frame = [math]::Round([double]$beat.end_seconds * $Fps)
            reason = 'No sufficiently confident audio-synchronized take was found.'
            requested = $beat
        })
        continue
    }
    $plans.Add([ordered]@{
        id = $beat.id
        status = 'planned'
        start_frame = [math]::Round([double]$beat.start_seconds * $Fps)
        end_frame = [math]::Round([double]$beat.end_seconds * $Fps)
        source_in_seconds = [math]::Max(0, [double]$beat.start_seconds - [double]$best.take.master_start_seconds)
        source_out_seconds = [math]::Max(0, [double]$beat.end_seconds - [double]$best.take.master_start_seconds)
        file = $best.take.file
        take_name = $best.take.name
        master_start_seconds = $best.take.master_start_seconds
        offset_seconds = $best.take.offset_seconds
        take_fps = $best.take.take_fps
        sync_score = $best.take.correlation
        confidence = $best.take.confidence
        selection_score = [math]::Round($best.score, 4)
        content_matches = $best.content_matches
        requested = $beat
    })
}

$result = [ordered]@{
    status = 'ok'
    master_audio = $manifestData.master_audio
    fps = $Fps
    scenario = (Resolve-Path -LiteralPath $Scenario).Path
    generated_at_utc = [DateTime]::UtcNow.ToString('o')
    summary = [ordered]@{
        total_beats = $plans.Count
        planned = @($plans | Where-Object status -eq 'planned').Count
        unresolved = @($plans | Where-Object status -eq 'unresolved').Count
    }
    beats = $plans
}
$parent = Split-Path -Parent $OutputJson
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$result | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $OutputJson -Encoding UTF8
Get-Content -Raw -LiteralPath $OutputJson
