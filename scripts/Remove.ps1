# "Remove 2PCin1Case.cmd": takes the service, the tasks and the firewall rule away and turns the second Windows off.
# The second Windows itself, with everything saved in it, is not deleted.
. (Join-Path $PSScriptRoot 'Common.ps1')
try {
    Assert-Admin
    if (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue) { if (-not (Stop-SandboxVM)) { throw 'The second Windows did not turn off. Shut it down from inside and run this again.' } }
    & (Join-Path $PSScriptRoot 'Start-SecondWindows.ps1') -Uninstall | ForEach-Object { Write-Note $_ }
    $settings = try { Get-Settings } catch { $null }
    Write-Good '2PCin1Case does not start by itself any more.'
    if ($settings -and $settings.Drive) {
        Write-Host "   The second Windows is still in $($settings.Drive):\2PCin1Case-VM, with all files that were saved in it."
        Write-Host "   To delete it too: open $SandboxFolder\AppSandbox\AppSandbox.exe, delete $VMName there, and close App Sandbox."
        $iso = "$($settings.Drive):\2PCin1Case Windows 11 Pro.iso"
        if (Test-Path -LiteralPath $iso) { Write-Host "   Setup also made the file $iso ($([math]::Round((Get-Item -LiteralPath $iso).Length / 1GB, 1)) GB). You can delete it." }
    }
    Write-Host '   After that you can delete the whole 2PCin1Case folder. On the second PC, run REMOVE.cmd.'
} catch {
    Write-Host "`nSTOPPED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
