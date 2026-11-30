[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)] [string]$PipeName,
    [Parameter(Mandatory = $true)] [string]$Token,
    [Parameter(Mandatory = $true)] [string]$RequestJson,
    [int]$TimeoutMilliseconds = 3000
)

$ErrorActionPreference = 'Stop'
$pipe = [System.IO.Pipes.NamedPipeClientStream]::new('.', $PipeName, [System.IO.Pipes.PipeDirection]::InOut)
try {
    $pipe.Connect($TimeoutMilliseconds)
    $writer = [System.IO.StreamWriter]::new($pipe)
    $writer.AutoFlush = $true
    $reader = [System.IO.StreamReader]::new($pipe)
    $request = $RequestJson | ConvertFrom-Json
    $request | Add-Member -NotePropertyName token -NotePropertyValue $Token -Force
    $writer.WriteLine(($request | ConvertTo-Json -Compress -Depth 20))
    $response = $reader.ReadLine()
    if (-not $response) { throw 'Live plugin returned no response.' }
    Write-Output $response
}
finally {
    if ($pipe) { $pipe.Dispose() }
}
