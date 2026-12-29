# Takes away what INSTALL made on this second PC. Started by REMOVE.cmd. Written for PowerShell 2.0 of Windows 7 and newer.
# Moonlight that was installed with its own setup program stays; remove it in Control Panel > Programs.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $here 'install.ps1') -FunctionsOnly
$folder = Join-Path $env:LOCALAPPDATA 'MyWindows'
try {
    [void](Stop-OldPlay $folder)
    Get-Process Moonlight -ErrorAction SilentlyContinue | Stop-Process -Force
    Start-Sleep -Seconds 2
    foreach ($place in 'Desktop', 'Startup') { [IO.File]::Delete((Join-Path ([Environment]::GetFolderPath($place)) 'My Windows.lnk')) }
    Write-Host 'Removing the USB part. Choose Yes if Windows asks.'
    $code = Start-AsAdmin "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Remove' -f (Join-Path $here 'usb-setup.ps1'))
    $result = Join-Path $env:ProgramData 'MyWindows\usb-setup.txt'
    if (-not (Test-Path $result) -or [IO.File]::ReadAllText($result).Trim() -ne 'REMOVED') { throw "The USB part could not be removed (result $code). Run REMOVE again and choose Yes." }
    if (Test-Path $folder) { Remove-Item -Path $folder -Recurse -Force }
    Write-Host 'Removed.' -ForegroundColor Green
    Write-Host 'These settings of this PC stay as INSTALL made them. You can change them in the Control Panel:'
    Write-Host '  Power Options: closing the lid does nothing, and it does not sleep while plugged in.'
    Write-Host '  AutoPlay: it is off, so no window opens when you plug in a USB stick.'
} catch {
    Write-Host "STOPPED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
