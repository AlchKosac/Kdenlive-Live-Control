[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$MasterAudio,
    [Parameter(Mandatory = $true)] [string]$TakesFolder,
    [Parameter(Mandatory = $true)] [string]$Scenario,
    [Parameter(Mandatory = $true)] [string]$OutputDirectory,
    [int]$Fps = 24,
    [double]$WindowSeconds = 4,
    [double]$SearchStepSeconds = 0.10,
    [switch]$Recurse,
    [switch]$IncludeScenes,
    [double]$SceneThreshold = 0.35,
    [string]$Annotations = '',
    [switch]$ExtractKeyframes,
    [switch]$IncludeVisualLipsync,
    [double]$VisualSampleSeconds = 0.10,
    [double]$KeyframeIntervalSeconds = 2,
    [int]$KeyframeWidth = 384,
    [string]$SemanticLabels = '',
    [string]$SemanticModel = 'openai/clip-vit-base-patch32',
    [string]$SemanticCache = 'D:\ai-toolkit\models\huggingface',
    [switch]$NormalizeMasterAudio,
    [double]$IntegratedLoudness = -16.0,
    [double]$TruePeak = -1.5,
    [double]$LoudnessRange = 11.0,
    [switch]$TranscribeMaster,
    [string]$Python = '.lipsync-venv\Scripts\python.exe',
    [string]$Model = 'tiny',
    [string]$Language = 'cs',
    [string]$ModelCache = 'D:\ai-toolkit\models\huggingface'
)

$ErrorActionPreference = 'Stop'
$output = [IO.Path]::GetFullPath($OutputDirectory)
New-Item -ItemType Directory -Force -Path $output | Out-Null
$manifest = Join-Path $output 'lipsync-manifest.json'
$transcript = Join-Path $output 'transcript.json'
$plan = Join-Path $output 'edit-plan.json'
$analyzer = Join-Path $PSScriptRoot 'analyze-take-folder.ps1'
$planner = Join-Path $PSScriptRoot 'plan-edit-from-scenario.ps1'
$annotationMerger = Join-Path $PSScriptRoot 'apply-content-annotations.ps1'
$keyframeExtractor = Join-Path $PSScriptRoot 'extract-keyframes.ps1'
$audioNormalizer = Join-Path $PSScriptRoot 'normalize-audio-media.ps1'
$visualLipsync = Join-Path $PSScriptRoot 'analyze-visual-lipsync.py'
$semanticAnalyzer = Join-Path $PSScriptRoot 'analyze-keyframes-semantics.py'

