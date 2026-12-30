@echo off
rem Run this on a laptop whose monitor gets dark when the lid is closed. It finds out what helps and changes nothing for good.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\lid-test.ps1"
echo.
pause
