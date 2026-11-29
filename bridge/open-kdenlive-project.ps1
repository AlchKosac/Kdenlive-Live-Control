param(
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$Kdenlive
)

$ErrorActionPreference = 'Stop'
$projectPath = [IO.Path]::GetFullPath($Project)
if (-not [IO.File]::Exists($projectPath)) { throw "Project does not exist: $projectPath" }
if (-not [IO.File]::Exists($Kdenlive)) { throw "Kdenlive executable does not exist: $Kdenlive" }

# Kdenlive's Windows launcher forwards a project path to the running instance
# through its own IPC. This is the same project-opening action as File > Open,
# but does not synthesize mouse or keyboard input.
Start-Process -FilePath $Kdenlive -ArgumentList @($projectPath) | Out-Null

$stem = [IO.Path]::GetFileNameWithoutExtension($projectPath)
$deadline = [DateTime]::UtcNow.AddSeconds(30)
while ([DateTime]::UtcNow -lt $deadline) {
    $matching = Get-Process -Name kdenlive -ErrorAction SilentlyContinue |
        Where-Object { $_.MainWindowTitle -like "$stem* - Kdenlive" } |
        Select-Object -First 1
    if ($matching) {
        Write-Output ("opened=" + $projectPath)
        exit 0
    }
    Start-Sleep -Milliseconds 250
}
throw "Kdenlive did not show project '$stem' within 30 seconds."
