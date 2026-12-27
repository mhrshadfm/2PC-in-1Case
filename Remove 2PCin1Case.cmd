@echo off
rem Stops everything of 2PCin1Case on this PC. The second Windows and its files are not deleted.
set "SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Remove.ps1"
echo.
pause
