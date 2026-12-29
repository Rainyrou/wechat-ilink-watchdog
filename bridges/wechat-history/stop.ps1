$ErrorActionPreference = 'Stop'
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
$runtimeFile = Join-Path $bridgeState 'runtime.json'
if (-not (Test-Path -LiteralPath $runtimeFile)) { Write-Output 'No bridge runtime found.'; return }
$runtimeInfo = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
$bridgeScript = Join-Path $PSScriptRoot 'bridge.cjs'
$bridgeProcess = Get-CimInstance Win32_Process -Filter ('ProcessId=' + [int]$runtimeInfo.pid) -ErrorAction SilentlyContinue
if ($bridgeProcess -and $bridgeProcess.Name -eq 'node.exe' -and $bridgeProcess.CommandLine -and $bridgeProcess.CommandLine.Contains($bridgeScript)) {
    Stop-Process -Id $bridgeProcess.ProcessId
    Write-Output 'Stopped the bridge and its local query backend.'
} else { Write-Output 'The recorded bridge process is no longer running.' }
