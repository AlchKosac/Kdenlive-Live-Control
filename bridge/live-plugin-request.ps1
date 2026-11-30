[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$PipeName,
    [Parameter(Mandatory = $true)] [string]$Token,
    [Parameter(Mandatory = $true)] [string]$RequestJson,
    [int]$TimeoutMilliseconds = 3000
)

$ErrorActionPreference = 'Stop'
$pipe = New-Object -TypeName System.IO.Pipes.NamedPipeClientStream -ArgumentList '.', $PipeName, ([System.IO.Pipes.PipeDirection]::InOut), ([System.IO.Pipes.PipeOptions]::Asynchronous)
try {
    $pipe.Connect($TimeoutMilliseconds)
    $writer = New-Object -TypeName System.IO.StreamWriter -ArgumentList $pipe
    $writer.AutoFlush = $true
    $reader = New-Object -TypeName System.IO.StreamReader -ArgumentList $pipe
    $request = $RequestJson | ConvertFrom-Json
    $request.token = $Token
    $writer.WriteLine(($request | ConvertTo-Json -Compress -Depth 20))
    $response = $reader.ReadLine()
    if (-not $response) { throw 'Live plugin returned no response.' }
    Write-Output $response
}
finally {
    if ($pipe) { $pipe.Dispose() }
}
