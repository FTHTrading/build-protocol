#requires -Version 7.0
# Dependency-free test runner for build-protocol.
# Usage: pwsh -NoProfile -File tests/run-tests.ps1
# Exit code 0 = all pass, 1 = any failure.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root       = Resolve-Path (Join-Path $PSScriptRoot '..')
$SkillDir   = Join-Path $Root 'skill/goal-to-done'
$NewBuild   = Join-Path $SkillDir 'new-build.ps1'
$Install    = Join-Path $Root 'install.ps1'
$Example    = Join-Path $Root 'examples/hello-adapter'
$Pwsh       = (Get-Process -Id $PID).Path

$script:Pass = 0
$script:Fail = 0
$script:Failures = [System.Collections.Generic.List[string]]::new()

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "ASSERT: $Message" }
}

function Invoke-Case([string]$Name, [scriptblock]$Body) {
    try {
        & $Body
        $script:Pass++
        Write-Host "  PASS  $Name" -ForegroundColor Green
    } catch {
        $script:Fail++
        $script:Failures.Add("$Name :: $($_.Exception.Message)")
        Write-Host "  FAIL  $Name" -ForegroundColor Red
        Write-Host "        $($_.Exception.Message)" -ForegroundColor DarkRed
    }
}

function New-TempRepo {
    $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("bp-test-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $dir | Out-Null
    Push-Location $dir
    try {
        git init -q 2>$null | Out-Null
    } finally { Pop-Location }
    return $dir
}

# Runs a script in a child pwsh so `exit` codes are observable. Returns @{ Code; Out }.
function Invoke-Child([string]$Script, [string[]]$Arguments = @(), [string]$WorkDir = $Root) {
    Push-Location $WorkDir
    try {
        $out = & $Pwsh -NoProfile -File $Script @Arguments 2>&1 | Out-String
        return @{ Code = $LASTEXITCODE; Out = $out }
    } finally { Pop-Location }
}

function Get-FreePort {
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $l.Start(); $p = $l.LocalEndpoint.Port; $l.Stop(); return $p
}

function Set-ProtocolConfig([string]$Repo, [hashtable]$Config) {
    $path = Join-Path $Repo '.protocol/protocol.json'
    $Config | ConvertTo-Json -Depth 10 | Set-Content -Path $path -Encoding utf8NoBOM
}

$Temps = [System.Collections.Generic.List[string]]::new()

Write-Host "build-protocol tests" -ForegroundColor Cyan

# ---------------------------------------------------------------- new-build
Invoke-Case 'new-build: scaffolds ledger, .protocol, CLAUDE.md pointer, .gitignore' {
    $r = New-TempRepo; $Temps.Add($r)
    $res = Invoke-Child $NewBuild @('-Repo', $r, '-Goal', 'Export todos to CSV')
    Assert-True ($res.Code -eq 0) "exit code $($res.Code): $($res.Out)"
    foreach ($f in 'GOAL-LEDGER.md', '.protocol/protocol.json', '.protocol/contract.schema.json', '.protocol/verify.ps1', '.protocol/launch.ps1') {
        Assert-True (Test-Path (Join-Path $r $f)) "missing $f"
    }
    $ledger = Get-Content -Raw (Join-Path $r 'GOAL-LEDGER.md')
    Assert-True ($ledger -match 'Export todos to CSV') 'goal not written into ledger'
    Assert-True ($ledger -notmatch '\{\{') 'unfilled {{placeholder}} left in ledger'
    $claude = Get-Content -Raw (Join-Path $r 'CLAUDE.md')
    Assert-True ($claude -match 'GOAL-LEDGER\.md') 'CLAUDE.md pointer missing'
    $gi = Get-Content -Raw (Join-Path $r '.gitignore')
    Assert-True ($gi -match '\.protocol/run/') '.gitignore missing .protocol/run/'
}

Invoke-Case 'new-build: re-run never overwrites the ledger and never duplicates the pointer' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r, '-Goal', 'first goal')
    $ledgerPath = Join-Path $r 'GOAL-LEDGER.md'
    Add-Content -Path $ledgerPath -Value 'HAND-EDIT-MARKER'
    $res = Invoke-Child $NewBuild @('-Repo', $r, '-Goal', 'second goal')
    Assert-True ($res.Code -eq 0) "exit code $($res.Code)"
    $ledger = Get-Content -Raw $ledgerPath
    Assert-True ($ledger -match 'HAND-EDIT-MARKER') 'ledger was overwritten'
    Assert-True ($ledger -notmatch 'second goal') 'ledger goal replaced on re-run'
    $count = (Select-String -Path (Join-Path $r 'CLAUDE.md') -Pattern 'GOAL-LEDGER\.md' -AllMatches).Matches.Count
    Assert-True ($count -eq 1) "pointer appears $count times"
}

