@echo off
rem Turns the second Windows on.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Start-SecondWindows.ps1"
echo.
pause
