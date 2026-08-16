[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [ValidateSet("interactive", "status", "study", "review", "reading", "tracks", "lookup", "help")]
    [string]$Command = "interactive",

    [Parameter(Position = 1)]
    [string]$Track,

    [Parameter(Position = 2)]
    [ValidateRange(1, 50)]
    [int]$Count = 5,

    [string]$DataPath
)

$ErrorActionPreference = "Stop"
$modulePath = Join-Path $PSScriptRoot "src\WorkNote.psm1"
Import-Module $modulePath -Force

try {
    Start-WorkNote -Command $Command -Track $Track -Count $Count -DataPath $DataPath
}
catch {
    Write-Host "workspace: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
