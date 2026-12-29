$ErrorActionPreference = 'Stop'
$bridgeState = if ($env:WECHAT_MUSE_STATE_DIR) { [IO.Path]::GetFullPath($env:WECHAT_MUSE_STATE_DIR) } else { Join-Path $env:LOCALAPPDATA 'WeChatMuseBridge' }
$viewerProject = if ($env:WECHAT_VIEWER_PROJECT) { [IO.Path]::GetFullPath($env:WECHAT_VIEWER_PROJECT) } else { Join-Path $env:USERPROFILE 'Desktop\git-clone\wechat-viewer' }
$repositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$protectedPaths = @([IO.Path]::GetPathRoot($bridgeState), $env:USERPROFILE, $env:LOCALAPPDATA, $repositoryRoot, $PSScriptRoot, $viewerProject)
foreach ($protectedPath in $protectedPaths) {
    if ($protectedPath -and $bridgeState.TrimEnd('\').Equals($protectedPath.TrimEnd('\'), [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Choose a dedicated bridge state directory.'
    }
}
foreach ($sourcePath in @($repositoryRoot, $viewerProject)) {
    if ($bridgeState.StartsWith($sourcePath.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Keep runtime state outside the source and viewer project directories.'
    }
}
if (-not (Test-Path -LiteralPath $bridgeState)) { New-Item -ItemType Directory -Path $bridgeState | Out-Null }
$stateInfo = Get-Item -LiteralPath $bridgeState
if (-not $stateInfo.PSIsContainer -or ($stateInfo.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'The state directory must be a normal directory.' }
$currentAccount = [Security.Principal.WindowsIdentity]::GetCurrent().Name
& icacls.exe $bridgeState /inheritance:r /grant:r ($currentAccount + ':(OI)(CI)F') 'SYSTEM:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not set private state-directory permissions.' }
Write-Output 'Private bridge state directory initialized. No credentials were printed.'
