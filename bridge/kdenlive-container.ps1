[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Project,
    [Parameter(Mandatory = $true)][string]$Kdenlive,
    [string]$ContainerRoot = (Join-Path (Split-Path -Parent $PSScriptRoot) 'container'),
    [ValidateSet('Auto', 'InMemory', 'Fallback')][string]$Mode = 'Auto'
)

$ErrorActionPreference = 'Stop'

function Resolve-ExistingFile([string]$Path, [string]$Label) {
    $resolved = [IO.Path]::GetFullPath($Path)
    if (-not [IO.File]::Exists($resolved)) { throw "$Label does not exist: $resolved" }
    return $resolved
}

function Resolve-ContainedPath([string]$Root, [string]$RelativePath, [string]$Label) {
    $rootPath = [IO.Path]::GetFullPath($Root).TrimEnd([IO.Path]::DirectorySeparatorChar) + [IO.Path]::DirectorySeparatorChar
    $candidate = [IO.Path]::GetFullPath((Join-Path $Root $RelativePath))
    if (-not $candidate.StartsWith($rootPath, [StringComparison]::OrdinalIgnoreCase)) {
        throw "$Label escapes the container root: $RelativePath"
    }
    return $candidate
}

function Get-InstalledVersion([string]$Executable) {
    $version = (Get-Item -LiteralPath $Executable).VersionInfo.ProductVersion
    if (-not [string]::IsNullOrWhiteSpace($version)) {
        return ($version -replace '[^0-9.]', '').Trim('.')
    }

    # The official Windows package currently leaves PE version metadata empty.
    # --version is a read-only process invocation and returns without opening
    # the project, so it is the safe fallback for version selection.
    $stdout = [IO.Path]::GetTempFileName()
    $stderr = [IO.Path]::GetTempFileName()
    try {
        $process = Start-Process -FilePath $Executable -ArgumentList '--version' -RedirectStandardOutput $stdout -RedirectStandardError $stderr -WindowStyle Hidden -PassThru
        if (-not $process.WaitForExit(10000)) {
            Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
            throw "Kdenlive --version timed out"
        }
        $text = ((Get-Content -LiteralPath $stdout -Raw) + "`n" + (Get-Content -LiteralPath $stderr -Raw))
        $match = [Regex]::Match($text, '(?im)\bkdenlive\s+([0-9]+(?:\.[0-9]+)+)')
        if (-not $match.Success) { throw "Could not determine Kdenlive version from --version output" }
        return $match.Groups[1].Value
    } finally {
        Remove-Item -LiteralPath $stdout, $stderr -Force -ErrorAction SilentlyContinue
    }
}

function Test-ManifestRuntime([object]$Manifest, [string]$ManifestRoot, [string]$InstalledVersion, [string]$InstalledExe) {
    if (-not $Manifest.enabled -or [string]$Manifest.version -ne $InstalledVersion) { return $false }
    if ([string]::IsNullOrWhiteSpace([string]$Manifest.runtime_executable)) { return $false }
    $runtimeExe = Resolve-ContainedPath $ManifestRoot ([string]$Manifest.runtime_executable) 'Runtime executable'
    if (-not [IO.File]::Exists($runtimeExe)) { return $false }
    if (-not [string]::IsNullOrWhiteSpace([string]$Manifest.base_sha256)) {
        $actual = (Get-FileHash -LiteralPath $InstalledExe -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne ([string]$Manifest.base_sha256).ToLowerInvariant()) { return $false }
    }
    return $true
}

$projectPath = Resolve-ExistingFile $Project 'Project'
$kdenlivePath = Resolve-ExistingFile $Kdenlive 'Kdenlive executable'
if ([IO.Path]::GetExtension($projectPath).ToLowerInvariant() -ne '.kdenlive') { throw "Project must be a .kdenlive file: $projectPath" }

$installedVersion = Get-InstalledVersion $kdenlivePath
$root = [IO.Path]::GetFullPath($ContainerRoot)
$manifestPath = Join-Path $root (Join-Path (Join-Path 'versions' $installedVersion) 'manifest.json')
$selectedRuntime = $null
$selectionReason = 'no_version_manifest'

if ($Mode -ne 'Fallback' -and [IO.File]::Exists($manifestPath)) {
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $manifestRoot = Split-Path -Parent $manifestPath
    if (Test-ManifestRuntime $manifest $manifestRoot $installedVersion $kdenlivePath) {
        $selectedRuntime = Resolve-ContainedPath $manifestRoot ([string]$manifest.runtime_executable) 'Runtime executable'
        $selectionReason = 'validated_versioned_runtime'
    } else {
        $selectionReason = 'runtime_missing_or_validation_failed'
        if ($Mode -eq 'InMemory') { throw "No validated in-memory runtime is available for Kdenlive $installedVersion" }
    }
} elseif ($Mode -eq 'InMemory') {
    throw "No version manifest is available for Kdenlive $installedVersion"
}

if ($selectedRuntime) {
    Start-Process -FilePath $selectedRuntime -WorkingDirectory (Split-Path -Parent $selectedRuntime) -ArgumentList @($projectPath) | Out-Null
    Write-Output "container_mode=in_memory"
    Write-Output "runtime=$selectedRuntime"
    Write-Output "opened=$projectPath"
    exit 0
}

# Stock Kdenlive is never modified. The existing launcher remains the safe
# single-instance, file-backed fallback.
$fallback = Join-Path $PSScriptRoot 'open-kdenlive-project.ps1'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $fallback -Project $projectPath -Kdenlive $kdenlivePath
if ($LASTEXITCODE -ne 0) { throw "Stock Kdenlive fallback failed for version $installedVersion" }
Write-Output "container_mode=fallback"
Write-Output "selection=$selectionReason"
