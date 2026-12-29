param([Parameter(Mandatory = $true)][string]$ConfigFile)
$ErrorActionPreference = 'Stop'
$config = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
$bridgeState = [IO.Path]::GetFullPath($config.stateDirectory)
$startScript = Join-Path ([IO.Path]::GetFullPath($config.bridgeDirectory)) 'start.ps1'
if (-not (Test-Path -LiteralPath $startScript)) { throw 'Configured bridge start script is missing.' }
if (-not (Test-Path -LiteralPath $config.nodePath)) { throw 'Configured Node executable is missing.' }
$env:WECHAT_VIEWER_PROJECT = $config.viewerProject
$env:WECHAT_MUSE_STATE_DIR = $bridgeState
$env:Path = (Split-Path -Parent $config.nodePath) + [IO.Path]::PathSeparator + $env:Path
$powerShellPath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

function Write-StartupEvent([string]$Event, [int]$Attempt) {
    $entry = @{ time = [DateTime]::UtcNow.ToString('o'); event = $Event; attempt = $Attempt } | ConvertTo-Json -Compress
    Add-Content -LiteralPath (Join-Path $bridgeState 'autostart.log') -Value $entry -Encoding UTF8
}
function Test-BridgeReady {
    $response = $null
    try {
        $token = (Get-Content -LiteralPath (Join-Path $bridgeState 'token.secret') -Raw).Trim()
        $request = [Net.HttpWebRequest]::Create('http://127.0.0.1:18766/bridge/status')
        $request.Proxy = $null
        $request.Timeout = 5000
        $request.Headers['Authorization'] = 'Bearer ' + $token
        $response = $request.GetResponse()
        return ([int]$response.StatusCode -eq 200)
    } catch { return $false }
    finally { if ($response) { $response.Close() } }
}

for ($attempt = 1; $attempt -le 5; $attempt++) {
    try {
        if (Test-BridgeReady) {
            Write-StartupEvent 'bridge_ready' $attempt
            Write-Output 'Bridge is ready. Existing credentials were reused.'
            exit 0
        }
        & $powerShellPath -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $startScript | Out-Null
        if ($LASTEXITCODE -eq 0 -and (Test-BridgeReady)) {
            Write-StartupEvent 'bridge_ready' $attempt
            Write-Output 'Bridge is ready. Existing credentials were reused.'
            exit 0
        }
    } catch { Write-StartupEvent 'startup_attempt_failed' $attempt }
    if ($attempt -lt 5) { Start-Sleep -Seconds 5 }
}
Write-StartupEvent 'startup_failed' 5
throw 'Bridge could not start. Check the private startup and service logs.'
