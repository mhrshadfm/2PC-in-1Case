# Runs hidden inside the second Windows (the task "2PCin1Case USB drives") from sign-in on.
# The second PC tells it every few seconds which USB drives are plugged in there. They are shown in "This PC", with the same
# letter when that is free, and disappear when they are pulled out or the second PC is off.
# It also answers which picture the second PC should open. An old one may be too slow for a moving 1920x1080 picture with 60
# pictures per second (a Radeon HD 5470 is): then the mouse gets slow. So it is offered a lighter picture while a game or a
# program that uses the internet (browser, music, chat ...) has a window, and the sharp one when none was open for some minutes.
# What the second PC tells about its screens, lid, sleep and sound is kept in second-pc-history.txt, to find the cause of a problem.
# While Counter-Strike 2 is open this program ends: Valve asks to close PowerShell during the game. Usb-Loop.cmd starts it
# again after the game. Drives that are already shown stay; new ones appear after the game.
param([switch]$FunctionsOnly)
$UsbUser = 'mywindows-usb'
$UsbPort = 47995
$DataFolder = "$env:ProgramData\MyWindowsUSB"
# The lighter picture: size, pictures per second, speed in kbit/s. '|novsync' or '|software' may follow. The second PC needs no new INSTALL for a change here.
$LightPicture = '1600x900x60|20000'
# The sharp picture comes back only after this time without such a program, because every change makes the screen dark for some seconds.
$QuietMinutes = 5

# Returns the message as text lines, or nothing when it is not from the second PC.
function Read-UsbMessage([byte[]]$Bytes, [string]$Password) {
    $utf8 = New-Object Text.UTF8Encoding $false
    $parts = $utf8.GetString($Bytes) -split "`n", 3
    if ($parts.Count -ne 3 -or $parts[0] -ne 'MYWIN1') { return }
    $hmac = New-Object Security.Cryptography.HMACSHA256 (, $utf8.GetBytes($Password))
    if ([Convert]::ToBase64String($hmac.ComputeHash($utf8.GetBytes($parts[2]))) -cne $parts[1]) { return }
    $message = [pscustomobject]@{ Name = ''; Ask = ''; Drives = @(); Screen = @(); Event = @(); Power = @(); Sound = @() }
    foreach ($line in $parts[2] -split "`n") {
        if ($line -match '^name=([A-Za-z0-9-]{1,15})$') { $message.Name = $matches[1] }
        elseif ($line -match '^ask=([0-9a-f]{32})$') { $message.Ask = $matches[1] }
        elseif ($line -match '^drive=([C-Z])\|(.*)$') { $message.Drives += [pscustomobject]@{ Letter = $matches[1]; Label = $matches[2] } }
        elseif ($line -match '^screen=(.*)$') { $message.Screen += $matches[1] }
        elseif ($line -match '^event=(.*)$') { $message.Event += $matches[1] }
        elseif ($line -match '^power=(.*)$') { $message.Power += $matches[1] }
        elseif ($line -match '^sound=(.*)$') { $message.Sound += $matches[1] }
    }
    $message
}

# The signed answer to the second PC: which picture it should show now.
function New-UsbAnswer([string]$Password, [string]$Ask, [string]$Mode) {
    $utf8 = New-Object Text.UTF8Encoding $false
    $hmac = New-Object Security.Cryptography.HMACSHA256 (, $utf8.GetBytes($Password))
    $text = "ask=$Ask`nmode=$Mode"
    , $utf8.GetBytes("MYWIN1`n$([Convert]::ToBase64String($hmac.ComputeHash($utf8.GetBytes($text))))`n$text")
}

# Games that Windows itself has recognized (the list of its Game Bar), also when they do not come from a shop.
function Get-KnownGames {
    @(Get-ChildItem 'HKCU:\System\GameConfigStore\Children' -ErrorAction SilentlyContinue | ForEach-Object { $_.GetValue('MatchedExeFullPath') } | Where-Object { $_ })
}

# Is this program a game? A game of Steam, Epic, Riot, EA, Ubisoft, GOG, Rockstar or Xbox, or one that Windows knows. Not the shops themselves.
function Test-GamePath([string]$Path, [string[]]$Known) {
    if (-not $Path) { return $false }
    if ((Split-Path -Leaf $Path) -match '^(wallpaper|ui32|obs|blender|soundpad|steam)') { return $false }
    if ($Path -match '\\(Launcher|Riot Client|Social Club|EA Desktop|Ubisoft Connect|GOG Galaxy)\\' -and $Path -notmatch '\\(GOG Galaxy|Ubisoft Game Launcher)\\games\\') { return $false }
    if ($Known -contains $Path) { return $true }
    $Path -match '\\(steamapps\\common|Epic Games|Riot Games|EA Games|Origin Games|GOG Games|GOG Galaxy\\Games|Ubisoft Game Launcher\\games|Rockstar Games|XboxGames)\\'
}