Invoke-Case 'new-build: detects npm test command' {
    $r = New-TempRepo; $Temps.Add($r)
    '{ "name": "x", "scripts": { "test": "node --test" } }' | Set-Content (Join-Path $r 'package.json')
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    $cfg = Get-Content -Raw (Join-Path $r '.protocol/protocol.json') | ConvertFrom-Json
    Assert-True (@($cfg.testCommands) -contains 'npm test') "testCommands = $($cfg.testCommands -join ',')"
}

Invoke-Case 'new-build: -UpdateScripts refreshes scripts but keeps protocol.json and ledger' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    Set-Content (Join-Path $r '.protocol/verify.ps1') 'OLD'
    Set-ProtocolConfig $r @{ service = $null; testCommands = @('custom-cmd') }
    $res = Invoke-Child $NewBuild @('-Repo', $r, '-UpdateScripts')
    Assert-True ($res.Code -eq 0) "exit $($res.Code)"
    Assert-True ((Get-Content -Raw (Join-Path $r '.protocol/verify.ps1')) -ne "OLD`r`n" -and (Get-Content -Raw (Join-Path $r '.protocol/verify.ps1')).Length -gt 100) 'verify.ps1 not refreshed'
    $cfg = Get-Content -Raw (Join-Path $r '.protocol/protocol.json') | ConvertFrom-Json
    Assert-True (@($cfg.testCommands) -contains 'custom-cmd') 'protocol.json was overwritten'
}

Invoke-Case 'new-build: refuses a path that does not exist' {
    $res = Invoke-Child $NewBuild @('-Repo', (Join-Path ([System.IO.Path]::GetTempPath()) 'bp-does-not-exist-xyz'))
    Assert-True ($res.Code -ne 0) 'expected non-zero exit'
}

# ---------------------------------------------------------------- verify
Invoke-Case 'verify: passing command, no service -> exit 0, proof log written, appended to ledger' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    Set-ProtocolConfig $r @{ service = $null; testCommands = @('node -e "process.exit(0)"') }
    $res = Invoke-Child (Join-Path $r '.protocol/verify.ps1') @('-AppendToLedger') $r
    Assert-True ($res.Code -eq 0) "exit $($res.Code): $($res.Out)"
    $logs = @(Get-ChildItem (Join-Path $r '.protocol/proofs') -Filter 'verify-*.log')
    Assert-True ($logs.Count -eq 1) "expected 1 proof log, found $($logs.Count)"
    $ledger = Get-Content -Raw (Join-Path $r 'GOAL-LEDGER.md')
    Assert-True ($ledger -match 'VERIFY RESULT: PASSED') 'ledger missing PASSED block'
    Assert-True ($ledger -match '\[SKIP\] Live') 'expected live check to be skipped when service is null'
}

Invoke-Case 'verify: failing command -> exit 1 and FAIL in proof' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    Set-ProtocolConfig $r @{ service = $null; testCommands = @('node -e "process.exit(0)"', 'node -e "process.exit(3)"') }
    $res = Invoke-Child (Join-Path $r '.protocol/verify.ps1') @() $r
    Assert-True ($res.Code -eq 1) "exit $($res.Code)"
    Assert-True ($res.Out -match '\[FAIL\].*exit(ed)? (with )?code 3') "no FAIL line for exit 3: $($res.Out)"
    Assert-True ($res.Out -match 'VERIFY RESULT: FAILED') 'no FAILED verdict'
}

Invoke-Case 'verify: a command that passes after one that fails is still a failed run' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    Set-ProtocolConfig $r @{ service = $null; testCommands = @('node -e "process.exit(2)"', 'Write-Output ok') }
    $res = Invoke-Child (Join-Path $r '.protocol/verify.ps1') @() $r
    Assert-True ($res.Code -eq 1) "exit $($res.Code)"
}

Invoke-Case 'verify: invalid contract.schema.json -> exit 1' {
    $r = New-TempRepo; $Temps.Add($r)
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    Set-ProtocolConfig $r @{ service = $null; testCommands = @() }
    Set-Content (Join-Path $r '.protocol/contract.schema.json') '{ not json'
    $res = Invoke-Child (Join-Path $r '.protocol/verify.ps1') @() $r
    Assert-True ($res.Code -eq 1) "exit $($res.Code)"
}

