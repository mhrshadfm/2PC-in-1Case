@echo off
rem The second Windows turns on when the second PC asks for it, and off when nobody uses it.
set "SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-Service.ps1"
echo.
pause
