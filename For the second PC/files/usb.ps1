# Runs on the second PC in the background, as Windows itself (the task "My Windows USB").
# It shares every USB stick and USB hard disk on the home network, only for the account "mywindows-usb", and tells
# the second Windows every few seconds which drives are there. That one shows them in "This PC".
# The second Windows answers which picture to show. During games and internet programs play.ps1 may use a lighter one, because an old
# PC is too slow for the big one. The message also tells about the screens, the lid, sleep and sound, so problems can be read there.
# Written for the old PowerShell 2.0 of Windows 7 and newer.
param([switch]$FunctionsOnly)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$UsbUser = 'mywindows-usb'
$UsbPort = 47995
$ScreenFile = Join-Path $env:ProgramData 'MyWindows\screen.txt'   # written by play.ps1
$EventFile = Join-Path $env:ProgramData 'MyWindows\events.txt'    # the last changes of the screens, also written by play.ps1
$PowerFile = Join-Path $env:ProgramData 'MyWindows\power.txt'     # why this PC slept or turned off, written here and by INSTALL
$SoundFile = Join-Path $env:ProgramData 'MyWindows\sound.txt'     # the sound devices, written by play.ps1
$ModeFile = Join-Path $env:ProgramData 'MyWindows\mode.txt'       # the last answer of the second Windows, read by play.ps1

function Read-UsbSettings([string]$Path) {
    $values = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $at = $line.IndexOf('=')
        if ($at -gt 0) { $values[$line.Substring(0, $at).Trim()] = $line.Substring($at + 1).Trim() }
    }
    $values
}

# A cheap look at the drives. Only when this text changes, the drives are really read, so a disk can go to sleep.
function Get-DriveSign {
    $sign = ''
    foreach ($drive in [IO.DriveInfo]::GetDrives()) {
        $type = "$($drive.DriveType)"
        if ($type -eq 'Fixed') { $sign += $drive.Name }
        if ($type -eq 'Removable' -and $drive.Name -notmatch '^[AB]:') { $sign += "$($drive.Name)$($drive.IsReady)" }
    }
    $sign
}