$analysisMaster = $MasterAudio
$pythonPath = if ([IO.Path]::IsPathRooted($Python)) { $Python } else { Join-Path (Get-Location) $Python }
$normalizationStatus = 'skipped'
$normalizedMaster = $null
if ($NormalizeMasterAudio) {
    $normalizedMaster = Join-Path $output ('master-normalized' + [IO.Path]::GetExtension($MasterAudio))
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $audioNormalizer -InputMedia $MasterAudio -OutputMedia $normalizedMaster `
        -IntegratedLoudness $IntegratedLoudness -TruePeak $TruePeak -LoudnessRange $LoudnessRange | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Master-audio normalization failed.' }
    $analysisMaster = $normalizedMaster
    $normalizationStatus = 'ok'
}

$analyzeArgs = @('-MasterAudio', $analysisMaster, '-TakesFolder', $TakesFolder, '-OutputJson', $manifest,
    '-WindowSeconds', $WindowSeconds, '-SearchStepSeconds', $SearchStepSeconds, '-SceneThreshold', $SceneThreshold)
if ($Recurse) { $analyzeArgs += '-Recurse' }
if ($IncludeScenes) { $analyzeArgs += '-IncludeScenes' }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $analyzer @analyzeArgs | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Take-folder analysis failed.' }

$visualStatus = 'skipped'
$visualManifests = [System.Collections.Generic.List[string]]::new()
if ($IncludeVisualLipsync) {
    if (-not (Test-Path -LiteralPath $pythonPath)) { throw "Python environment not found: $pythonPath" }
    $visualRoot = Join-Path $output 'visual-lipsync'
    $mediaExtensions = @('.mp4', '.mov', '.mkv', '.webm')
    $takeFiles = Get-ChildItem -LiteralPath $TakesFolder -File -Recurse:$Recurse |
        Where-Object { $mediaExtensions -contains $_.Extension.ToLowerInvariant() }
    $manifestData = Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json
    foreach ($file in $takeFiles) {
        $visualManifest = Join-Path $visualRoot ($file.BaseName + '.visual-lipsync.json')
        & $pythonPath $visualLipsync --video $file.FullName --output $visualManifest --sample-seconds $VisualSampleSeconds | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Visual lipsync analysis failed: $($file.FullName)" }
        $visualManifests.Add($visualManifest)
        $visualData = Get-Content -Raw -LiteralPath $visualManifest | ConvertFrom-Json
        $take = @($manifestData.takes | Where-Object { $_.file -eq $file.FullName }) | Select-Object -First 1
        if ($take) { $take | Add-Member -NotePropertyName visual_lipsync -NotePropertyValue $visualData -Force }
    }
    $manifestData | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $manifest -Encoding UTF8
    $visualStatus = 'ok'
}

$annotationsStatus = 'skipped'
if ($Annotations) {
    $enrichedManifest = Join-Path $output 'lipsync-manifest-content.json'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $annotationMerger -Manifest $manifest -Annotations $Annotations -OutputJson $enrichedManifest | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Content annotation merge failed.' }
    $manifest = $enrichedManifest
    $annotationsStatus = 'ok'
}

$keyframeStatus = 'skipped'
$keyframeManifests = [System.Collections.Generic.List[string]]::new()
if ($ExtractKeyframes) {
    $keyframeRoot = Join-Path $output 'keyframes'
    $mediaExtensions = @('.mp4', '.mov', '.mkv', '.webm')
    $takeFiles = Get-ChildItem -LiteralPath $TakesFolder -File -Recurse:$Recurse |
        Where-Object { $mediaExtensions -contains $_.Extension.ToLowerInvariant() }
    foreach ($file in $takeFiles) {
        $frameDirectory = Join-Path $keyframeRoot $file.BaseName
        $frameManifest = Join-Path $keyframeRoot ($file.BaseName + '.keyframes.json')
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $keyframeExtractor -Video $file.FullName `
            -OutputDirectory $frameDirectory -IntervalSeconds $KeyframeIntervalSeconds -Width $KeyframeWidth `
            -OutputJson $frameManifest | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Keyframe extraction failed: $($file.FullName)" }
        $keyframeManifests.Add($frameManifest)
    }
    $keyframeStatus = 'ok'
}

$semanticStatus = 'skipped'
$semanticManifests = [System.Collections.Generic.List[string]]::new()
if ($SemanticLabels) {
    if (-not $ExtractKeyframes) { throw 'SemanticLabels requires ExtractKeyframes.' }
    if (-not (Test-Path -LiteralPath $pythonPath)) { throw "Python environment not found: $pythonPath" }
    $semanticRoot = Join-Path $output 'semantic'
    $manifestData = Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json
    foreach ($frameManifest in $keyframeManifests) {
        $frameData = Get-Content -Raw -LiteralPath $frameManifest | ConvertFrom-Json
        $frameDirectory = if (@($frameData.keyframes).Count -gt 0) {
            Split-Path -Parent $frameData.keyframes[0].file
        } else {
            Split-Path -Parent $frameManifest
        }
        $semanticManifest = Join-Path $semanticRoot (([IO.Path]::GetFileNameWithoutExtension($frameManifest)) + '.semantic.json')
        & $pythonPath $semanticAnalyzer --frames-directory $frameDirectory --labels $SemanticLabels --output $semanticManifest --model $SemanticModel --cache-dir $SemanticCache --local-only | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Semantic keyframe analysis failed: $frameManifest" }
        $semanticManifests.Add($semanticManifest)
        $semanticData = Get-Content -Raw -LiteralPath $semanticManifest | ConvertFrom-Json
        $take = @($manifestData.takes | Where-Object { $_.file -eq $frameData.video }) | Select-Object -First 1
        if ($take -and $semanticData.status -eq 'ok') {
            $take | Add-Member -NotePropertyName keyframes -NotePropertyValue @($semanticData.keyframes | ForEach-Object {
                [pscustomobject]@{ file = $_.image; time_seconds = 0; content = $_.content }
            }) -Force
        }
    }
    $manifestData | ConvertTo-Json -Depth 14 | Set-Content -LiteralPath $manifest -Encoding UTF8
    $semanticStatus = 'ok'
}

$transcriptStatus = 'skipped'
if ($TranscribeMaster) {
    if (-not (Test-Path -LiteralPath $pythonPath)) { throw "Python environment not found: $pythonPath" }
    $transcribeScript = Join-Path $PSScriptRoot 'transcribe-master-audio.py'
    & $pythonPath $transcribeScript $analysisMaster '--output-json' $transcript `
        '--model' $Model '--language' $Language '--device' 'cpu' '--compute-type' 'int8' '--cache-dir' $ModelCache | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Master-audio transcription failed.' }
    $transcriptStatus = 'ok'
}

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $planner -Manifest $manifest -Scenario $Scenario -OutputJson $plan -Fps $Fps | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Scenario planning failed.' }

$manifestData = Get-Content -Raw -LiteralPath $manifest | ConvertFrom-Json
$planData = Get-Content -Raw -LiteralPath $plan | ConvertFrom-Json
[pscustomobject]@{
    status = 'ok'
    output_directory = $output
    manifest = $manifest
    transcript = if ($TranscribeMaster) { $transcript } else { $null }
    transcript_status = $transcriptStatus
    normalized_master = $normalizedMaster
    normalization_status = $normalizationStatus
    annotations = if ($Annotations) { $manifest } else { $null }
    annotations_status = $annotationsStatus
    keyframes = @($keyframeManifests)
    keyframes_status = $keyframeStatus
    visual_lipsync = @($visualManifests)
    visual_lipsync_status = $visualStatus
    semantic = @($semanticManifests)
    semantic_status = $semanticStatus
    plan = $plan
    summary = $planData.summary
    takes = $manifestData.summary
} | ConvertTo-Json -Depth 8
