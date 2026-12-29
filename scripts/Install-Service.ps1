# "2 - Always ready ON.cmd":  the second Windows starts when the second PC asks for it, also before anybody signs in here,
# turns off when it is not used, and its memory changes by itself. Run it again after changing the scripts in "scripts".
# "Always ready OFF.cmd": (-Uninstall) back to the older way, where it starts when you sign in.
# If something does not work, everything is put back by itself.
# -NoTask: with -Uninstall, do not bring the older way back (used by Start-SecondWindows.ps1 -Uninstall).
param([switch]$Uninstall, [switch]$NoTask, [switch]$FunctionsOnly)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Memory.ps1')
$askTask   = '2PCin1Case memory question'
$startFile = Join-Path $Auto 'Start-SecondWindows.ps1'
$powerKey  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$infoFile  = Join-Path $ServiceFolder 'service.json'
$wakeRule  = '2PCin1Case-Wake'

# Creates a folder that only Administrators can change. Others can read it. $Writer may also write in it.
function New-ProtectedFolder([string]$Path, [string]$Writer) {
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Recurse -Force }
    New-Item -ItemType Directory -Path $Path | Out-Null
    & icacls.exe $Path /setowner '*S-1-5-32-544' | Out-Null
    $rights = @('*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F', '*S-1-5-32-545:(OI)(CI)RX')
    if ($Writer) { $rights += "*${Writer}:(OI)(CI)M" }
    & icacls.exe $Path /inheritance:r /grant:r $rights | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not protect $Path" }
}

function Build-Service([string]$Output) {
    $compiler = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
    $messages = & $compiler /nologo /target:exe /platform:x64 /reference:System.ServiceProcess.dll "/out:$Output" (Join-Path $PSScriptRoot 'Service.cs')
    if ($LASTEXITCODE -ne 0) { throw "The service could not be built: $messages" }
}

# Turns the second Windows off and closes App Sandbox, so that it can be opened again in the other way.
function Close-Sandbox {
    if (-not (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue)) { return }
    if (-not (Stop-SandboxVM)) { throw 'The second Windows did not turn off. Shut it down from inside and run this again.' }
    try { Invoke-Sandbox POST '/v1/shutdown' | Out-Null } catch { }
    foreach ($i in 1..30) { if (-not (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue)) { return }; Start-Sleep -Seconds 1 }
    Stop-Process -Name AppSandbox -Force   # nothing runs in it any more
    Start-Sleep -Seconds 2
}

# Before the service is removed. If the second Windows does not turn off, the service goes on like before, so this can be run again.
function Stop-Everything {
    Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue
    try { Close-Sandbox } catch { Start-Service -Name $ServiceName -ErrorAction SilentlyContinue; throw }
}

# Removes the service and everything that belongs to it. Safe to run when only a part exists.
function Remove-Everything {
    if (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) {
        Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue
        & sc.exe delete $ServiceName | Out-Null
        # Windows removes it only after every program has let it go, this one included.
        foreach ($i in 1..15) {
            [GC]::Collect(); [GC]::WaitForPendingFinalizers()
            if (-not (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue)) { break }
            Start-Sleep -Seconds 1
        }
    }
    Close-Sandbox
    Remove-NetFirewallRule -Name $wakeRule -ErrorAction SilentlyContinue
    Stop-ScheduledTask -TaskName $askTask -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $askTask -Confirm:$false -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $infoFile) {
        $saved = Get-Content -LiteralPath $infoFile -Raw | ConvertFrom-Json
        if ($null -ne $saved.FastStartup) { Set-ItemProperty -Path $powerKey -Name HiberbootEnabled -Value ([int]$saved.FastStartup) }
    }
    if (Test-Path -LiteralPath "$ServiceFolder\logs\keeper.txt") { Copy-Item -LiteralPath "$ServiceFolder\logs\keeper.txt" -Destination (Join-Path $DataFolder 'logs\keeper-service.txt') -Force }
    foreach ($folder in $TalkFolder, $ServiceFolder) {
        if (Test-Path -LiteralPath $folder) { try { Remove-Item -LiteralPath $folder -Recurse -Force } catch { Write-Warn "Not removed completely: $folder" } }
    }
}

