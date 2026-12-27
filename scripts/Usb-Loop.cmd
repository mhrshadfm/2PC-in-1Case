@echo off
rem Runs hidden inside the second Windows (task "2PCin1Case USB drives"). Keeps Show-Usb.ps1 open, except during Counter-Strike 2.
:start
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Show-Usb.ps1"
:wait
"%SystemRoot%\System32\ping.exe" -n 11 127.0.0.1 >nul
"%SystemRoot%\System32\tasklist.exe" /fi "imagename eq cs2.exe" /nh 2>nul | "%SystemRoot%\System32\find.exe" /i "cs2.exe" >nul && goto wait
goto start
