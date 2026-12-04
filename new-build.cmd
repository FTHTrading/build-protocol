@echo off
rem One-click: scaffold GOAL-LEDGER.md + .protocol\ into any repo folder.
where pwsh >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 ^(pwsh^) is required. Install it with: winget install Microsoft.PowerShell
  pause
  exit /b 1
)
set "REPO=%~1"
if "%REPO%"=="" set /p "REPO=Repo folder (full path): "
set "GOAL=%~2"
if "%GOAL%"=="" set /p "GOAL=Goal, one sentence: "
pwsh -NoProfile -ExecutionPolicy Bypass -File "%~dp0skill\goal-to-done\new-build.ps1" -Repo "%REPO%" -Goal "%GOAL%"
echo.
pause