# Adds 2 GB for a moment and takes it back. Returns '' when that works, else the reason.
function Test-MemoryChange {
    try {
        $before = Get-GuestMemorySize
        Set-GuestMemory ($before + 2); Start-Sleep -Seconds 8
        $more = Get-GuestMemorySize
        Set-GuestMemory $before; Start-Sleep -Seconds 8
        $after = Get-GuestMemorySize
        Write-Note "Memory test: $before GB -> $more GB -> $after GB"
        if ($more -le $before) { 'the second Windows did not see more memory' } elseif ($after -ge $more) { 'the memory did not come back' } else { '' }
    } catch { $_.Exception.Message }
}

if ($FunctionsOnly) { return }

try {
    Assert-Admin
    New-Item -ItemType Directory -Force -Path (Join-Path $DataFolder 'logs') | Out-Null
    if (-not $NoTask) { try { Start-Transcript -LiteralPath (Join-Path $DataFolder 'logs\install-service.txt') -Force | Out-Null } catch { } }   # a copy of everything shown in this window
    if ($Uninstall) {
        Write-Step 'Going back to the older way'
        # The folder without the service is left over from a removal that did not finish.
        if (-not (Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) -and -not (Test-Path -LiteralPath $infoFile)) { Write-Good 'It was not installed.'; exit 0 }
        Write-Note 'The second Windows turns off and on again. Your internet stops for some seconds.'
        Stop-Everything
        Remove-Everything
        if ($NoTask) { Write-Good 'The service was removed.'; exit 0 }
        & $startFile -Install | ForEach-Object { Write-Note $_ }
        Write-Good 'Done. The second Windows starts when you sign in, like before.'
        exit 0
    }

    Write-Step '1/5  Checking'
    if ($ServiceInfo) { throw 'Start this from the main folder.' }
    Start-SandboxApp
    if (-not (Get-SandboxVM)) { throw 'The second Windows does not exist yet. Run "1 - SET UP this PC.cmd" first.' }
    Write-Warn 'The second Windows turns off and on again now, and your internet stops for some seconds.'
    try {
        if ((Get-GuestStatus).Connected) {
            Write-Warn 'Somebody is using the second Windows at this moment. Ask them to save their work.'
            if ((Read-Host '   Press Y and Enter when they are ready') -notmatch '^[yY]') { Write-Note 'Nothing was changed.'; exit 0 }
        }
    } catch { Write-Note 'It could not be checked whether somebody is connected.' }

    Write-Host '   When nobody is signed in on this PC and the second user is finished, this PC can turn itself off.'
    $turnOff = (Read-Host '   Should it? Y or N') -match '^[yY]'

    Write-Step '2/5  Installing'
    & $startFile -Uninstall | Out-Null      # the older way; it comes back if something fails
    try {
        Remove-Everything
        New-ProtectedFolder $ServiceFolder
        foreach ($name in 'Common.ps1', 'Memory.ps1', 'Keep-SecondWindows.ps1', 'Ask-Owner.ps1') { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $ServiceFolder }
        Copy-Item -LiteralPath (Join-Path $SandboxFolder 'AppSandbox') -Destination $ServiceFolder -Recurse
        $me = [Security.Principal.WindowsIdentity]::GetCurrent()
        $lan = Get-LanAdapter
        $fast = (Get-ItemProperty -Path $powerKey).HiberbootEnabled
        @{ Root = $Root; OwnerSid = $me.User.Value; FastStartup = $fast; TurnOffPC = $turnOff } | ConvertTo-Json | Set-Content -LiteralPath $infoFile -Encoding UTF8
        Build-Service (Join-Path $ServiceFolder 'SecondPCService.exe')
        New-ProtectedFolder $TalkFolder
        New-Item -ItemType Directory -Path $OwnerFolder | Out-Null
        & icacls.exe $OwnerFolder /grant "*$($me.User.Value):(OI)(CI)M" | Out-Null
        Remove-Item -LiteralPath $KeeperOffFile -Force -ErrorAction SilentlyContinue
        # The signal of the second PC may come in, only from the home network and only to the program that listens for it.
        New-NetFirewallRule -Name $wakeRule -DisplayName '2PCin1Case: signal of the second PC' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 9 `
            -RemoteAddress LocalSubnet -Profile Any -Program "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" | Out-Null
        Set-Content -LiteralPath $OwnerOnFile -Value (Get-Date -Format s)   # turn it on now, for the test
        New-Service -Name $ServiceName -BinaryPathName "`"$ServiceFolder\SecondPCService.exe`"" -DisplayName '2PCin1Case second Windows' -StartupType Automatic -Description 'Turns the second Windows on when the second PC asks for it, turns it off when it is not used, and shares the memory.' | Out-Null
        & sc.exe failure $ServiceName reset= 86400 actions= restart/30000/restart/30000/restart/60000 | Out-Null
        Write-Good 'Installed.'

        Write-Step '3/5  Starting the second Windows without your sign-in'
        Start-Service -Name $ServiceName
        $deadline = (Get-Date).AddMinutes(8)
        do {
            Start-Sleep -Seconds 5
            $vm = try { Get-SandboxVM } catch { $null }
            $ready = $vm -and $vm.state -eq 'online' -and $vm.networkMode -ne 0
        } until ($ready -or (Get-Date) -ge $deadline)
        if (-not $ready) { throw 'The second Windows did not start this way.' }
        if ((Get-Process -Name AppSandbox).SessionId -ne 0) { throw 'App Sandbox still runs in your own session.' }
        Wait-Guest 6
        Write-Good 'It runs, and it stays on when you sign out.'
    } catch {
        $reason = $_.Exception.Message
        Write-Warn "$reason Putting everything back..."
        try { Remove-Everything } catch { Write-Warn $_.Exception.Message }
        & $startFile -Install | ForEach-Object { Write-Note $_ }
        throw "$reason Everything is back like before. The reason is in data\logs\keeper-service.txt"
    }

    Write-Step '4/5  Memory'
    $problem = Test-MemoryChange
    if ($problem) { Write-Warn "Changing the memory while it runs does not work on this PC: $problem" }
    else { Write-Good 'The memory can change while it runs.' }
    $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$ServiceFolder\Ask-Owner.ps1`""
    $user = $me.Name
    Register-ScheduledTask -TaskName $askTask -Action $action -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) -Force `
        -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited) `
        -Settings (New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries) | Out-Null
    Start-ScheduledTask -TaskName $askTask

    Write-Step '5/5  Turning this PC on from the second PC'
    # After "fast startup" the network card often does not listen while the PC is off.
    Set-ItemProperty -Path $powerKey -Name HiberbootEnabled -Value 0
    foreach ($keyword in '*WakeOnMagicPacket', 'S5WakeOnLan') {
        $setting = Get-NetAdapterAdvancedProperty -Name $lan -RegistryKeyword $keyword -ErrorAction SilentlyContinue
        if ($setting -and "$($setting.RegistryValue)" -ne '1') { Set-NetAdapterAdvancedProperty -Name $lan -RegistryKeyword $keyword -RegistryValue 1 -NoRestart }
    }
    $card = (Get-NetAdapter -Name $lan).InterfaceDescription
    if (@(powercfg.exe /devicequery wake_armed) -notcontains $card) { powercfg.exe /deviceenablewake $card | Out-Null }
    if (@(powercfg.exe /devicequery wake_armed) -contains $card) { Write-Good 'Windows is ready for it.' } else { Write-Warn 'Windows did not allow the network card to turn on this PC.' }
    $settings = Get-Settings
    Save-SecondPCPackage $settings $VMName $settings.VmIp
    Write-Host '   One thing is left that only you can do, in the BIOS/UEFI of this PC, so that the second PC can turn it on:' -ForegroundColor Yellow
    Write-Host '     Turn ON  the setting named "Wake on LAN", "Power On By PCI-E" or "Resume by PCI-E device"'
    Write-Host '     Turn OFF the setting named "ErP" or "ErP Ready"'
    Write-Host '     The names differ between motherboards. Everything else works without this step.'
    Write-Good 'The second Windows is on now. It turns off when the second PC is not connected for 30 minutes, and on again when it is needed.'
    Write-Host "`nREADY." -ForegroundColor Green
} catch {
    Write-Host "`nSTOPPED: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