# ---------------------------------------------------------------- launch + live contract
function New-AdapterRepo([hashtable]$ExtraEnv = @{}) {
    $r = New-TempRepo
    Copy-Item (Join-Path $Example 'server.mjs') $r
    $null = Invoke-Child $NewBuild @('-Repo', $r)
    $port = Get-FreePort
    $envMap = @{ PORT = "$port" } + $ExtraEnv
    Set-ProtocolConfig $r @{
        testCommands = @()
        service      = @{
            name = "hello-$port"; port = $port; baseUrl = "http://127.0.0.1:$port"
            start = @{ command = 'node'; args = @('server.mjs') }
            env = $envMap; requiredEnv = @(); healthTimeoutSec = 15; uiUrl = ''; usePm2 = $false
        }
    }
    return @{ Repo = $r; Port = $port }
}

Invoke-Case 'launch: boots the example adapter, live contract passes, second run is idempotent, -Stop stops it' {
    $a = New-AdapterRepo; $Temps.Add($a.Repo)
    $launch = Join-Path $a.Repo '.protocol/launch.ps1'
    try {
        $first = Invoke-Child $launch @('-NoBrowser') $a.Repo
        Assert-True ($first.Code -eq 0) "first launch exit $($first.Code): $($first.Out)"
        Assert-True ($first.Out -match 'READY') 'no READY line'
        Assert-True ($first.Out -match '\[PASS\] GET .*/health') 'health contract not checked'
        Assert-True ($first.Out -match '\[PASS\] GET .*/capabilities') 'capabilities contract not checked'
        $second = Invoke-Child $launch @('-NoBrowser') $a.Repo
        Assert-True ($second.Code -eq 0) "second launch exit $($second.Code)"
        Assert-True ($second.Out -match 'already healthy') 'second launch did not detect running service'
    } finally {
        $stop = Invoke-Child $launch @('-Stop') $a.Repo
    }
    Assert-True ($stop.Code -eq 0) "stop exit $($stop.Code): $($stop.Out)"
    Start-Sleep -Milliseconds 500
    $up = $true
    try { Invoke-RestMethod "http://127.0.0.1:$($a.Port)/health" -TimeoutSec 2 | Out-Null } catch { $up = $false }
    Assert-True (-not $up) 'service still answering after -Stop'
}

Invoke-Case 'verify: live /health missing a required field fails the contract' {
    $a = New-AdapterRepo @{ BAD_HEALTH = '1' }; $Temps.Add($a.Repo)
    $launch = Join-Path $a.Repo '.protocol/launch.ps1'
    try {
        $res = Invoke-Child $launch @('-NoBrowser') $a.Repo
        Assert-True ($res.Code -ne 0) "expected failure, got exit $($res.Code)"
        Assert-True ($res.Out -match '\[FAIL\] GET .*/health') "no health FAIL line: $($res.Out)"
    } finally {
        $null = Invoke-Child $launch @('-Stop') $a.Repo
    }
}

Invoke-Case 'launch: refuses to boot when the port is held by something unhealthy' {
    $a = New-AdapterRepo; $Temps.Add($a.Repo)
    $squatter = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $a.Port)
    $squatter.Start()
    try {
        $res = Invoke-Child (Join-Path $a.Repo '.protocol/launch.ps1') @('-NoBrowser') $a.Repo
        Assert-True ($res.Code -ne 0) "expected failure, got exit $($res.Code)"
        Assert-True ($res.Out -match 'occupied') "no port-collision message: $($res.Out)"
    } finally { $squatter.Stop() }
}

Invoke-Case 'launch: missing required env var stops pre-flight without printing values' {
    $a = New-AdapterRepo; $Temps.Add($a.Repo)
    $cfg = Get-Content -Raw (Join-Path $a.Repo '.protocol/protocol.json') | ConvertFrom-Json -AsHashtable
    $cfg.service.requiredEnv = @('BP_TEST_SURELY_UNSET_VAR')
    Set-ProtocolConfig $a.Repo $cfg
    $res = Invoke-Child (Join-Path $a.Repo '.protocol/launch.ps1') @('-NoBrowser') $a.Repo
    Assert-True ($res.Code -ne 0) "expected failure, got exit $($res.Code)"
    Assert-True ($res.Out -match 'BP_TEST_SURELY_UNSET_VAR') 'missing var not named'
}