# The process numbers that have a connection to the internet now, not only to this PC or the home network.
function Add-InternetTools {
    if ('SecondNet' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class SecondNet {
    [DllImport("iphlpapi.dll")] static extern int GetExtendedTcpTable(byte[] table, ref int size, bool sort, int family, int kind, int zero);
    // Private addresses of IPv4: 10, 127, 169.254, 172.16 to 172.31, 192.168.
    static bool Outside4(byte[] t, int at) { int a = t[at], b = t[at + 1]; return !(a == 0 || a == 10 || a == 127 || (a == 169 && b == 254) || (a == 172 && b >= 16 && b < 32) || (a == 192 && b == 168)); }
    static byte[] Read(int family) { int size = 0; GetExtendedTcpTable(null, ref size, false, family, 4, 0); for (int i = 0; i < 4; i++) { size += 4096; byte[] t = new byte[size]; if (GetExtendedTcpTable(t, ref size, false, family, 4, 0) == 0) return t; } return new byte[4]; }
    public static List<int> Outside() {
        List<int> list = new List<int>();
        byte[] t = Read(2); int count = BitConverter.ToInt32(t, 0);
        for (int i = 0; i < count; i++) { int r = 4 + 24 * i; int id = BitConverter.ToInt32(t, r + 20); if (BitConverter.ToInt32(t, r) == 5 && Outside4(t, r + 12) && !list.Contains(id)) list.Add(id); }
        t = Read(23); count = BitConverter.ToInt32(t, 0);
        for (int i = 0; i < count; i++) { int r = 4 + 56 * i; int id = BitConverter.ToInt32(t, r + 52); if (BitConverter.ToInt32(t, r + 48) == 5 && (t[r + 24] & 0xE0) == 0x20 && !list.Contains(id)) list.Add(id); }
        return list; }
}
'@
}

# Known programs that use the internet, also when a VPN program hides their connections. Others are added when they are seen with one.
$script:internet = @{}
foreach ($name in 'chrome msedge firefox opera brave vivaldi browser spotify telegram whatsapp whatsapp.root discord steamwebhelper epicgameslauncher zoom ms-teams slack vlc' -split ' ') { $script:internet[$name] = $true }

# The name of an open program that uses the internet, or nothing. $Windows: the processes that have a window.
function Find-InternetProgram($Windows) {
    $new = @()
    foreach ($one in $Windows) {
        if ($script:internet[$one.ProcessName]) { return $one.ProcessName }
        if ($one.Path -and $one.Path -notlike "$env:SystemRoot\*") { $new += $one.ProcessName }   # the parts of Windows itself do not count
    }
    if (-not $new.Count) { return }
    Add-InternetTools
    $online = @(foreach ($id in [SecondNet]::Outside()) { (Get-Process -Id $id -ErrorAction SilentlyContinue).ProcessName })
    foreach ($name in $new) { if ($online -contains $name) { $script:internet[$name] = $true; return $name } }
}

# The name of an open game, or of an open program that uses the internet. Nothing when there is none.
function Find-MovingProgram {
    if (Get-Process -Name 'cs2' -ErrorAction SilentlyContinue) { return 'cs2' }
    $windows = @(Get-Process | Where-Object { $_.MainWindowHandle -ne 0 })
    $known = Get-KnownGames
    foreach ($one in $windows) { if (Test-GamePath $one.Path $known) { return $one.ProcessName } }
    Find-InternetProgram $windows
}

# 'desktop' for the sharp picture, or the lighter one. $LastMoving: when such a program was open the last time.
function Get-PictureMode([datetime]$LastMoving, [datetime]$Now = (Get-Date)) {
    if (($Now - $LastMoving).TotalMinutes -lt $QuietMinutes) { "game|$LightPicture" } else { 'desktop' }
}

# Waits up to 5 seconds for the second PC, answers it, and returns its newest message.
function Receive-SecondPC($Udp, [string]$Password, [string]$Mode) {
    $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
    $message = $null
    try {
        do {
            $bytes = $Udp.Receive([ref]$from)
            $read = Read-UsbMessage $bytes $Password
            if ($read) {
                $message = $read | Add-Member -NotePropertyName Ip -NotePropertyValue "$($from.Address)" -PassThru
                if ($read.Ask) { $answer = New-UsbAnswer $Password $read.Ask $Mode; [void]$Udp.Send($answer, $answer.Length, $from) }
            }
        } while ($Udp.Available -gt 0)
    } catch { }   # nothing came for 5 seconds
    $message
}

function Test-SecondPCName([string]$Name, [string]$Ip) { try { [Net.Dns]::GetHostAddresses($Name).IPAddressToString -contains $Ip } catch { $false } }

# The name is nicer in "This PC", but only when it really leads to the sender. The first choice is kept: when the name is
# not found for a moment, another path would disconnect a drive that is in use.
$script:paths = @{}
function Get-SecondPCPath([string]$Name, [string]$Ip) {
    if (-not $script:paths["$Name|$Ip"]) { $script:paths["$Name|$Ip"] = if ($Name -and (Test-SecondPCName $Name $Ip)) { "\\$Name" } else { "\\$Ip" } }
    $script:paths["$Name|$Ip"]
}

function Select-Letter([string]$Wanted, [string[]]$Used) {
    foreach ($letter in @($Wanted) + ('E F G H I J K L M N O P Q R S T U V W X Y Z' -split ' ')) { if ($Used -notcontains $letter) { return $letter } }
}

function Write-UsbLog([string]$Text) {
    $file = Join-Path $DataFolder 'log.txt'
    if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -gt 200KB) { [IO.File]::Delete($file) }
    Add-Content -LiteralPath $file -Value "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text" -Encoding UTF8
}

