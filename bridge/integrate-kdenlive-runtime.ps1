param(
    [Parameter(Mandatory=$true)][string]$SourceRoot
)

$ErrorActionPreference = 'Stop'
$nl = [Environment]::NewLine
$sourceRoot = (Resolve-Path -LiteralPath $SourceRoot).Path
$repoRoot = Split-Path -Parent $PSScriptRoot
$liveDir = Join-Path $sourceRoot 'src\live_control'
New-Item -ItemType Directory -Force -Path $liveDir | Out-Null

Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\live_control_server.cpp') -Destination $liveDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\live_control_server.h') -Destination $liveDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\kdenlive_host_backend.cpp') -Destination $liveDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\kdenlive_host_backend.h') -Destination $liveDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\kdenlive_host_bridge.cpp') -Destination $liveDir -Force
Copy-Item -LiteralPath (Join-Path $repoRoot 'plugin\kdenlive_host_bridge.h') -Destination $liveDir -Force

$cmake = Join-Path $sourceRoot 'src\CMakeLists.txt'
$cmakeText = Get-Content -Raw -LiteralPath $cmake
if ($cmakeText -notmatch 'live_control/live_control_server\.cpp') {
    $cmakeText = $cmakeText -replace '(?m)(    powermanagementinterface\.cpp\r?\n)', ('${1}' + '    live_control/live_control_server.cpp' + $nl + '    live_control/kdenlive_host_backend.cpp' + $nl + '    live_control/kdenlive_host_bridge.cpp' + $nl)
    $cmakeText = $cmakeText -replace '(?m)(    Qt\$\{QT_MAJOR_VERSION\}::NetworkAuth\r?\n)', ('    Qt${QT_MAJOR_VERSION}::Network' + $nl + '${1}')
    Set-Content -LiteralPath $cmake -Value $cmakeText -NoNewline
}

$header = Join-Path $sourceRoot 'src\mainwindow.h'
$headerText = Get-Content -Raw -LiteralPath $header
if ($headerText -notmatch 'class HostBridge;') {
    $headerText = $headerText -replace '(?m)(class ScopeManager;\r?\n)', ('${1}' + $nl + 'namespace KdenliveLiveControl { class HostBridge; }' + $nl)
    $headerText = $headerText -replace '(?m)private:\r?\n    /\*\* @brief Sets up all the actions', ('private:' + $nl + '    std::unique_ptr<KdenliveLiveControl::HostBridge> m_liveBridge;' + $nl + $nl + '    /** @brief Sets up all the actions')
    if ($headerText -notmatch '#include <memory>') {
        $headerText = $headerText -replace '(?m)(#include <mlt\+\+/Mlt\.h>\r?\n)', ('${1}#include <memory>' + $nl)
    }
    Set-Content -LiteralPath $header -Value $headerText -NoNewline
}

$cpp = Join-Path $sourceRoot 'src\mainwindow.cpp'
$cppText = Get-Content -Raw -LiteralPath $cpp
if ($cppText -notmatch 'live_control/kdenlive_host_bridge.h') {
    $cppText = $cppText -replace '(?m)(#include "kddocksetup\.h"\r?\n)', ('${1}#include "live_control/kdenlive_host_bridge.h"' + $nl)
    $bridgeInit = $nl + '    m_liveBridge = std::make_unique<KdenliveLiveControl::HostBridge>(pCore.get(), this);' + $nl + '    QString liveControlError;' + $nl + '    if (!m_liveBridge->start(&liveControlError)) {' + $nl + '        qWarning() << "Live control unavailable:" << liveControlError;' + $nl + '    } else {' + $nl + '        qInfo() << "Live control pipe:" << m_liveBridge->pipeName();' + $nl + '    }' + $nl
    $cppText = $cppText -replace '(?m)(    pCore->buildDocks\(\);\r?\n)', ('${1}' + $bridgeInit)
    $cppText = $cppText -replace '(?m)(    pCore->prepareShutdown\(\);\r?\n)', ('    m_liveBridge.reset();' + $nl + '${1}')
    Set-Content -LiteralPath $cpp -Value $cppText -NoNewline
}

Write-Output "Integrated live-control adapter into $sourceRoot"
