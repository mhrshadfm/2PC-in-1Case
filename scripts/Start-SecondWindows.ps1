# Turns the second Windows on ("Second Windows ON.cmd"). -Off ("Second Windows OFF.cmd") shuts it down and it stays off
# until you turn it on again or this PC restarts.
# -Install (used by Setup.ps1): from now on it starts at every sign-in and is kept on by Keep-SecondWindows.ps1.
# -Uninstall: removes that. The second Windows itself is not turned off.
param([switch]$Install, [switch]$Uninstall, [switch]$Off)
. (Join-Path $PSScriptRoot 'Common.ps1')
$auto = $PSScriptRoot
$taskName = "Start $VMName"
$service = Test-ServiceInstalled   # installed by "2 - Always ready ON.cmd"

# Asks a running keeper to end and waits until it has.
function Stop-Keeper([int]$Seconds = 60) {
    New-Item -ItemType Directory -Force -Path $DataFolder | Out-Null
    New-Item -ItemType File -Path $KeeperOffFile -Force | Out-Null
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        try { [IO.File]::Open($KeeperLockFile, 'OpenOrCreate', 'Write', 'None').Close(); return } catch { Start-Sleep -Seconds 2 }
    }
}

if ($Off) {
    if (Stop-SandboxVM -ByOwner) { "$VMName is off. It stays off until you turn it on or restart this PC." } else { "$VMName did not turn off. Maybe a program inside is waiting for an answer." }
    return
}

if ($Uninstall) {
    if ($service -or (Test-Path -LiteralPath $ServiceFolder)) {   # the folder alone: a removal that did not finish
        & (Join-Path $auto 'Install-Service.ps1') -Uninstall -NoTask
        if ($LASTEXITCODE -ne 0) { throw 'The service could not be removed. Read the red line above, then run this again.' }
    }
    Stop-Keeper
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    "Removed: $VMName does not start by itself any more."
    return
}

if ($Install) {
    if ($service) { "$VMName already starts by itself when the second PC asks for it."; return }
    Stop-Keeper
    $argument  = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f (Join-Path $auto 'Keep-SecondWindows.ps1')
    $user      = "$env:USERDOMAIN\$env:USERNAME"
    $action    = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $argument
    $trigger   = New-ScheduledTaskTrigger -AtLogOn -User $user
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
    # No time limit: the keeper and App Sandbox must keep running.
    $settings  = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
    Remove-Item -LiteralPath $KeeperOffFile -Force -ErrorAction SilentlyContinue
    Start-ScheduledTask -TaskName $taskName
    "Installed: $VMName starts by itself at every sign-in and turns on again when it is shut down."
    return
}

Start-SandboxApp
Remove-Item -LiteralPath $OwnerOffFile -Force -ErrorAction SilentlyContinue
$vm = Get-SandboxVM
if ($vm -and $vm.running -and $vm.networkMode -ne 0) { "$VMName is already on."; return }
if ($vm -and $vm.state -eq 'online') { "$VMName has no network. Repairing..."; if (-not (Stop-SandboxVM)) { throw "$VMName did not turn off." } }
Start-SecondWindows
"$VMName is on."
if ($service) { 'It turns off by itself when the second PC is not connected for 30 minutes.' }