# Everything the second PC tells about its screens, lid, sleep and sound, one line after the other with the time of this Windows.
# It sends only its last lines again and again, so only lines that were not there before are added.
function Add-SecondPCHistory([string]$Kind, [string[]]$Lines, $Last) {
    $new = @($Lines | Where-Object { $_ -and $Last -notcontains $_ })
    if (-not $new.Count) { return }
    $file = Join-Path $DataFolder 'second-pc-history.txt'
    if ((Test-Path -LiteralPath $file) -and (Get-Item -LiteralPath $file).Length -gt 500KB) { Move-Item -LiteralPath $file -Destination "$file.old" -Force }
    $time = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    Add-Content -LiteralPath $file -Value @($new | ForEach-Object { "$time  $Kind  $_" }) -Encoding UTF8
}

# New-SmbMapping connects a drive without telling Windows, so open folder windows do not show it. These functions do tell it.
function Add-DriveTools {
    if ('SecondPCDrive' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class SecondPCDrive {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Resource { public int Scope, Type, Display, Usage; public string Local, Remote, Comment, Provider; }
    [DllImport("mpr.dll", CharSet = CharSet.Unicode)] static extern int WNetAddConnection2W(ref Resource what, string password, string user, int flags);
    [DllImport("mpr.dll", CharSet = CharSet.Unicode)] static extern int WNetCancelConnection2W(string name, int flags, bool force);
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern void SHChangeNotify(int what, int flags, string path, IntPtr more);
    // Both return 0 when it worked. 4 = do not remember the drive after signing out.
    public static int Connect(string drive, string path, string user, string password) { Resource r = new Resource(); r.Type = 1; r.Local = drive; r.Remote = path; int answer = WNetAddConnection2W(ref r, password, user, 4); if (answer == 0) Tell(drive, true); return answer; }
    public static int Disconnect(string drive) { int answer = WNetCancelConnection2W(drive, 0, true); if (answer == 0) Tell(drive, false); return answer; }
    public static void Tell(string drive, bool came) { SHChangeNotify(came ? 0x100 : 0x80, 5, drive + "\\", IntPtr.Zero); }
}
'@
}

# A small notification of Windows. A click on it opens the drive. During a full screen game Windows keeps it back.
function Show-DriveNote([string]$Drive, [string]$Label, [switch]$Quiet) {
    try {
        [void][Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime]
        [void][Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom, ContentType = WindowsRuntime]
        $xml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $xml.LoadXml("<toast activationType=`"protocol`" launch=`"file:///$Drive/`"><visual><binding template=`"ToastGeneric`"><text>$([Security.SecurityElement]::Escape($Label)) is connected</text><text>Click here to open it, or open This PC, drive $Drive</text></binding></visual></toast>")
        $note = New-Object Windows.UI.Notifications.ToastNotification $xml
        $note.Tag = '2pcin1case-usb'; $note.SuppressPopup = [bool]$Quiet; $note.ExpirationTime = [DateTimeOffset]::Now.AddMinutes(10)
        [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe').Show($note)
    } catch { Write-UsbLog "No notification: $($_.Exception.Message)" }
}

# Makes the shown drives equal to the plugged-in ones.
function Sync-Drives($Drives, [string]$Path, [string]$Computer, [string]$Password) {
    $wanted = @{}
    foreach ($drive in @($Drives)) { if ($drive) { $wanted["$Path\USB-$($drive.Letter)"] = $drive } }
    foreach ($map in @(Get-SmbMapping -ErrorAction SilentlyContinue | Where-Object { $_.RemotePath -match '\\USB-[A-Z]$' -and $_.LocalPath })) {
        if ($wanted.ContainsKey($map.RemotePath)) { $wanted.Remove($map.RemotePath); continue }
        $answer = [SecondPCDrive]::Disconnect($map.LocalPath)
        if ($answer -eq 0) { Write-UsbLog "Removed $($map.LocalPath) ($($map.RemotePath))" } else { Write-UsbLog "Could not remove $($map.LocalPath): code $answer" }
    }
    foreach ($remote in @($wanted.Keys | Sort-Object)) {
        if ($script:retry[$remote] -gt (Get-Date)) { continue }
        $drive = $wanted[$remote]
        $used = @([IO.DriveInfo]::GetDrives() | ForEach-Object { $_.Name.Substring(0, 1) })
        $letter = Select-Letter $drive.Letter $used
        # The name of the stick instead of "USB-E (\\...)".
        $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\MountPoints2\$($remote -replace '\\', '#')"
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        Set-ItemProperty -LiteralPath $key -Name '_LabelFromReg' -Value "$($drive.Label) (second PC)"
        $answer = [SecondPCDrive]::Connect("${letter}:", $remote, "$Computer\$UsbUser", $Password)
        if ($answer -eq 0) {
            Write-UsbLog "Shown as ${letter}: $($drive.Label) ($remote)"
            Show-DriveNote "${letter}:" $drive.Label
        } else {
            $script:retry[$remote] = (Get-Date).AddSeconds(20)
            Write-UsbLog "Could not show ${remote}: code $answer, $((New-Object ComponentModel.Win32Exception $answer).Message)"
        }
    }
}

Add-DriveTools
if ($FunctionsOnly) { $script:retry = @{}; return }

$password = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'usb.json') -Raw | ConvertFrom-Json).Password
$script:retry = @{}
$udp = New-Object Net.Sockets.UdpClient $UsbPort
$udp.Client.ReceiveTimeout = 5000
$seen = Get-Date
$shown = $null
$told = $null
$lastMode = $null
$lastMoving = Get-Date   # starts with the lighter picture, so that opening the browser first thing changes nothing
$last = @{}
$heard = $null
Write-UsbLog 'Started.'
# Drives from before this start: folder windows may not know them yet.
foreach ($map in @(Get-SmbMapping -ErrorAction SilentlyContinue | Where-Object { $_.RemotePath -match '\\USB-[A-Z]$' -and $_.LocalPath })) { [SecondPCDrive]::Tell($map.LocalPath, $true) }
while ($true) {
    if (Get-Process -Name 'cs2' -ErrorAction SilentlyContinue) {
        # The second PC asks every 4 seconds. It must know about the game before this program ends.
        $until = (Get-Date).AddSeconds(10); $answers = 0
        while ($answers -lt 2 -and (Get-Date) -lt $until) { $message = Receive-SecondPC $udp $password "game|$LightPicture"; if ($message -and $message.Ask) { $answers++ } }
        Write-UsbLog "Counter-Strike 2 is open, the second PC was told $answers times. Waiting until it is closed."
        $udp.Close(); exit 0
    }
    try {
        $program = Find-MovingProgram
        if ($program) { $lastMoving = Get-Date }
        $mode = Get-PictureMode $lastMoving
        if ($mode -ne $lastMode) { Write-UsbLog "Picture for the second PC: $mode $(if ($program) { "($program is open)" })"; $lastMode = $mode }
        $message = Receive-SecondPC $udp $password $mode
        if ($message) {
            $ip = $message.Ip
            $seen = Get-Date
            if ($heard -and ((Get-Date) - $heard).TotalSeconds -gt 20) { Write-UsbLog "The second PC is back. It was silent for $([int]((Get-Date) - $heard).TotalSeconds) s." }
            $heard = Get-Date
            foreach ($kind in 'Screen', 'Event', 'Power', 'Sound') { if ($message.$kind.Count) { Add-SecondPCHistory $kind.ToLower() $message.$kind $last[$kind]; $last[$kind] = $message.$kind } }
            $screen = ($message.Screen -join "`r`n")
            if ($screen -and $screen -ne $shown) { $shown = $screen; Set-Content -LiteralPath (Join-Path $DataFolder 'second-pc-screen.txt') -Value "$(Get-Date -Format s) $($message.Name) $ip`r`n$screen" -Encoding UTF8 }
            $history = ($message.Event -join "`r`n")
            if ($history -and $history -ne $told) { $told = $history; Set-Content -LiteralPath (Join-Path $DataFolder 'second-pc-events.txt') -Value "$(Get-Date -Format s) $($message.Name) $ip`r`n$history" -Encoding UTF8 }
            Sync-Drives $message.Drives (Get-SecondPCPath $message.Name $ip) $message.Name $password
        } elseif (((Get-Date) - $seen).TotalSeconds -gt 20) { $seen = Get-Date; Sync-Drives @() '' '' '' }   # the second PC is off
    } catch { Write-UsbLog "Problem: $($_.Exception.Message)"; Start-Sleep -Seconds 5 }
}
