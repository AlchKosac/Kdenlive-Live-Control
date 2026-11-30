param(
    [Parameter(Mandatory=$true)][string]$Project,
    [Parameter(Mandatory=$true)][string]$Kdenlive
)

$ErrorActionPreference = 'Stop'
$projectPath = [IO.Path]::GetFullPath($Project)
if (-not [IO.File]::Exists($projectPath)) { throw "Project does not exist: $projectPath" }
if (-not [IO.File]::Exists($Kdenlive)) { throw "Kdenlive executable does not exist: $Kdenlive" }

$running = Get-Process -Name kdenlive -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } |
    Select-Object -First 1

if ($running) {
    # Kdenlive 26.x can start a second process when a different project is
    # passed on the command line. Reuse the visible instance explicitly by
    # invoking its normal File > Open action through keyboard input.
    $shell = New-Object -ComObject WScript.Shell
    if (-not $shell.AppActivate($running.Id)) { throw "Could not activate the existing Kdenlive window." }
    Start-Sleep -Milliseconds 250
    $shell.SendKeys('^o')
    Start-Sleep -Milliseconds 500
    $shell.SendKeys($projectPath.Replace('%', '%%'))
    $shell.SendKeys('{ENTER}')
}
else {
    Start-Process -FilePath $Kdenlive -ArgumentList @($projectPath) | Out-Null
}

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
