$ErrorActionPreference = 'Stop'
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
if (-not (Test-Path -LiteralPath (Join-Path $bridgeState 'archive.db'))) { throw 'Bridge archive is not prepared.' }
$bridgeScript = Join-Path $PSScriptRoot 'bridge.cjs'
$runtimeFile = Join-Path $bridgeState 'runtime.json'
if (Test-Path -LiteralPath $runtimeFile) {
    $runtimeInfo = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
    $existingProcess = Get-CimInstance Win32_Process -Filter ('ProcessId=' + [int]$runtimeInfo.pid) -ErrorAction SilentlyContinue
    if ($existingProcess -and $existingProcess.Name -eq 'node.exe' -and $existingProcess.CommandLine -and $existingProcess.CommandLine.Contains($bridgeScript)) {
        Write-Output ('Already running: ' + $runtimeInfo.localURL)
        return
    }
}
$nodePath = (Get-Command node -ErrorAction Stop).Source
$bridgeProcess = Start-Process -FilePath $nodePath -ArgumentList ('"' + $bridgeScript + '"') -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -RedirectStandardOutput (Join-Path $bridgeState 'service.stdout.log') -RedirectStandardError (Join-Path $bridgeState 'service.stderr.log') -PassThru
Start-Sleep -Seconds 2
if ($bridgeProcess.HasExited) { throw 'Bridge startup failed; check the local service.stderr.log.' }
Write-Output ('Started bridge PID ' + $bridgeProcess.Id + '; local URL http://127.0.0.1:18766')
Write-Output 'The Tailscale listener activates automatically after Tailscale login.'
