#requires -Version 7.0
<#
.SYNOPSIS
  P6 idempotent 1-click runner (build-protocol).

.DESCRIPTION
  Reads the "service" block of .protocol/protocol.json, then:
    1. pre-flight: loads .env (never overwrites session vars, never prints values),
       applies service.env, checks requiredEnv, checks the port
    2. boots the service (skipped if it already answers a healthy /health)
    3. polls /health until healthy or timeout
    4. runs .protocol/verify.ps1 against the live service (contract-validated)
    5. opens uiUrl unless -NoBrowser
  With no service configured, it just runs verify.ps1.
  -Stop stops a service this script started. -Restart stops, then boots.

.EXAMPLE
  pwsh .protocol/launch.ps1
  pwsh .protocol/launch.ps1 -Stop
#>
[CmdletBinding()]
param(
    [switch]$Restart,
    [switch]$Stop,
    [switch]$NoBrowser
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot   = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$ConfigPath = Join-Path $PSScriptRoot 'protocol.json'
$VerifyPath = Join-Path $PSScriptRoot 'verify.ps1'
$RunDir     = Join-Path $PSScriptRoot 'run'
$EnvFile    = Join-Path $RepoRoot '.env'
$Pwsh       = (Get-Process -Id $PID).Path

if (-not (Test-Path $ConfigPath)) { throw "Missing .protocol/protocol.json. Run new-build.ps1 first." }
$Config  = Get-Content -Raw $ConfigPath | ConvertFrom-Json -AsHashtable
$Service = $Config['service']

if (-not $Service) {
    if ($Stop) { Write-Host 'No service configured; nothing to stop.'; exit 0 }
    Write-Host 'No service configured in .protocol/protocol.json; running verify only.' -ForegroundColor Yellow
    & $Pwsh -NoProfile -File $VerifyPath -SkipLiveCheck
    exit $LASTEXITCODE
}

function Get-Setting([string]$Key, $Default) {
    if ($Service.ContainsKey($Key) -and $null -ne $Service[$Key] -and "$($Service[$Key])" -ne '') { return $Service[$Key] }
    return $Default
}

$Name       = Get-Setting 'name' 'service'
$Port       = [int](Get-Setting 'port' 0)
$BaseUrl    = Get-Setting 'baseUrl' "http://127.0.0.1:$Port"
$HealthUrl  = "$BaseUrl/health"
$UiUrl      = Get-Setting 'uiUrl' ''
$UsePm2     = [bool](Get-Setting 'usePm2' $false)
$TimeoutSec = [int](Get-Setting 'healthTimeoutSec' 30)
$Start      = Get-Setting 'start' @{}
$PidFile    = Join-Path $RunDir "$Name.pid"

function Test-Healthy {
    try {
        $r = Invoke-RestMethod -Uri $HealthUrl -Method Get -TimeoutSec 2
        return ($r.status -eq 'ok')
    } catch { return $false }
}

function Test-PortOpen([int]$P) {
    if ($P -le 0) { return $false }
    $client = [System.Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync('127.0.0.1', $P)
        return ($task.Wait(750) -and $client.Connected)
    } catch { return $false } finally { $client.Dispose() }
}

function Stop-Service {
    if ($UsePm2) {
        pm2 stop $Name 2>&1 | Out-Null
        Write-Host "Stopped $Name (pm2)."
        return
    }
    if (-not (Test-Path $PidFile)) { Write-Host "$Name is not running from this launcher (no pid file)."; return }
    $procId = [int](Get-Content $PidFile -Raw)
    $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($proc) {
        if ($IsWindows) {
            # The pid is the cmd wrapper; /T takes the service process with it.
            & taskkill.exe /PID $procId /T /F 2>&1 | Out-Null
        } else {
            Stop-Process -Id $procId -Force
        }
        $proc.WaitForExit(5000) | Out-Null
        Write-Host "Stopped $Name (pid $procId)."
    } else {
        Write-Host "$Name (pid $procId) was already stopped."
    }
    Remove-Item $PidFile -Force
}

if ($Stop) { Stop-Service; exit 0 }
if ($Restart) { Stop-Service }

# ---- 1. pre-flight
Write-Host "[1/4] Pre-flight for $Name..." -ForegroundColor Cyan

if (Test-Path $EnvFile) {
    foreach ($line in Get-Content $EnvFile) {
        if ($line -match '^\s*#' -or $line -notmatch '=') { continue }
        $k, $v = $line -split '=', 2
        $k = $k.Trim(); $v = $v.Trim().Trim('"').Trim("'")
        if ($k -and -not [Environment]::GetEnvironmentVariable($k)) {
            [Environment]::SetEnvironmentVariable($k, $v, 'Process')
        }
    }
}
$svcEnv = Get-Setting 'env' @{}
foreach ($k in $svcEnv.Keys) { [Environment]::SetEnvironmentVariable($k, [string]$svcEnv[$k], 'Process') }

$missing = @(@(Get-Setting 'requiredEnv' @()) | Where-Object { -not [Environment]::GetEnvironmentVariable($_) })
if ($missing.Count) { throw "Pre-flight FAILED. Missing required env vars (names only): $($missing -join ', ')" }

# ---- 2. boot (idempotent)
if (Test-Healthy) {
    Write-Host "[2/4] $Name is already healthy at $BaseUrl. Skipping boot." -ForegroundColor Green
} else {
    if (Test-PortOpen $Port) { throw "Pre-flight FAILED. Port $Port is occupied by something that is not a healthy $Name." }
    $exe  = $Start['command']
    $args_ = @($Start['args'])
    if (-not $exe) { throw "protocol.json service.start.command is empty." }

    Write-Host "[2/4] Booting $Name ($exe $($args_ -join ' '))..." -ForegroundColor Cyan
    New-Item -ItemType Directory -Path $RunDir -Force | Out-Null
    if ($UsePm2) {
        if (-not (Get-Command pm2 -ErrorAction SilentlyContinue)) { throw "usePm2 is true but pm2 is not on PATH." }
        Push-Location $RepoRoot
        try { pm2 start $exe --name $Name -- @args_ | Out-Null } finally { Pop-Location }
    } else {
        $outLog = Join-Path $RunDir "$Name.out.log"
        $errLog = Join-Path $RunDir "$Name.err.log"
        if ($IsWindows) {
            # Shell-execute a hidden cmd that redirects to files. ShellExecute does not
            # inherit this script's handles, so the service never holds the caller's
            # stdout pipe open (that would hang anything piping this launcher's output).
            $quote = { param($s) if ($s -match '[\s"&|<>^]') { '"' + ($s -replace '"', '""') + '"' } else { $s } }
            $cmdLine = ((@($exe) + $args_) | ForEach-Object { & $quote $_ }) -join ' '
            $psi = [System.Diagnostics.ProcessStartInfo]::new($env:ComSpec, "/d /s /c `"$cmdLine > `"$outLog`" 2> `"$errLog`"`"")
            $psi.UseShellExecute  = $true
            $psi.WindowStyle      = [System.Diagnostics.ProcessWindowStyle]::Hidden
            $psi.WorkingDirectory = $RepoRoot
            $proc = [System.Diagnostics.Process]::Start($psi)
        } else {
            $sp = @{ FilePath = $exe; WorkingDirectory = $RepoRoot; RedirectStandardOutput = $outLog; RedirectStandardError = $errLog; PassThru = $true }
            if ($args_.Count) { $sp.ArgumentList = $args_ }
            $proc = Start-Process @sp
        }
        Set-Content -Path $PidFile -Value $proc.Id -NoNewline
    }

    # ---- 3. wait for health
    Write-Host "[3/4] Waiting for $HealthUrl (up to ${TimeoutSec}s)..." -ForegroundColor Cyan
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $healthy = $false
    while ((Get-Date) -lt $deadline) {
        if (Test-Healthy) { $healthy = $true; break }
        Start-Sleep -Milliseconds 400
    }
    if (-not $healthy) {
        $errLog = Join-Path $RunDir "$Name.err.log"
        if (Test-Path $errLog) { Get-Content $errLog -Tail 15 | ForEach-Object { Write-Host "  stderr| $_" -ForegroundColor DarkGray } }
        throw "Boot FAILED. $Name did not pass /health within ${TimeoutSec}s."
    }
    Write-Host "[3/4] $Name healthy." -ForegroundColor Green
}

# ---- 4. live verification
Write-Host '[4/4] Live contract verification...' -ForegroundColor Cyan
& $Pwsh -NoProfile -File $VerifyPath -BaseUrl $BaseUrl
if ($LASTEXITCODE -ne 0) { throw "Live verification FAILED for $Name. See the proof log above." }

if (-not $NoBrowser -and $UiUrl) { Start-Process $UiUrl }
Write-Host "READY: $Name verified and online at $BaseUrl" -ForegroundColor Green