# ---------------------------------------------------------------- contract schema
Invoke-Case 'schema: example responses validate; bad req_id is rejected' {
    $schema = Get-Content -Raw (Join-Path $SkillDir 'scaffold/.protocol/contract.schema.json') | ConvertFrom-Json -AsHashtable
    function Test-Def([string]$Def, [string]$Json) {
        $sub = $schema['$defs'][$Def] | ConvertTo-Json -Depth 30
        return (Test-Json -Json $Json -Schema $sub -ErrorAction SilentlyContinue)
    }
    Assert-True (Test-Def 'HealthResponse' '{"status":"ok","service":"s","version":"1","timestamp":"2026-12-04T00:00:00Z"}') 'valid health rejected'
    Assert-True (-not (Test-Def 'HealthResponse' '{"status":"ok","service":"s","timestamp":"2026-12-04T00:00:00Z"}')) 'health without version accepted'
    Assert-True (Test-Def 'ExecuteRequest' '{"req_id":"REQ-1","trace_id":"abcdefgh","action":"echo","payload":{}}') 'valid execute rejected'
    Assert-True (-not (Test-Def 'ExecuteRequest' '{"req_id":"TASK-1","trace_id":"abcdefgh","action":"echo","payload":{}}')) 'bad req_id accepted'
}

# ---------------------------------------------------------------- install
Invoke-Case 'install: copies skill and rule into a target Claude home, backs up changed files, idempotent' {
    $home2 = Join-Path ([System.IO.Path]::GetTempPath()) ("bp-home-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $Temps.Add($home2)
    New-Item -ItemType Directory -Path (Join-Path $home2 'skills/goal-to-done') -Force | Out-Null
    Set-Content (Join-Path $home2 'skills/goal-to-done/SKILL.md') 'OLD SKILL'
    $res = Invoke-Child $Install @('-ClaudeHome', $home2)
    Assert-True ($res.Code -eq 0) "exit $($res.Code): $($res.Out)"
    Assert-True (Test-Path (Join-Path $home2 'skills/goal-to-done/new-build.ps1')) 'skill not installed'
    Assert-True (Test-Path (Join-Path $home2 'skills/goal-to-done/scaffold/.protocol/verify.ps1')) 'scaffold not installed'
    Assert-True (Test-Path (Join-Path $home2 'rules/13-build-protocol.md')) 'rule 13 not installed'
    $backups = @(Get-ChildItem (Join-Path $home2 'backups/build-protocol') -Recurse -Filter 'SKILL.md' -ErrorAction SilentlyContinue)
    Assert-True ($backups.Count -ge 1) 'old skill was not backed up to backups/build-protocol'
    Assert-True ((Get-Content -Raw $backups[0].FullName) -match 'OLD SKILL') 'backup does not hold the old skill'
    $strays = @(Get-ChildItem (Join-Path $home2 'skills') -Directory | Where-Object Name -ne 'goal-to-done' | ForEach-Object Name)
    Assert-True ($strays.Count -eq 0) "backup left inside skills/ (would load as a duplicate skill): $($strays -join ',')"
    $again = Invoke-Child $Install @('-ClaudeHome', $home2)
    Assert-True ($again.Code -eq 0) "second install exit $($again.Code)"
    Assert-True ($again.Out -match 'unchanged') 'second install did not report unchanged'
}

Invoke-Case 'install: -SkipRule leaves rules alone' {
    $home3 = Join-Path ([System.IO.Path]::GetTempPath()) ("bp-home-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $Temps.Add($home3)
    $res = Invoke-Child $Install @('-ClaudeHome', $home3, '-SkipRule')
    Assert-True ($res.Code -eq 0) "exit $($res.Code)"
    Assert-True (-not (Test-Path (Join-Path $home3 'rules/13-build-protocol.md'))) 'rule installed despite -SkipRule'
}

# ---------------------------------------------------------------- cleanup + summary
foreach ($t in $Temps) { Remove-Item -Recurse -Force $t -ErrorAction SilentlyContinue }

Write-Host ""
Write-Host ("RESULT: {0} passed, {1} failed" -f $script:Pass, $script:Fail) -ForegroundColor ($(if ($script:Fail) { 'Red' } else { 'Green' }))
foreach ($f in $script:Failures) { Write-Host "  - $f" -ForegroundColor Red }
if ($script:Fail) { exit 1 } else { exit 0 }
