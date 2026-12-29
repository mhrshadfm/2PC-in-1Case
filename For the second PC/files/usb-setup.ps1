# Started by INSTALL with administrator rights on the second PC. Lets the second Windows see the USB drives of this PC.
# It makes: the account "mywindows-usb" (only for network access to the USB drives, nobody can sign in with it on the
# screen), one firewall rule for the home network, and the background task "My Windows USB".
# -Remove takes all of that away again. Written for PowerShell 2.0.
# It also makes this laptop stay on when its lid is closed, and plugged in it never sleeps by itself, so it does not come
# back at the sign-in screen (Control Panel > Power Options changes that again).
param([switch]$Remove)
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

try {
    if (-not (Test-Path $data)) { New-Item -ItemType Directory -Path $data | Out-Null }
    Remove-UsbSetup
    if ($Remove) {
        if (Get-UsbAccount) { $computer.Delete('User', $UsbUser) }
        if (Test-Path $hidden) { Remove-ItemProperty -Path $hidden -Name $UsbUser -ErrorAction SilentlyContinue }
        foreach ($name in 'usb.ps1', 'usb.txt', 'task.xml') { [IO.File]::Delete((Join-Path $folder $name)) }
        [IO.File]::WriteAllText($result, 'REMOVED')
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
    [IO.File]::WriteAllText($result, 'READY')
    exit 0
} catch {
    try { [IO.File]::WriteAllText($result, "STOPPED: $($_.Exception.Message)") } catch { }
    exit 1
}
