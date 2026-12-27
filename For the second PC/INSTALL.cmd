@echo off
rem Run this on the second PC. It installs Moonlight and opens the second Windows.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\install.ps1"
echo.
pause
