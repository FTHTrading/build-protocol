#requires -Version 7.0
<#
.SYNOPSIS
  Installs build-protocol into Claude Code (user level). Safe to re-run.

.DESCRIPTION
  Copies:
    skill/goal-to-done/        -> <ClaudeHome>/skills/goal-to-done/   (the /goal-to-done skill + scaffold)
    rules/13-build-protocol.md -> <ClaudeHome>/rules/                 (always-on rule; skip with -SkipRule)
  Anything it replaces is first copied to <ClaudeHome>/backups/build-protocol/<timestamp>/.
  Undo: delete the two installed paths, or restore from the backup folder.

.EXAMPLE
  pwsh -File install.ps1
#>
[CmdletBinding()]
param(
    [string]$ClaudeHome = (Join-Path $HOME '.claude'),
    [switch]$SkipRule
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$Root      = $PSScriptRoot
$Stamp     = Get-Date -Format 'yyyyMMdd-HHmmss'
$BackupDir = Join-Path $ClaudeHome "backups/build-protocol/$Stamp"

function Get-TreeHash([string]$Dir) {
    if (-not (Test-Path $Dir)) { return '' }
    $lines = Get-ChildItem $Dir -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        $rel = [System.IO.Path]::GetRelativePath($Dir, $_.FullName).Replace('\', '/')
        "$rel $((Get-FileHash $_.FullName -Algorithm SHA256).Hash)"
    }
    return ($lines -join "`n")
}

function Install-Dir([string]$Src, [string]$Dst, [string]$Label) {
    if ((Get-TreeHash $Src) -eq (Get-TreeHash $Dst)) { Write-Host "  $Label : unchanged"; return }
    if (Test-Path $Dst) {
        $b = Join-Path $BackupDir (Split-Path $Dst -Leaf)
        New-Item -ItemType Directory -Path (Split-Path $b) -Force | Out-Null
        Copy-Item $Dst $b -Recurse -Force
        Remove-Item $Dst -Recurse -Force
        Write-Host "  $Label : backed up old copy to $b"
    }
    New-Item -ItemType Directory -Path (Split-Path $Dst) -Force | Out-Null
    Copy-Item $Src $Dst -Recurse -Force
    Write-Host "  $Label : installed -> $Dst" -ForegroundColor Green
}

function Install-File([string]$Src, [string]$Dst, [string]$Label) {
    if ((Test-Path $Dst) -and (Get-FileHash $Src).Hash -eq (Get-FileHash $Dst).Hash) { Write-Host "  $Label : unchanged"; return }
    if (Test-Path $Dst) {
        New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
        Copy-Item $Dst (Join-Path $BackupDir (Split-Path $Dst -Leaf)) -Force
        Write-Host "  $Label : backed up old copy to $BackupDir"
    }
    New-Item -ItemType Directory -Path (Split-Path $Dst) -Force | Out-Null
    Copy-Item $Src $Dst -Force
    Write-Host "  $Label : installed -> $Dst" -ForegroundColor Green
}

Write-Host "Installing build-protocol into $ClaudeHome" -ForegroundColor Cyan
Install-Dir (Join-Path $Root 'skill/goal-to-done') (Join-Path $ClaudeHome 'skills/goal-to-done') 'skill /goal-to-done'
if ($SkipRule) {
    Write-Host '  rule 13 : skipped (-SkipRule)'
} else {
    Install-File (Join-Path $Root 'rules/13-build-protocol.md') (Join-Path $ClaudeHome 'rules/13-build-protocol.md') 'rule 13-build-protocol'
}

Write-Host ''
Write-Host 'Done. In any repo, start a Claude Code session and run:' -ForegroundColor Green
Write-Host '  /goal-to-done <repo path> "<goal>"'
Write-Host 'or scaffold a repo directly:'
Write-Host "  pwsh -File `"$(Join-Path $ClaudeHome 'skills/goal-to-done/new-build.ps1')`" -Repo <path> -Goal `"<goal>`""
exit 0
