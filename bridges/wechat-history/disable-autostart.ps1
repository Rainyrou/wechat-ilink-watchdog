param([switch]$RemoveDesktopShortcut)
$ErrorActionPreference = 'Stop'
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
$configFile = Join-Path $bridgeState 'autostart.local.json'
$startupDirectory = [Environment]::GetFolderPath('Startup')
$targets = @((Join-Path $startupDirectory 'WeChatHistoryBridge.lnk'))
if ($RemoveDesktopShortcut) { $targets += (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Start WeChat History Bridge.lnk') }
$shell = New-Object -ComObject WScript.Shell
foreach ($target in $targets) {
    if (-not (Test-Path -LiteralPath $target)) { continue }
    $shortcut = $shell.CreateShortcut($target)
    if (-not $shortcut.Arguments.Contains($configFile)) { throw 'Refusing to remove a shortcut belonging to a different configuration.' }
    Remove-Item -LiteralPath $target
}
Write-Output 'Disabled logon startup. The current bridge process was left running.'
Write-Output 'Use stop.ps1 from the running bridge directory to stop it now.'
