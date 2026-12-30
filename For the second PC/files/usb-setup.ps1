# Started by INSTALL with administrator rights on the second PC. Lets the second Windows see the USB drives of this PC.
# It makes: the account "mywindows-usb" (only for network access to the USB drives, nobody can sign in with it on the
# screen), one firewall rule for the home network, and the background task "My Windows USB".
# -Remove takes all of that away again. Written for PowerShell 2.0.
# It also makes this laptop stay on when its lid is closed, and plugged in it never sleeps by itself, so it does not come
# back at the sign-in screen (Control Panel > Power Options changes that again).
# -LidFix (INSTALL decides, see LID_FIX in settings.txt): for laptops that turn the monitor dark when the lid is closed. It turns
# off Dell QuickSet and the AMD/ATI service "External Events Utility", which did that on the laptop of this project, and the lid
# switch in the Device Manager where Windows allows it. Without -LidFix, and with -Remove, they are turned on again as before.
# -NoWakePassword: the user said yes in INSTALL to no password after sleep. The password when this PC starts always stays.
param([switch]$Remove, [switch]$LidFix, [switch]$NoWakePassword)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$folder = Join-Path $env:ProgramFiles 'MyWindows'
$data = Join-Path $env:ProgramData 'MyWindows'
$result = Join-Path $data 'usb-setup.txt'
$task = 'My Windows USB'
$hidden = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon\SpecialAccounts\UserList'
. (Join-Path $here 'usb.ps1') -FunctionsOnly
$computer = [ADSI]"WinNT://$env:COMPUTERNAME,computer"

function Get-UsbAccount { foreach ($user in $computer.Children) { if ($user.SchemaClassName -eq 'User' -and "$($user.Name)" -eq $UsbUser) { return $user } } }

# Windows tools write to the error stream also when that is not a problem, so only the exit code counts.
function Invoke-Tool([string]$File, [string[]]$Arguments) {
    $ErrorActionPreference = 'Continue'
    $text = & $File @Arguments 2>&1 | Out-String
    New-Object PSObject -Property @{ Code = $LASTEXITCODE; Text = $text.Trim() }
}

function Remove-UsbSetup {
    [void](Invoke-Tool 'schtasks.exe' @('/End', '/TN', $task))
    [void](Invoke-Tool 'schtasks.exe' @('/Delete', '/TN', $task, '/F'))
    [void](Invoke-Tool 'netsh.exe' @('advfirewall', 'firewall', 'delete', 'rule', "name=$task"))
    Start-Sleep -Seconds 1
    Sync-UsbShares @() | Out-Null
}

# In every power plan of this PC: closing the lid does nothing, plugged in and on battery. Plugged in, this PC also never
# sleeps by itself. On battery that stays as it was, so an unused laptop does not run until the battery is empty.
function Set-StayOn {
    $guid = '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
    $changes = @(
        '-setacvalueindex 4f971e89-eebd-4455-a8de-9e59040e7347 5ca83367-6e45-459f-a27b-476b1d01c936',   # lid
        '-setdcvalueindex 4f971e89-eebd-4455-a8de-9e59040e7347 5ca83367-6e45-459f-a27b-476b1d01c936',   # lid, on battery
        '-setacvalueindex 238c9fa8-0aad-41ed-83f4-97be242c8f20 29f6c1db-86da-48c5-9fdb-f2b67b1f44da',   # sleep after
        '-setacvalueindex 238c9fa8-0aad-41ed-83f4-97be242c8f20 9d7815a6-7ee4-497e-8888-515a05f02364'    # hibernate after
    )
    $plans = @([regex]::Matches((Invoke-Tool 'powercfg.exe' @('-list')).Text, $guid) | ForEach-Object { $_.Value })
    $active = [regex]::Match((Invoke-Tool 'powercfg.exe' @('-getactivescheme')).Text, $guid).Value
    $bad = 0
    foreach ($plan in $plans) {
        foreach ($change in $changes) {
            $part = $change.Split(' ')
            if ((Invoke-Tool 'powercfg.exe' @($part[0], $plan, $part[1], $part[2], '0')).Code -ne 0) { $bad++ }
        }
    }
    if ((Invoke-Tool 'powercfg.exe' @('-setactive', $active)).Code -ne 0) { $bad++ }
    if ($plans.Count -eq 0 -or $bad) { "problem: $bad settings in $($plans.Count) power plans" } else { 'READY' }
}

