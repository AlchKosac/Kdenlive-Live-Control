[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$MasterAudio,

    [Parameter(Mandatory = $true)]
    [string]$TakesFolder,

    [Parameter(Mandatory = $true)]
    [string]$OutputJson,

    [double]$WindowSeconds = 4,
    [double]$SearchStepSeconds = 0.10,
    [switch]$Recurse,
    [switch]$IncludeScenes,
    [double]$SceneThreshold = 0.35
)

$ErrorActionPreference = 'Stop'
$master = (Resolve-Path -LiteralPath $MasterAudio).Path
$folder = (Resolve-Path -LiteralPath $TakesFolder).Path
$matcher = Join-Path $PSScriptRoot 'match-master-audio.ps1'
$sceneDetector = Join-Path $PSScriptRoot 'detect-video-scenes.ps1'
$extensions = @('.mp4', '.mov', '.mkv', '.webm', '.wav', '.mp3', '.m4a')
$files = Get-ChildItem -LiteralPath $folder -File -Recurse:$Recurse |
    Where-Object { $extensions -contains $_.Extension.ToLowerInvariant() -and $_.FullName -ne $master }

$items = [System.Collections.Generic.List[object]]::new()
foreach ($file in $files) {
    try {
        $sceneData = $null
        if ($IncludeScenes) {
            $sceneRaw = & $sceneDetector -Video $file.FullName -Threshold $SceneThreshold
            if ($LASTEXITCODE -ne 0) { throw "Scene detector returned exit code $LASTEXITCODE." }
            $sceneData = ($sceneRaw -join [Environment]::NewLine) | ConvertFrom-Json
        }
        $raw = & $matcher -MasterAudio $master -TakeVideo $file.FullName `
            -WindowSeconds $WindowSeconds -SearchStepSeconds $SearchStepSeconds
        if ($LASTEXITCODE -ne 0) { throw "Audio matcher returned exit code $LASTEXITCODE." }
        $match = ($raw -join [Environment]::NewLine) | ConvertFrom-Json
        $matchStatus = if ($match.confidence -eq 'low') { 'low_confidence' } else { 'matched' }
        $items.Add([ordered]@{
            file = $file.FullName
            name = $file.Name
            status = $matchStatus
            master_start_seconds = $match.master_start_seconds
            offset_seconds = $match.offset_seconds
            offset_frames_at_24fps = $match.offset_frames_at_24fps
            take_fps = $match.take_fps
            correlation = $match.correlation
            confidence = $match.confidence
            method = $match.method
            scenes = if ($sceneData) { $sceneData.scenes } else { @() }
            scene_cut_count = if ($sceneData) { $sceneData.cut_count } else { $null }
        })
    }
    catch {
        $items.Add([ordered]@{
            file = $file.FullName
            name = $file.Name
            status = 'unusable_audio'
            error = $_.Exception.Message
            scenes = @()
            scene_cut_count = $null
        })
    }
}

$ordered = @($items | Sort-Object @{Expression = { if ($_.status -eq 'matched') { 0 } else { 1 } }}, @{Expression = 'correlation'; Descending = $true})
$result = [ordered]@{
    master_audio = $master
    takes_folder = $folder
    generated_at_utc = [DateTime]::UtcNow.ToString('o')
    settings = [ordered]@{
        window_seconds = $WindowSeconds
        search_step_seconds = $SearchStepSeconds
        recursive = [bool]$Recurse
        include_scenes = [bool]$IncludeScenes
        scene_threshold = $SceneThreshold
    }
    summary = [ordered]@{
        total = $ordered.Count
        matched = @($ordered | Where-Object { $_.status -eq 'matched' }).Count
        low_confidence = @($ordered | Where-Object { $_.status -eq 'low_confidence' }).Count
        unusable_audio = @($ordered | Where-Object status -eq 'unusable_audio').Count
    }
    takes = $ordered
}

$parent = Split-Path -Parent $OutputJson
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $OutputJson -Encoding UTF8
Get-Content -Raw -LiteralPath $OutputJson
