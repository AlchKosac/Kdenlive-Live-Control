[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$Manifest,
    [Parameter(Mandatory = $true)] [string]$Annotations,
    [Parameter(Mandatory = $true)] [string]$OutputJson
)

$ErrorActionPreference = 'Stop'
$manifestData = Get-Content -Raw -LiteralPath $Manifest | ConvertFrom-Json
$annotationData = Get-Content -Raw -LiteralPath $Annotations | ConvertFrom-Json

function Get-AnnotationItems($value) {
    if ($null -eq $value) { return @() }
    if ($value.PSObject.Properties.Name -contains 'takes') { return @($value.takes) }
    return @($value)
}
function Get-Values($object, [string]$name) {
    if ($null -eq $object -or -not ($object.PSObject.Properties.Name -contains $name)) { return @() }
    return @($object.$name | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ })
}
function Merge-Values([object[]]$left, [object[]]$right) {
    $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $merged = [System.Collections.Generic.List[string]]::new()
    foreach ($value in @($left) + @($right)) {
        $text = ([string]$value).Trim()
        if ($text -and $seen.Add($text)) { $merged.Add($text) }
    }
    return @($merged)
}
function Get-AnnotationValues($annotation, [string]$name) {
    $values = [System.Collections.Generic.List[string]]::new()
    foreach ($value in (Get-Values $annotation.content $name)) { $values.Add($value) }
    foreach ($frame in @($annotation.keyframes)) {
        foreach ($value in (Get-Values $frame.content $name)) { $values.Add($value) }
    }
    return @($values)
}

$index = @{}
foreach ($item in (Get-AnnotationItems $annotationData)) {
    foreach ($key in @($item.file, $item.path, $item.name)) {
        if ($key) { $index[([string]$key).Trim().ToLowerInvariant()] = $item }
    }
}
$updated = 0
$unmatched = [System.Collections.Generic.List[string]]::new()
foreach ($take in @($manifestData.takes)) {
    $annotation = $null
    foreach ($key in @($take.file, $take.name)) {
        if ($key -and $index.ContainsKey(([string]$key).Trim().ToLowerInvariant())) {
            $annotation = $index[([string]$key).Trim().ToLowerInvariant()]
            break
        }
    }
    if ($null -eq $annotation) { $unmatched.Add([string]$take.name); continue }
    $existing = $take.content
    $mergedContent = [ordered]@{
        tags = Merge-Values (Get-Values $existing 'tags') (Get-AnnotationValues $annotation 'tags')
        subjects = Merge-Values (Get-Values $existing 'subjects') (Get-AnnotationValues $annotation 'subjects')
        actions = Merge-Values (Get-Values $existing 'actions') (Get-AnnotationValues $annotation 'actions')
        keyframes = @($existing.keyframes) + @($annotation.keyframes)
    }
    $take | Add-Member -MemberType NoteProperty -Name content -Value $mergedContent -Force
    if ($annotation.confidence) {
        $take | Add-Member -MemberType NoteProperty -Name content_confidence -Value ([string]$annotation.confidence) -Force
    }
    if ($annotation.notes) {
        $take | Add-Member -MemberType NoteProperty -Name content_notes -Value ([string]$annotation.notes) -Force
    }
    $updated++
}
$summary = [ordered]@{
    source = (Resolve-Path -LiteralPath $Annotations).Path
    updated_takes = $updated
    unmatched_takes = @($unmatched)
    generated_at_utc = [DateTime]::UtcNow.ToString('o')
}
$manifestData | Add-Member -MemberType NoteProperty -Name content_annotation_summary -Value $summary -Force
$parent = Split-Path -Parent $OutputJson
if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$manifestData | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $OutputJson -Encoding UTF8
Get-Content -Raw -LiteralPath $OutputJson
