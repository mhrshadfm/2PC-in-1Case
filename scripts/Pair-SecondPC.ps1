# Waits for the second PC again, for example after Moonlight was installed there again.
. (Join-Path $PSScriptRoot 'Setup.ps1') -FunctionsOnly
try {
    Assert-Admin
    $settings = Get-Settings
    Start-SandboxApp
    if (-not (Get-SandboxVM)) { throw 'The second Windows does not exist yet. Run "1 - SET UP this PC.cmd" first.' }
    & (Join-Path $PSScriptRoot 'Start-SecondWindows.ps1') | ForEach-Object { Write-Note $_ }
    Wait-Guest
    Install-Programs
    Save-SecondPCPackage $settings $VMName $settings.VmIp
    Wait-SecondPC
} catch {
    Write-Host "`nSTOPPED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
