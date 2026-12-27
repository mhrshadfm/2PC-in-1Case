@echo off
rem Shuts the second Windows down. It stays off until you turn it on or restart this PC.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Start-SecondWindows.ps1" -Off
echo.
pause
