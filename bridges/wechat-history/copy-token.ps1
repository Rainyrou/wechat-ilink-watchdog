$ErrorActionPreference = 'Stop'
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
$tokenFile = Join-Path $bridgeState 'token.secret'
$tokenText = (Get-Content -LiteralPath $tokenFile -Raw).Trim()
Set-Clipboard -Value $tokenText
Write-Output 'Token copied. Paste it only into the Muse connector secret field.'
