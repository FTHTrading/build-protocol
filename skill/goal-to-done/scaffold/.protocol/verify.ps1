#requires -Version 7.0
<#
.SYNOPSIS
  P5 deterministic verification runner (build-protocol).

.DESCRIPTION
  Reads .protocol/protocol.json, then:
    1. checks .protocol/contract.schema.json parses
    2. lists changed files (for REQ-ID traceability review)
    3. runs every testCommand in a clean child pwsh and records the real exit code
    4. if a service is configured, checks live GET /health and GET /capabilities
       against the adapter contract (schema-validated, not just "status ok")
  Writes the full raw output to .protocol/proofs/verify-<timestamp>.log.
  -AppendToLedger appends a summary block (verdict, log path, sha256) to
  GOAL-LEDGER.md, whose last section is the append-only proof log.
  Exit 0 = PASSED, 1 = FAILED.

.EXAMPLE
  pwsh .protocol/verify.ps1 -AppendToLedger
#>
[CmdletBinding()]
param(
    [string]$BaseUrl,
    [string[]]$TestCommands,
    [switch]$SkipLiveCheck,
    [switch]$AppendToLedger
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot   = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$SchemaPath = Join-Path $PSScriptRoot 'contract.schema.json'
$ConfigPath = Join-Path $PSScriptRoot 'protocol.json'
$LedgerPath = Join-Path $RepoRoot 'GOAL-LEDGER.md'
$ProofDir   = Join-Path $PSScriptRoot 'proofs'
$Stamp      = Get-Date
$Pwsh       = (Get-Process -Id $PID).Path

$Summary = [System.Collections.Generic.List[string]]::new()   # goes to ledger + log
$Detail  = [System.Collections.Generic.List[string]]::new()   # goes to log only
$Failed  = $false

function Write-Proof([string]$Line) {
    Write-Host $Line
    $Summary.Add($Line)
    $Detail.Add($Line)
}
function Write-Detail([string]$Text) {
    foreach ($l in ($Text -split "`r?`n")) { $Detail.Add("       | $l") }
}

# ---- config
$Config = @{ testCommands = @(); service = $null }
if (Test-Path $ConfigPath) {
    try {
        $Config = Get-Content -Raw $ConfigPath | ConvertFrom-Json -AsHashtable
    } catch {
        Write-Host "[FAIL] .protocol/protocol.json is not valid JSON: $($_.Exception.Message)"
        exit 1
    }
}
if (-not $PSBoundParameters.ContainsKey('TestCommands')) { $TestCommands = @($Config['testCommands'] | Where-Object { $_ }) }
$Service = $Config['service']
if (-not $BaseUrl -and $Service) { $BaseUrl = $Service['baseUrl'] }

Write-Proof "=== VERIFY RUN: $($Stamp.ToString('yyyy-MM-dd HH:mm:ss K')) ==="
Write-Proof "Repo: $RepoRoot"
if (Get-Command git -ErrorAction SilentlyContinue) {
    Push-Location $RepoRoot
    try {
        $head = git rev-parse --short HEAD 2>$null
        $branch = git branch --show-current 2>$null
        if ($head) { Write-Proof "Git: $branch @ $head" }
    } finally { Pop-Location }
}

# ---- 1. contract schema parses
$Schema = $null
try {
    $Schema = Get-Content -Raw -Path $SchemaPath | ConvertFrom-Json -AsHashtable
    Write-Proof '[PASS] Schema JSON valid: .protocol/contract.schema.json'
} catch {
    Write-Proof "[FAIL] Schema JSON invalid: $($_.Exception.Message)"
    $Failed = $true
}

# ---- 2. changed files, for REQ-ID traceability review
if (Get-Command git -ErrorAction SilentlyContinue) {
    Push-Location $RepoRoot
    try {
        $changed = @(git status --short 2>$null)
        if ($changed.Count) {
            Write-Proof "[INFO] $($changed.Count) changed file(s) in working tree:"
            foreach ($c in $changed) { Write-Proof "       $c" }
        } else {
            Write-Proof '[INFO] Working tree clean.'
        }
    } finally { Pop-Location }
}

# ---- 3. test commands, each in a clean child process so exit codes are real
if (-not $TestCommands -or $TestCommands.Count -eq 0) {
    Write-Proof '[WARN] No testCommands configured in .protocol/protocol.json'
}
foreach ($cmd in $TestCommands) {
    $wrapped = "& { $cmd }; if (`$LASTEXITCODE) { exit `$LASTEXITCODE }"
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($wrapped))
    Push-Location $RepoRoot
    try {
        $sw = [Diagnostics.Stopwatch]::StartNew()
        $output = & $Pwsh -NoProfile -NonInteractive -EncodedCommand $encoded 2>&1 | Out-String
        $code = $LASTEXITCODE
        $sw.Stop()
    } finally { Pop-Location }
    $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
    if ($code -eq 0) {
        Write-Proof "[PASS] $cmd (exit 0, ${secs}s)"
    } else {
        Write-Proof "[FAIL] $cmd (exited with code $code, ${secs}s)"
        $Failed = $true
        $tail = ($output.TrimEnd() -split "`r?`n" | Select-Object -Last 15) -join "`n"
        if ($tail) { Write-Host $tail -ForegroundColor DarkGray }
    }
    Write-Detail $output.TrimEnd()
}

