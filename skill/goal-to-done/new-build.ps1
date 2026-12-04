#requires -Version 7.0
<#
.SYNOPSIS
  Drop the build-protocol scaffold into a repo (new or existing). Safe to re-run.

.DESCRIPTION
  Creates, only where missing:
    GOAL-LEDGER.md                 living state (from ledger-template.md)
    .protocol/protocol.json        test commands + optional service config
    .protocol/contract.schema.json adapter contract (/health /capabilities /execute)
    .protocol/verify.ps1           P5 proof runner
    .protocol/launch.ps1           P6 1-click runner
  Adds the "Active goal" pointer to CLAUDE.md and ".protocol/run/" to .gitignore.
  Never overwrites an existing file. -UpdateScripts refreshes only verify.ps1,
  launch.ps1 and contract.schema.json (never the ledger or protocol.json).

.EXAMPLE
  pwsh ~/.claude/skills/goal-to-done/new-build.ps1 -Repo C:\dev\my-repo -Goal "CSV export"
#>
[CmdletBinding()]
param(
    [string]$Repo = (Get-Location).Path,
    [string]$Goal = '<one-sentence goal>',
    [switch]$UpdateScripts
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if (-not (Test-Path -LiteralPath $Repo -PathType Container)) {
    Write-Error "Repo folder not found: $Repo"
    exit 2
}
$Repo     = (Resolve-Path -LiteralPath $Repo).Path
$Here     = $PSScriptRoot
$Scaffold = Join-Path $Here 'scaffold/.protocol'
$ProtoDir = Join-Path $Repo '.protocol'
$Results  = [System.Collections.Generic.List[object]]::new()

function Add-Result([string]$File, [string]$Action) { $Results.Add([pscustomobject]@{ File = $File; Action = $Action }) }

function Write-Utf8([string]$Path, [string]$Text) {
    $Text = $Text -replace "`r`n", "`n"
    [System.IO.File]::WriteAllText($Path, $Text, [System.Text.UTF8Encoding]::new($false))
}

# ---- test command detection
function Get-TestCommands([string]$Root) {
    $cmds = @()
    $pkg = Join-Path $Root 'package.json'
    if (Test-Path $pkg) {
        try {
            $j = Get-Content -Raw $pkg | ConvertFrom-Json -AsHashtable
            if ($j.ContainsKey('scripts') -and $j['scripts'] -and $j['scripts'].ContainsKey('test')) {
                $runner = if (Test-Path (Join-Path $Root 'pnpm-lock.yaml')) { 'pnpm test' } else { 'npm test' }
                $cmds += $runner
            }
        } catch { }
    }
    if (Test-Path (Join-Path $Root 'Cargo.toml')) { $cmds += 'cargo test' }
    if (Test-Path (Join-Path $Root 'go.mod')) { $cmds += 'go test ./...' }
    if ((Test-Path (Join-Path $Root 'pyproject.toml')) -or (Test-Path (Join-Path $Root 'pytest.ini'))) { $cmds += 'python -m pytest -q' }
    return , $cmds
}

# ---- GOAL-LEDGER.md
$ledger = Join-Path $Repo 'GOAL-LEDGER.md'
if (Test-Path $ledger) {
    Add-Result 'GOAL-LEDGER.md' 'kept (exists)'
} else {
    $t = Get-Content -Raw (Join-Path $Here 'ledger-template.md')
    $t = $t.Replace('{{GOAL}}', $Goal).
            Replace('{{REPO}}', (Split-Path $Repo -Leaf)).
            Replace('{{DATE}}', (Get-Date -Format 'yyyy-MM-dd')).
            Replace('{{HOST}}', [Environment]::MachineName).
            Replace('{{PATH}}', $Repo)
    Write-Utf8 $ledger $t
    Add-Result 'GOAL-LEDGER.md' 'created'
}

# ---- .protocol/
New-Item -ItemType Directory -Path $ProtoDir -Force | Out-Null

$cfgPath = Join-Path $ProtoDir 'protocol.json'
if (Test-Path $cfgPath) {
    Add-Result '.protocol/protocol.json' 'kept (exists)'
} else {
    $cfg = [ordered]@{ testCommands = (Get-TestCommands $Repo); service = $null }
    Write-Utf8 $cfgPath (($cfg | ConvertTo-Json -Depth 10) + "`n")
    Add-Result '.protocol/protocol.json' "created (testCommands: $(if ($cfg.testCommands.Count) { $cfg.testCommands -join ', ' } else { 'none detected' }))"
}

foreach ($f in 'contract.schema.json', 'verify.ps1', 'launch.ps1') {
    $dst = Join-Path $ProtoDir $f
    $src = Join-Path $Scaffold $f
    if (-not (Test-Path $dst)) {
        Copy-Item $src $dst
        Add-Result ".protocol/$f" 'created'
    } elseif ($UpdateScripts) {
        if ((Get-FileHash $src).Hash -ne (Get-FileHash $dst).Hash) {
            Copy-Item $src $dst -Force
            Add-Result ".protocol/$f" 'updated'
        } else {
            Add-Result ".protocol/$f" 'unchanged'
        }
    } else {
        Add-Result ".protocol/$f" 'kept (exists)'
    }
}

# ---- CLAUDE.md pointer
$claude  = Join-Path $Repo 'CLAUDE.md'
$pointer = 'Active goal: read GOAL-LEDGER.md before any work and update it after every task (build-protocol, skill goal-to-done).'
if (-not (Test-Path $claude)) {
    Write-Utf8 $claude "$pointer`n"
    Add-Result 'CLAUDE.md' 'created with pointer'
} elseif ((Get-Content -Raw $claude) -notmatch 'GOAL-LEDGER\.md') {
    Add-Content -Path $claude -Value "`n$pointer" -Encoding utf8NoBOM
    Add-Result 'CLAUDE.md' 'pointer added'
} else {
    Add-Result 'CLAUDE.md' 'kept (pointer present)'
}

# ---- .gitignore
$gi = Join-Path $Repo '.gitignore'
$ignoreLine = '.protocol/run/'
if (-not (Test-Path $gi) -or ((Get-Content -Raw $gi) -notmatch [regex]::Escape($ignoreLine))) {
    Add-Content -Path $gi -Value $ignoreLine -Encoding utf8NoBOM
    Add-Result '.gitignore' "added $ignoreLine"
} else {
    Add-Result '.gitignore' 'kept'
}

Write-Host "build-protocol scaffold -> $Repo" -ForegroundColor Cyan
$Results | Format-Table -AutoSize | Out-String | Write-Host
if (-not (Test-Path (Join-Path $Repo '.git'))) {
    Write-Host 'Note: this folder is not a git repo yet. Run `git init` before starting the goal.' -ForegroundColor Yellow
}
Write-Host 'Next: in Claude Code, run /goal-to-done in this repo.' -ForegroundColor Green
exit 0