# Sticks, memory cards and the parts of USB hard disks. Never the disk of this PC itself.
function Get-UsbDrives {
    $letters = @{}
    foreach ($disk in @(Get-WmiObject Win32_DiskDrive -Filter "InterfaceType='USB'")) {
        if (-not $disk) { continue }
        foreach ($part in @($disk.GetRelated('Win32_DiskPartition'))) {
            foreach ($drive in @($part.GetRelated('Win32_LogicalDisk'))) { if ($drive.DeviceID) { $letters[$drive.DeviceID] = $drive } }
        }
    }
    foreach ($drive in @(Get-WmiObject Win32_LogicalDisk -Filter 'DriveType=2')) {
        if ($drive -and $drive.DeviceID -notmatch '^[AB]:') { $letters[$drive.DeviceID] = $drive }
    }
    foreach ($id in @($letters.Keys | Sort-Object)) {
        $drive = $letters[$id]
        if (-not $drive.Size -or $id -eq $env:SystemDrive) { continue }   # empty card reader, not formatted, or Windows itself
        $name = "$($drive.VolumeName)" -replace '[|\r\n]', ' '
        if (-not $name.Trim()) { $name = 'USB' }
        New-Object PSObject -Property @{ Letter = $id.Substring(0, 1); Path = "$id\"; Label = $name.Trim() }
    }
}

# Makes the shares equal to the given drives. Other shares of this PC are never touched. Returns the drives that are shared now.
function Sync-UsbShares($Drives) {
    $old = @{}
    foreach ($share in @(Get-WmiObject Win32_Share)) { if ($share -and $share.Name -match '^USB-[A-Z]$') { $old[$share.Name] = $share.Path } }
    $ready = @()
    foreach ($drive in @($Drives)) {
        if (-not $drive) { continue }
        $name = "USB-$($drive.Letter)"
        if ($old[$name] -ne $drive.Path) {
            if ($old.ContainsKey($name)) { & net.exe share $name /DELETE /Y 2>&1 | Out-Null }
            & net.exe share "$name=$($drive.Path)" "/GRANT:$UsbUser,FULL" '/CACHE:None' 2>&1 | Out-Null
            if ($LASTEXITCODE -ne 0) { continue }
        }
        $old.Remove($name)
        $ready += $drive
    }
    foreach ($name in @($old.Keys)) { & net.exe share $name /DELETE /Y 2>&1 | Out-Null }
    $ready
}

# The message for the second Windows. The signature proves that it comes from this PC.
function New-UsbMessage([string]$Password, $Drives, [string[]]$Extra, [string]$Word = 'screen', [string]$Ask) {
    $lines = @("name=$env:COMPUTERNAME")
    if ($Ask) { $lines += "ask=$Ask" }
    foreach ($drive in @($Drives)) { if ($drive) { $lines += "drive=$($drive.Letter)|$($drive.Label)" } }
    foreach ($line in @($Extra)) { if ($line) { $lines += "$Word=$line" } }
    $text = $lines -join "`n"
    if ($text.Length -gt 1100) { $text = $text.Substring(0, 1100) }
    $utf8 = New-Object Text.UTF8Encoding $false
    , $utf8.GetBytes("MYWIN1`n$(Get-Signature $Password $text)`n$text")
}

function Get-Signature([string]$Password, [string]$Text) {
    $utf8 = New-Object Text.UTF8Encoding $false
    $hmac = New-Object Security.Cryptography.HMACSHA256 (, $utf8.GetBytes($Password))
    [Convert]::ToBase64String($hmac.ComputeHash($utf8.GetBytes($Text)))
}

# The answer of the second Windows: 'desktop', or 'game|width x height x pictures|speed' with small extras. Nothing when it is
# not signed, not the answer to this question, or not in exactly this form.
function Read-Answer([byte[]]$Bytes, [string]$Password, [string]$Ask) {
    $parts = (New-Object Text.UTF8Encoding $false).GetString($Bytes) -split "`n", 3
    if ($parts.Count -ne 3 -or $parts[0] -ne 'MYWIN1' -or (Get-Signature $Password $parts[2]) -cne $parts[1]) { return }
    $lines = @($parts[2] -split "`n")
    if ($lines.Count -lt 2 -or $lines[0] -cne "ask=$Ask") { return }
    if ($lines[1] -cmatch '^mode=(desktop|game\|\d{3,4}x\d{3,4}x\d{2,3}\|\d{4,5}(\|(novsync|software))*)$') { $matches[1] }
}

# Sends the message and returns the answer, when one comes within a second.
function Send-UsbMessage([byte[]]$Bytes, [string[]]$Addresses, [string]$Password, [string]$Ask) {
    $answer = $null
    foreach ($address in @($Addresses | Select-Object -Unique)) {
        if (-not $address) { continue }
        try {
            $udp = New-Object Net.Sockets.UdpClient
            [void]$udp.Send($Bytes, $Bytes.Length, $address, $UsbPort)
            if ($Ask -and -not $answer) {
                $udp.Client.ReceiveTimeout = 1000
                $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
                $answer = Read-Answer $udp.Receive([ref]$from) $Password $Ask
            }
        } catch { }
        try { $udp.Close() } catch { }
    }
    $answer
}

function Find-Ip([string]$Name) {
    try { foreach ($ip in [Net.Dns]::GetHostAddresses($Name)) { if ("$($ip.AddressFamily)" -eq 'InterNetwork') { return "$ip" } } } catch { }
}

# Why this PC slept, woke up, turned off or lost its power, from the diary of Windows itself. The newest is first, by its number,
# because the clock of an old laptop jumps back.
function Get-PowerHistory([int]$Count = 40) {
    $names = 'Microsoft-Windows-Kernel-Power', 'Microsoft-Windows-Power-Troubleshooter', 'Microsoft-Windows-Kernel-General', 'EventLog', 'USER32', 'User32', 'Microsoft-Windows-WHEA-Logger', 'volmgr', 'BugCheck', 'Microsoft-Windows-WER-SystemErrorReporting', 'Display', 'ACPI'
    $query = '*[System[(EventID=1 or EventID=12 or EventID=41 or EventID=42 or EventID=86 or EventID=1001 or EventID=1074 or EventID=4101 or EventID=6008)]]'
    $events = @(Get-WinEvent -LogName System -FilterXPath $query -MaxEvents ($Count * 6) -ErrorAction SilentlyContinue | Where-Object { $_ -and $names -contains $_.ProviderName -and ($_.Id -ne 1 -or $_.ProviderName -match 'Troubleshooter') } | Select-Object -First $Count)
    foreach ($one in $events) {
        $text = "$($one.Message)" -replace '\s+', ' '
        if ($text.Length -gt 230) { $text = $text.Substring(0, 230) }
        "$($one.TimeCreated.ToString('MM-dd HH:mm:ss')) $($one.ProviderName -replace '^Microsoft-Windows-', '') $($one.Id) $text"
    }
}

# Is it plugged in, and how good is the battery?
function Get-PowerSource {
    try { Add-Type -AssemblyName System.Windows.Forms; $now = [System.Windows.Forms.SystemInformation]::PowerStatus; "power: plug $($now.PowerLineStatus), battery $($now.BatteryChargeStatus), $([int]($now.BatteryLifePercent * 100)) %" } catch { }
}

if ($FunctionsOnly) { return }

$settings = Read-UsbSettings (Join-Path $here 'usb.txt')
$sign = $null
$drives = @()
$round = 0
$byName = $null
$lastMode = $null
$pauses = @()
$lookAt = 2
$tick = [Environment]::TickCount
while ($true) {
    try {
        # At the start and after every sleep: write down why. A long pause of this loop means that this PC slept.
        $gap = [int](([Environment]::TickCount - $tick) / 1000)
        $tick = [Environment]::TickCount
        if ($gap -gt 45) { $pauses += "$(Get-Date -Format 'MM-dd HH:mm:ss') after $gap s"; $lookAt = $round + 3 }
        if ($round -eq $lookAt) {
            $note = 'no sleep since this PC started'
            if ($pauses.Count) { $note = "slept $($pauses.Count) times since this PC started, last awake again $($pauses[-1])" }
            [IO.File]::WriteAllLines($PowerFile, [string[]]@(@(Get-PowerSource) + $note + @(Get-PowerHistory 14)))
        }
        $now = Get-DriveSign
        # Also look again every minute, for a share that was removed by hand or a drive that was formatted.
        if ($now -ne $sign -or $round % 15 -eq 0) {
            $drives = @(Sync-UsbShares @(Get-UsbDrives))
            $sign = $now
            $byName = Find-Ip $settings['VM_NAME']
        }
        $screen = @()
        if (Test-Path $ScreenFile) { $screen = @([IO.File]::ReadAllLines($ScreenFile)) }
        $word = 'screen'
        if ($round % 2 -eq 1 -and (Test-Path $EventFile)) {
            $word = 'event'
            $all = @([IO.File]::ReadAllLines($EventFile))
            $screen = @(); $length = 0
            for ($i = $all.Count - 1; $i -ge 0; $i--) { $length += $all[$i].Length + 7; if ($length -gt 900) { break }; $screen = @($all[$i]) + $screen }
        }
        # In between, the newest lines about power and sound.
        foreach ($more in @(@(4, 'power', $PowerFile), @(6, 'sound', $SoundFile))) {
            if ($round % 8 -ne $more[0] -or -not (Test-Path $more[2])) { continue }
            $word = $more[1]; $screen = @(); $length = 0
            foreach ($line in [IO.File]::ReadAllLines($more[2])) { $length += $line.Length + 7; if ($length -gt 900) { break }; $screen += $line }
        }
        $ask = [Guid]::NewGuid().ToString('N')
        $mode = Send-UsbMessage (New-UsbMessage $settings['USB_PASSWORD'] $drives $screen $word $ask) @($settings['VM_IP'], $byName) $settings['USB_PASSWORD'] $ask
        # No answer changes nothing: during Counter-Strike 2 the other side is closed on purpose.
        if ($mode -and $mode -ne $lastMode) { [IO.File]::WriteAllText($ModeFile, $mode); $lastMode = $mode }
    } catch { }
    $round++
    Start-Sleep -Seconds 4
}
