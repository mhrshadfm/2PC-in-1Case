@echo off
rem Installs the second Windows on this PC. Safe to run again: finished steps are skipped.
set "SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup.ps1"
echo.
pause
