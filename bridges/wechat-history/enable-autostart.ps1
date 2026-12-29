param([string]$BridgeDirectory = $PSScriptRoot, [switch]$NoDesktopShortcut)
$ErrorActionPreference = 'Stop'
$bridgeDirectoryPath = (Resolve-Path -LiteralPath $BridgeDirectory).Path
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
$viewerProject = if ($env:WECHAT_VIEWER_PROJECT) { [IO.Path]::GetFullPath($env:WECHAT_VIEWER_PROJECT) } else { Join-Path $env:USERPROFILE 'Desktop\git-clone\wechat-viewer' }
foreach ($requiredFile in @((Join-Path $bridgeDirectoryPath 'start.ps1'), (Join-Path $bridgeDirectoryPath 'bridge.cjs'), (Join-Path $bridgeState 'archive.db'), (Join-Path $bridgeState 'token.secret'))) {
    if (-not (Test-Path -LiteralPath $requiredFile -PathType Leaf)) { throw 'Prepare and start the bridge once before enabling logon startup.' }
}
$nodePath = (Get-Command node -ErrorAction Stop).Source
$powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$launcher = Join-Path $PSScriptRoot 'autostart.ps1'
$configFile = Join-Path $bridgeState 'autostart.local.json'
$arguments = '-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $launcher + '" -ConfigFile "' + $configFile + '"'
$startupDirectory = [Environment]::GetFolderPath('Startup')
$desktopDirectory = [Environment]::GetFolderPath('Desktop')
$startupShortcut = Join-Path $startupDirectory 'WeChatHistoryBridge.lnk'
$desktopShortcut = Join-Path $desktopDirectory 'Start WeChat History Bridge.lnk'
$shell = New-Object -ComObject WScript.Shell
$targets = @($startupShortcut)
if (-not $NoDesktopShortcut) { $targets += $desktopShortcut }
foreach ($target in $targets) {
    if (Test-Path -LiteralPath $target) {
        $previous = $shell.CreateShortcut($target)
        if (-not $previous.Arguments.Contains($configFile)) { throw 'A different shortcut already uses the intended name.' }
    }
}
$config = @{ version = 1; bridgeDirectory = $bridgeDirectoryPath; stateDirectory = $bridgeState; viewerProject = $viewerProject; nodePath = $nodePath; startupShortcut = $startupShortcut; desktopShortcut = $desktopShortcut }
[IO.File]::WriteAllText($configFile, ($config | ConvertTo-Json -Depth 3), [Text.UTF8Encoding]::new($false))
foreach ($target in $targets) {
    $shortcut = $shell.CreateShortcut($target)
    $shortcut.TargetPath = $powerShellPath
    $shortcut.Arguments = $arguments
    $shortcut.WorkingDirectory = $bridgeDirectoryPath
    $shortcut.Description = 'Start the local WeChat history query bridge'
    $shortcut.WindowStyle = 7
    $shortcut.IconLocation = $nodePath + ',0'
    $shortcut.Save()
}
Write-Output 'Enabled hidden startup for the current Windows user at logon.'
if (-not $NoDesktopShortcut) { Write-Output 'Created desktop shortcut: Start WeChat History Bridge' }
Write-Output 'No password, token, or database was copied into the shortcuts.'