# ---- 4. live adapter handshake, validated against the contract
function Test-Contract([string]$Url, [string]$Def) {
    $resp = Invoke-WebRequest -Uri $Url -Method Get -TimeoutSec 5 -SkipHttpErrorCheck
    if ($resp.StatusCode -ne 200) { throw "HTTP $($resp.StatusCode)" }
    $body = [string]$resp.Content
    $sub = $Schema['$defs'][$Def] | ConvertTo-Json -Depth 30
    $errs = $null
    $ok = Test-Json -Json $body -Schema $sub -ErrorAction SilentlyContinue -ErrorVariable errs
    if (-not $ok) {
        $why = ($errs | ForEach-Object { $_.Exception.Message } | Select-Object -First 3) -join '; '
        throw "response does not match $Def ($why)"
    }
    return ($body | ConvertFrom-Json)
}

if ($SkipLiveCheck -or -not $BaseUrl) {
    $why = if ($SkipLiveCheck) { '-SkipLiveCheck' } else { 'no service in protocol.json' }
    Write-Proof "[SKIP] Live handshake skipped ($why)"
} elseif (-not $Schema) {
    Write-Proof '[FAIL] Live handshake not run: contract schema unreadable'
    $Failed = $true
} else {
    try {
        $h = Test-Contract "$BaseUrl/health" 'HealthResponse'
        if ($h.status -ne 'ok') { throw "status is '$($h.status)', expected 'ok'" }
        Write-Proof "[PASS] GET $BaseUrl/health -> status=$($h.status) service=$($h.service) version=$($h.version)"
    } catch {
        Write-Proof "[FAIL] GET $BaseUrl/health -> $($_.Exception.Message)"
        $Failed = $true
    }
    try {
        $c = Test-Contract "$BaseUrl/capabilities" 'CapabilitiesResponse'
        Write-Proof "[PASS] GET $BaseUrl/capabilities -> contract=$($c.contract_version) actions=$(@($c.actions).Count)"
    } catch {
        Write-Proof "[FAIL] GET $BaseUrl/capabilities -> $($_.Exception.Message)"
        $Failed = $true
    }
}

$Verdict = if ($Failed) { 'FAILED' } else { 'PASSED' }
Write-Proof "=== VERIFY RESULT: $Verdict ==="

# ---- write proof log
New-Item -ItemType Directory -Path $ProofDir -Force | Out-Null
$LogName = "verify-$($Stamp.ToString('yyyyMMdd-HHmmss')).log"
$LogPath = Join-Path $ProofDir $LogName
$Detail -join "`n" | Set-Content -Path $LogPath -Encoding utf8NoBOM -NoNewline
$Hash = (Get-FileHash -Algorithm SHA256 -Path $LogPath).Hash.ToLowerInvariant()
Write-Host "Proof log: .protocol/proofs/$LogName (sha256 $Hash)" -ForegroundColor Cyan

if ($AppendToLedger) {
    if (Test-Path $LedgerPath) {
        $fence = '```'
        $block = @("", "${fence}text") + $Summary + @("Proof log: .protocol/proofs/$LogName", "sha256: $Hash", $fence)
        Add-Content -Path $LedgerPath -Value ($block -join "`n") -Encoding utf8NoBOM
        Write-Host 'Appended proof block to GOAL-LEDGER.md' -ForegroundColor Cyan
    } else {
        Write-Host 'GOAL-LEDGER.md not found; proof kept in .protocol/proofs only.' -ForegroundColor Yellow
    }
}

if ($Failed) { exit 1 }
exit 0