# No password when this PC wakes up. Only after a yes in INSTALL.
function Set-NoWakePassword {
    $bad = 0
    $plans = @([regex]::Matches((Invoke-Tool 'powercfg.exe' @('-list')).Text, '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}') | ForEach-Object { $_.Value })
    foreach ($plan in $plans) { foreach ($word in '-setacvalueindex', '-setdcvalueindex') {
        if ((Invoke-Tool 'powercfg.exe' @($word, $plan, 'fea3413e-7e05-4911-9a71-700331f1c294', '0e796bdb-100d-47d6-a2d5-f7d2daa51f51', '0')).Code -ne 0) { $bad++ }
    } }
    $active = [regex]::Match((Invoke-Tool 'powercfg.exe' @('-getactivescheme')).Text, '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}').Value
    [void](Invoke-Tool 'powercfg.exe' @('-setactive', $active))
    if ($plans.Count -eq 0 -or $bad) { "password after sleep: problem with $bad settings" } else { 'password after sleep: turned off' }
}

# The same as "Disable" and "Enable" in the Device Manager.
function Add-DeviceTools {
    if ('MyDevice' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Text; using System.Runtime.InteropServices;
public static class MyDevice {
    [StructLayout(LayoutKind.Sequential)] struct Info { public int Size; public Guid Group; public int Number; public IntPtr More; }
    [StructLayout(LayoutKind.Sequential)] struct Change { public int Size, What, State, Scope, Profile; }
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr SetupDiCreateDeviceInfoList(IntPtr group, IntPtr window);
    [DllImport("setupapi.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetupDiOpenDeviceInfoW(IntPtr list, string id, IntPtr window, int flags, ref Info info);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiSetClassInstallParamsW(IntPtr list, ref Info info, ref Change change, int size);
    [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiCallClassInstaller(int what, IntPtr list, ref Info info);
    [DllImport("setupapi.dll")] static extern bool SetupDiDestroyDeviceInfoList(IntPtr list);
    [DllImport("cfgmgr32.dll")] static extern int CM_Get_DevNode_Status(out int status, out int problem, int device, int flags);
    // 0 means it worked, otherwise the error number of Windows.
    public static int Turn(string id, bool on) {
        IntPtr list = SetupDiCreateDeviceInfoList(IntPtr.Zero, IntPtr.Zero); if (list == new IntPtr(-1)) return Marshal.GetLastWin32Error();
        try { Info info = new Info(); info.Size = Marshal.SizeOf(typeof(Info)); if (!SetupDiOpenDeviceInfoW(list, id, IntPtr.Zero, 0, ref info)) return Marshal.GetLastWin32Error();
            Change change = new Change(); change.Size = 8; change.What = 0x12; change.State = on ? 1 : 2; change.Scope = 1; change.Profile = 0;
            if (!SetupDiSetClassInstallParamsW(list, ref info, ref change, Marshal.SizeOf(typeof(Change)))) return Marshal.GetLastWin32Error();
            return SetupDiCallClassInstaller(0x12, list, ref info) ? 0 : Marshal.GetLastWin32Error(); }
        finally { SetupDiDestroyDeviceInfoList(list); } }
    // "on", "off", or the number of the problem, and whether Windows allows turning it off.
    public static string State(string id) {
        IntPtr list = SetupDiCreateDeviceInfoList(IntPtr.Zero, IntPtr.Zero); if (list == new IntPtr(-1)) return "?";
        try { Info info = new Info(); info.Size = Marshal.SizeOf(typeof(Info)); if (!SetupDiOpenDeviceInfoW(list, id, IntPtr.Zero, 0, ref info)) return "not found";
            int status, problem; if (CM_Get_DevNode_Status(out status, out problem, info.Number, 0) != 0) return "?";
            return ((status & 0x400) == 0 ? "on" : problem == 22 ? "off" : "problem " + problem) + ((status & 0x2000) != 0 ? "" : ", Windows does not allow turning it off"); }
        finally { SetupDiDestroyDeviceInfoList(list); } }
}
'@
}

# Turns the lid switch of this laptop off or on again. Returns one line for the report.
function Set-LidSwitch([bool]$On) {
    $lids = @(Get-WmiObject Win32_PnPEntity -Filter "PNPDeviceID LIKE 'ACPI%PNP0C0D%'" | Where-Object { $_ })
    if (-not $lids.Count) { return 'lid switch: this PC has none' }
    Add-DeviceTools
    foreach ($lid in $lids) {
        $was = [MyDevice]::State($lid.PNPDeviceID)
        if ($On -and $was -match '^on') { 'lid switch: on'; continue }
        if ($was -match 'does not allow') { 'lid switch: Windows does not allow turning it off here, so it stays on. Closing the lid is set to "do nothing".'; continue }
        $answer = [MyDevice]::Turn($lid.PNPDeviceID, $On)
        "lid switch: was $was, result $answer, now $([MyDevice]::State($lid.PNPDeviceID))"
    }
}

# Turns the two programs off that cut the picture of the monitor when the lid closes, or on again as they were before.
# What was changed is kept in the registry under $turnedOff. Returns one line for the report.
$turnedOff = 'HKLM:\SOFTWARE\MyWindows\TurnedOff'
$runKeys = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run')
function Set-LidPrograms([bool]$On) {
    $done = @()
    if ($On) {
        if (-not (Test-Path $turnedOff)) { return 'lid programs: nothing was turned off' }
        $saved = Get-Item $turnedOff
        $bad = @()
        foreach ($name in $saved.GetValueNames()) {
            $part = $name.Split('|'); $value = $saved.GetValue($name)
            try {
                if ($part[0] -eq 'service') {
                    $type = 'Manual'; if ($value -eq 'Auto') { $type = 'Automatic' }
                    Set-Service -Name $part[1] -StartupType $type
                    try { Start-Service -Name $part[1] } catch { }
                } else { Set-ItemProperty -Path $part[1] -Name $part[2] -Value $value }
                Remove-ItemProperty -Path $turnedOff -Name $name
                $done += $part[$part.Count - 1]
            } catch { $bad += "$($part[$part.Count - 1]): $($_.Exception.Message)" }
        }
        if ($bad.Count) { return "lid programs: turned on again: $($done -join ', '); problem: $($bad -join ', ')" }
        Remove-Item $turnedOff -Recurse
        return "lid programs: turned on again: $($done -join ', ')"
    }
    if (-not @(Get-WmiObject Win32_PnPEntity -Filter "PNPDeviceID LIKE 'ACPI%PNP0C0D%'" | Where-Object { $_ }).Count) { return 'lid programs: this PC has no lid' }
    if (-not (Test-Path $turnedOff)) { New-Item -Path $turnedOff -Force | Out-Null }
    foreach ($service in @(Get-WmiObject Win32_Service | Where-Object { $_ -and $_.DisplayName -match 'External Events? Utility' })) {
        if ($service.StartMode -ne 'Disabled') { Set-ItemProperty -Path $turnedOff -Name "service|$($service.Name)" -Value $service.StartMode }
        Set-Service -Name $service.Name -StartupType Disabled
        Stop-Service -Name $service.Name -Force
        $done += "$($service.Name) ($((Get-Service $service.Name).Status))"
    }
    foreach ($key in $runKeys) {
        $item = Get-Item $key -ErrorAction SilentlyContinue
        if (-not $item) { continue }
        foreach ($name in $item.GetValueNames()) {
            $command = "$($item.GetValue($name))"
            if ($command -notmatch '\\quickset\.exe') { continue }
            Set-ItemProperty -Path $turnedOff -Name "run|$key|$name" -Value $command
            Remove-ItemProperty -Path $key -Name $name
            $done += $name
        }
    }
    Get-Process quickset, atieclxx -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    $left = @(Get-Process quickset, atieclxx, atiesrxx -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName })
    if ($left.Count) { $done += "STILL RUNNING: $($left -join ', ')" }
    "lid programs: turned off now: $($done -join ', '); all together: $((Get-Item $turnedOff).GetValueNames() -join ', ')"
}

try {
    if (-not (Test-Path $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
    Remove-UsbSetup
    if ($Remove) {
        if (Get-UsbAccount) { $computer.Delete('User', $UsbUser) }
        if (Test-Path $hidden) { Remove-ItemProperty -Path $hidden -Name $UsbUser -ErrorAction SilentlyContinue }
        $report = @('REMOVED')
        try { $report += @(Set-LidSwitch $true) } catch { $report += "lid switch: $($_.Exception.Message)" }
        try { $report += Set-LidPrograms $true } catch { $report += "lid programs: $($_.Exception.Message)" }
        foreach ($name in 'usb.ps1', 'usb.txt', 'task.xml') { [IO.File]::Delete((Join-Path $folder $name)) }
        foreach ($name in 'power.txt', 'power-report.txt', 'sound.txt', 'screen.txt', 'events.txt', 'mode.txt', 'lid.txt') { [IO.File]::Delete((Join-Path $data $name)) }
        [IO.File]::WriteAllLines($result, [string[]]$report)
        exit 0
    }

    $settings = Read-UsbSettings (Join-Path $here 'settings.txt')
    if (-not $settings['USB_PASSWORD']) { throw 'settings.txt has no USB password. Copy the folder from the main PC again.' }

    # The program and its password, in a folder that only administrators can change.
    if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null }
    Copy-Item -LiteralPath (Join-Path $here 'usb.ps1') $folder -Force
    $secret = Join-Path $folder 'usb.txt'
    [IO.File]::WriteAllText($secret, '')
    $answer = Invoke-Tool 'icacls.exe' @($secret, '/inheritance:r', '/grant:r', '*S-1-5-18:F', '*S-1-5-32-544:F')
    if ($answer.Code -ne 0) { throw "The password file could not be protected: $($answer.Text)" }
    [IO.File]::WriteAllLines($secret, [string[]]@("VM_NAME=$($settings['VM_NAME'])", "VM_IP=$($settings['VM_IP'])", "USB_PASSWORD=$($settings['USB_PASSWORD'])"))

    # The account. It is in no group and hidden, so the sign-in screen of this PC stays as it is.
    $user = Get-UsbAccount
    if (-not $user) { $user = $computer.Create('User', $UsbUser) }
    $user.SetPassword($settings['USB_PASSWORD'])
    $user.SetInfo()
    $user.Description = 'Shows the USB drives of this PC in My Windows'
    $user.UserFlags = 0x10000 -bor 0x40 -bor 0x200   # password never expires, cannot be changed, normal account
    $user.SetInfo()
    $groupName = (New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-545').Translate([Security.Principal.NTAccount]).Value.Split('\')[1]
    try { ([ADSI]"WinNT://$env:COMPUTERNAME/$groupName,group").Remove("WinNT://$env:COMPUTERNAME/$UsbUser") } catch { }   # normally it is not in it
    if (-not (Test-Path $hidden)) { New-Item -Path $hidden -Force | Out-Null }
    Set-ItemProperty -Path $hidden -Name $UsbUser -Value 0 -Type DWord

    # File sharing, only for the home network.
    [void](Invoke-Tool 'sc.exe' @('config', 'LanmanServer', 'start=', 'auto'))
    if ((Get-Service LanmanServer).Status -ne 'Running') { Start-Service LanmanServer }
    $answer = Invoke-Tool 'netsh.exe' @('advfirewall', 'firewall', 'add', 'rule', "name=$task", 'dir=in', 'action=allow', 'protocol=TCP', 'localport=445', 'remoteip=localsubnet', 'profile=any')
    if ($answer.Code -ne 0) { throw "The firewall rule could not be made: $($answer.Text)" }

    # The task starts with this PC, also on battery, and has no time limit.
    $program = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <Triggers><BootTrigger><Enabled>true</Enabled></BootTrigger></Triggers>
  <Principals><Principal id="Author"><UserId>S-1-5-18</UserId><RunLevel>HighestAvailable</RunLevel></Principal></Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <StartWhenAvailable>true</StartWhenAvailable>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <RestartOnFailure><Interval>PT1M</Interval><Count>99</Count></RestartOnFailure>
  </Settings>
  <Actions Context="Author"><Exec><Command>$program</Command><Arguments>-NoProfile -ExecutionPolicy Bypass -File "$folder\usb.ps1"</Arguments></Exec></Actions>
</Task>
"@
    $file = Join-Path $folder 'task.xml'
    [IO.File]::WriteAllText($file, $xml, [Text.Encoding]::Unicode)
    $answer = Invoke-Tool 'schtasks.exe' @('/Create', '/TN', $task, '/XML', $file, '/F')
    if ($answer.Code -ne 0) { throw "The background task could not be made: $($answer.Text)" }
    $answer = Invoke-Tool 'schtasks.exe' @('/Run', '/TN', $task)
    if ($answer.Code -ne 0) { throw "The background task could not be started: $($answer.Text)" }
    try { $lidAnswer = Set-StayOn } catch { $lidAnswer = $_.Exception.Message }
    [IO.File]::WriteAllText((Join-Path $data 'lid.txt'), $lidAnswer)
    # For the log on the USB stick: what was done, and why this PC slept or turned off before.
    $report = @()
    try { $report += @(Set-LidSwitch (-not $LidFix)) } catch { $report += "lid switch: $($_.Exception.Message)" }
    try { $report += Set-LidPrograms (-not $LidFix) } catch { $report += "lid programs: $($_.Exception.Message)" }
    if ($NoWakePassword) { try { $report += Set-NoWakePassword } catch { $report += "password after sleep: $($_.Exception.Message)" } }
    try { $report += @(Get-PowerSource) } catch { }
    try {
        # Programs of the laptop maker that may turn it off or lock it on their own.
        $programs = @(Get-Process | Where-Object { $_.ProcessName -match 'quickset|fastaccess|^fa(service|tray|suite)|sensible|dell|atiec|^ccc$|^mom$|webcam|power|lock|hotkey|sttray' } | ForEach-Object { $_.ProcessName } | Sort-Object -Unique)
        $report += "programs: $($programs -join ', ')"
        foreach ($key in $runKeys) { $item = Get-Item $key -ErrorAction SilentlyContinue; if ($item) { $report += "starts with Windows: $($item.GetValueNames() -join ', ')" } }
    } catch { $report += "programs: $($_.Exception.Message)" }
    try { $report += @(Get-PowerHistory 40) } catch { $report += "history: $($_.Exception.Message)" }
    [IO.File]::WriteAllLines((Join-Path $data 'power-report.txt'), [string[]]$report)
    [IO.File]::WriteAllText($result, 'READY')
    exit 0
} catch {
    try { [IO.File]::WriteAllText($result, "STOPPED: $($_.Exception.Message)") } catch { }
    exit 1
}
