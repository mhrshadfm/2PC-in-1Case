@echo off
rem Run this on the second PC. It takes away everything that INSTALL.cmd made there.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\remove.ps1"
echo.
pause
