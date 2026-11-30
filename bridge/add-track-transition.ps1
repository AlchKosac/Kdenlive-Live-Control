[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$Project,

    [Parameter(Mandatory = $true)]
    [string]$Service,

    [int]$ATrack = 1,
    [int]$BTrack = 2,
    [int]$InFrame = 0,
    [int]$OutFrame = -1,

    [string[]]$Property = @(),
    [string]$OutputProject,
    [switch]$InPlace
)

$ErrorActionPreference = 'Stop'
$resolved = (Resolve-Path -LiteralPath $Project).Path

$xml = New-Object System.Xml.XmlDocument
$xml.PreserveWhitespace = $true
$xml.Load($resolved)

$profile = $xml.SelectSingleNode('/mlt/profile')
if ($null -eq $profile) { throw "Project has no MLT profile: $resolved" }
$fpsText = [string]$profile.frame_rate_num
$fpsDenText = [string]$profile.frame_rate_den
if ([string]::IsNullOrWhiteSpace($fpsText) -or [string]::IsNullOrWhiteSpace($fpsDenText)) {
    throw "Project profile has no frame rate: $resolved"
}
$fps = [double]$fpsText / [double]$fpsDenText
if ($fps -le 0) { throw "Invalid project frame rate: $fpsText/$fpsDenText" }

function ConvertTo-Timecode([int]$frame) {
    $seconds = $frame / $fps
    $hours = [math]::Floor($seconds / 3600)
    $minutes = [math]::Floor(($seconds - ($hours * 3600)) / 60)
    $remaining = $seconds - ($hours * 3600) - ($minutes * 60)
    return ('{0:00}:{1:00}:{2:000.000}' -f $hours, $minutes, $remaining)
}

if ($ATrack -lt 0 -or $BTrack -lt 0) { throw 'Track numbers must be non-negative.' }
if ($InFrame -lt 0) { throw 'InFrame must be non-negative.' }
if ($OutFrame -ge 0 -and $OutFrame -lt $InFrame) { throw 'OutFrame must be >= InFrame.' }

$sequence = $xml.SelectSingleNode("/mlt/tractor[property[@name='kdenlive:sequenceproperties.tracksCount']]")
if ($null -eq $sequence) { throw 'Could not locate the main Kdenlive sequence tractor.' }
$trackCountNode = $sequence.SelectSingleNode("property[@name='kdenlive:sequenceproperties.tracksCount']")
$trackCount = [int]$trackCountNode.InnerText
if ($ATrack -ge $trackCount -or $BTrack -ge $trackCount) {
    throw "Track index out of range. Project has $trackCount sequence tracks."
}

$transition = $xml.CreateElement('transition')
$nextIds = @($xml.SelectNodes('/mlt//transition/@id') | ForEach-Object { if ($_.Value -match '^transition(\d+)$') { [int]$Matches[1] } })
$nextId = if ($nextIds.Count -eq 0) { 0 } else { (($nextIds | Measure-Object -Maximum).Maximum + 1) }
$transition.SetAttribute('id', "transition$nextId")
if ($InFrame -gt 0) { $transition.SetAttribute('in', (ConvertTo-Timecode $InFrame)) }
if ($OutFrame -ge 0) { $transition.SetAttribute('out', (ConvertTo-Timecode $OutFrame)) }

function Add-Property([string]$name, [string]$value) {
    $node = $xml.CreateElement('property')
    $node.SetAttribute('name', $name)
    $node.InnerText = $value
    [void]$transition.AppendChild($node)
}

Add-Property 'a_track' ([string]$ATrack)
Add-Property 'b_track' ([string]$BTrack)
Add-Property 'mlt_service' $Service
Add-Property 'kdenlive_id' $Service
Add-Property 'internal_added' '237'
Add-Property 'always_active' '1'
foreach ($item in $Property) {
    if ($item -notmatch '^([^=]+)=(.*)$') { throw "Property must use name=value syntax: $item" }
    Add-Property $Matches[1] $Matches[2]
}

$firstTransition = $sequence.SelectSingleNode('transition')
if ($null -ne $firstTransition) {
    [void]$sequence.InsertBefore($transition, $firstTransition)
} else {
    [void]$sequence.AppendChild($transition)
}

if ($InPlace) {
    $destination = $resolved
} elseif ($OutputProject) {
    $destination = [System.IO.Path]::GetFullPath($OutputProject)
} else {
    $base = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($resolved), [System.IO.Path]::GetFileNameWithoutExtension($resolved))
    $safeService = ($Service -replace '[^A-Za-z0-9_-]', '_')
    $destination = "$base.transition-$safeService.kdenlive"
}

$xml.Save($destination)
[pscustomobject]@{
    project = $destination
    transition_id = "transition$nextId"
    service = $Service
    a_track = $ATrack
    b_track = $BTrack
    in_frame = $InFrame
    out_frame = $OutFrame
    fps = $fps
}
