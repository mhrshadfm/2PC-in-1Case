@echo off
rem Back to the simple way: the second Windows starts when you sign in.
set "SELF=%~f0"
net session >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SELF -Verb RunAs"
  exit /b
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Install-Service.ps1" -Uninstall
echo.
pause
