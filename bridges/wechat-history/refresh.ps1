$ErrorActionPreference = 'Stop'
$powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
& $powerShellPath -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'stop.ps1')
if ($LASTEXITCODE -ne 0) { throw 'Could not stop this bridge.' }
try {
    & (Get-Command node).Source (Join-Path $PSScriptRoot 'prepare.cjs')
    if ($LASTEXITCODE -ne 0) { throw 'Refresh failed. The previous archive remains available. No credential extraction was attempted.' }
} finally {
    & $powerShellPath -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'start.ps1')
}
