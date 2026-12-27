@echo off
rem Makes the folder for the second PC again and waits for that PC.
set "SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Pair-SecondPC.ps1"
echo.
pause
