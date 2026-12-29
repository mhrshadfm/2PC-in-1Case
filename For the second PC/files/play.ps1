# Opens the second Windows with Moonlight.
# The first time it also connects with the saved pairing code. Works on old Windows versions too (PowerShell 2.0).
# It stays active: when that Windows is off or restarts, it waits and opens it again by itself.
# When it is started and the main PC is off, it turns the main PC on through the network (Wake on LAN).
# When a monitor is connected to a laptop, it uses that monitor in its best size, also after the lid was closed or opened.
# On an old PC it opens a lighter picture during a game, because its graphics chip is too slow for the big one (usb.ps1 asks
# the second Windows). LIGHT_GAMES in settings.txt: auto (only before Windows 10), on or off.
# It ends when the user leaves with Ctrl + Alt + Shift + Q or presses "Close".
# -PrepareOnly connects the first time but does not open the Windows (used by INSTALL).
param([switch]$PrepareOnly, [switch]$FunctionsOnly)
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

function Read-SettingsFile([string]$Path) {
    $values = @{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $at = $line.IndexOf('=')
        if ($at -gt 0) { $values[$line.Substring(0, $at).Trim()] = $line.Substring($at + 1).Trim() }
    }
    $values
}

# The installed Moonlight, or the copied one on old Windows. It must be started in its own folder to keep its settings there.
function Find-Moonlight {
    foreach ($path in (Join-Path $env:ProgramFiles 'Moonlight Game Streaming\Moonlight.exe'), (Join-Path $here 'Moonlight\Moonlight.exe')) {
        if (Test-Path $path) { return $path }
    }
}

function Show-Message([string]$Text) { [void][System.Windows.Forms.MessageBox]::Show($Text, 'My Windows') }

# Waits without freezing the small window.
function Wait-Softly([int]$Milliseconds) {
    for ($i = 0; $i -lt $Milliseconds; $i += 100) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 }
}

# True when the streaming program answers at this address.
function Test-Address([string]$Address, [int]$Port = 47989) {
    if (-not $Address) { return $false }
    $client = New-Object Net.Sockets.TcpClient
    try {
        $wait = $client.BeginConnect($Address, $Port, $null, $null)
        for ($i = 0; $i -lt 30 -and -not $wait.IsCompleted; $i++) { Wait-Softly 100 }
        if (-not $wait.IsCompleted) { return $false }
        $client.EndConnect($wait)
        return $true
    } catch { return $false } finally { $client.Close() }
}

# Waits up to the given minutes, because the Windows may still be starting.
function Find-Address([string[]]$Addresses, [int]$Minutes) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    do {
        foreach ($address in $Addresses) { if (Test-Address $address) { return $address } }
        Start-Sleep -Seconds 5
    } while ((Get-Date) -lt $deadline)
}

# The message that turns on a PC through the network: 6 times FF, then 16 times the address of its network card.
function New-WakePacket([string]$Mac) {
    $card = @($Mac -split '[-:]' | ForEach-Object { [Convert]::ToByte($_, 16) })
    if ($card.Count -ne 6) { throw "Not a network card address: $Mac" }
    $bytes = @([byte]255) * 6
    for ($i = 0; $i -lt 16; $i++) { $bytes += $card }
    [byte[]]$bytes
}

# Sent to the whole home network, because a PC that is off has no address of its own.
function Send-WakeSignal([string]$Mac, [string]$Ip) {
    if (-not $Mac) { return }
    try {
        $packet = New-WakePacket $Mac
        $udp = New-Object Net.Sockets.UdpClient
        $udp.EnableBroadcast = $true
        $targets = @('255.255.255.255')
        if ($Ip -match '^(\d+\.\d+\.\d+)\.\d+$') { $targets += "$($matches[1]).255" }
        foreach ($target in $targets) { try { [void]$udp.Send($packet, $packet.Length, $target, 9) } catch { } }
        $udp.Close()
    } catch { }
}

# Shows a small window until the second Windows answers. Returns the address, or nothing when a button was pressed.
# With -Wake it also turns the main PC on. Without it there is a button for that: after "Shut down" it must not turn on by itself.
function Wait-Windows([string[]]$Addresses, [switch]$Wake, [string]$Mac, [string]$Ip) {
    $turningOn = "Turning on your Windows. This can take 3 minutes.`r`nPlease wait. It opens here by itself."
    $noAnswer  = "The main PC does not answer. Maybe it has no power.`r`nThis PC keeps trying."
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'My Windows'
    $form.ClientSize = New-Object System.Drawing.Size(440, 196)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.TopMost = $true
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 11)
    $label = New-Object System.Windows.Forms.Label
    $label.Text = "Your Windows is off or restarting.`r`nIt opens here by itself when it is on again."
    $label.SetBounds(20, 20, 400, 60)
    $on = New-Object System.Windows.Forms.Button
    $on.Text = 'Turn on my Windows'
    $on.SetBounds(20, 90, 400, 42)
    $off = New-Object System.Windows.Forms.Button
    $off.Text = 'Turn off this PC'
    $off.SetBounds(20, 142, 190, 38)
    $close = New-Object System.Windows.Forms.Button
    $close.Text = 'Close'; $close.Name = 'close'
    $close.SetBounds(230, 142, 190, 38)
    # The first click leaves a note on the window and hides it at once; the loop below reads the note.
    $off.Add_Click({ $w = $this.FindForm(); if (-not $w.Tag) { $w.Tag = 'off'; $w.Hide() } })
    $close.Add_Click({ $w = $this.FindForm(); if (-not $w.Tag) { $w.Tag = 'close'; $w.Hide() } })
    $on.Add_Click({ $w = $this.FindForm(); $w.ActiveControl = $w.Controls['close']; $this.Enabled = $false })   # the loop below sees this and sends the signal
    $on.Enabled = -not $Wake
    $form.Add_FormClosing({ if (-not $this.Tag) { $this.Tag = 'close' } })
    $form.Controls.AddRange(@($label, $on, $off, $close))
    if ($Wake) { $form.ActiveControl = $close }   # so that Enter does not turn off this PC
    $form.Show()
    $form.Activate()
    $since = $null
    try {
        while (-not $form.Tag) {
            if (-not $on.Enabled) {
                if (-not $since) { $since = Get-Date; $label.Text = $turningOn }
                elseif (((Get-Date) - $since).TotalMinutes -ge 5) { $label.Text = $noAnswer }
                Send-WakeSignal $Mac $Ip
            }
            foreach ($address in $Addresses) {
                if ((Test-Address $address) -and -not $form.Tag) { return $address }
                if ($form.Tag) { break }
            }
            if (-not $form.Tag) { Wait-Softly 2000 }
        }
        if ($form.Tag -eq 'off') { Stop-ThisPC }
    } finally { $form.Dispose() }
}

function Stop-ThisPC { & (Join-Path $env:SystemRoot 'System32\shutdown.exe') /s /t 0 }

function Test-Paired([string]$Moonlight, [string]$Address) {
    $run = Start-Process -FilePath $Moonlight -ArgumentList "list $Address" -WorkingDirectory (Split-Path -Parent $Moonlight) -PassThru -WindowStyle Hidden
    $null = $run.Handle   # needed to read the exit code later
    if (-not $run.WaitForExit(25000)) { $run.Kill(); return $false }
    $run.ExitCode -eq 0
}

function Connect-First([string]$Moonlight, [string]$Address, [string]$Pin, [int]$Minutes) {
    $run = Start-Process -FilePath $Moonlight -ArgumentList "pair $Address --pin $Pin" -WorkingDirectory (Split-Path -Parent $Moonlight) -PassThru
    $deadline = (Get-Date).AddMinutes($Minutes)
    $paired = $false
    do {
        Start-Sleep -Seconds 12
        $paired = Test-Paired $Moonlight $Address
    } while (-not $paired -and -not $run.HasExited -and (Get-Date) -lt $deadline)
    if (-not $run.HasExited) { $run.Kill(); $run.WaitForExit() }
    $paired
}

# ---------- Screen ----------
$ScreenFile = Join-Path $env:ProgramData 'MyWindows\screen.txt'   # what this PC can show; usb.ps1 sends it to the second Windows

function Add-ScreenTools {
    if ('MyScreen' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class MyScreen {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Mode {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device; public short V1, V2, Size, Extra; public int Fields, X, Y, Turn, Fixed;
        public short C1, C2, C3, C4, C5; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Form; public short Log; public int Bits, Width, Height, Flags, Hz;
        public int I1, I2, I3, I4, I5, I6, I7, I8; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettingsW(string device, int number, ref Mode mode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsW(ref Mode mode, int flags);
    static bool Read(int number, out Mode mode) { mode = new Mode(); mode.Size = (short)Marshal.SizeOf(typeof(Mode)); return EnumDisplaySettingsW(null, number, ref mode); }
    public static int[] Now() { Mode m; return Read(-1, out m) ? new int[] { m.Width, m.Height, m.Hz } : null; }
    // Every size of the main screen with 32 bit colour, without interlaced ones.
    public static List<int[]> All() { List<int[]> list = new List<int[]>(); Mode m; for (int i = 0; Read(i, out m); i++) if (m.Bits == 32 && (m.Flags & 2) == 0) list.Add(new int[] { m.Width, m.Height, m.Hz }); return list; }
    // 0 means it worked. It is tried first without changing anything.
    public static int Set(int width, int height, int hz) { Mode m; if (!Read(-1, out m)) return -100; m.Width = width; m.Height = height; m.Hz = hz; m.Bits = 32; m.Fields = 0x40000 | 0x80000 | 0x100000 | 0x400000;
        int answer = ChangeDisplaySettingsW(ref m, 2); return answer != 0 ? answer : ChangeDisplaySettingsW(ref m, 1); }
}
'@
}

# Notices the lid and every change of the screens while the second Windows is shown. It has a hidden window of its own, because
# Windows tells such things only to windows. Closed and Opened count the movements of the lid since the start.
function Start-ScreenWatch {
    if (-not ('MyWatch' -as [type])) {
        Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System; using System.Threading; using System.Windows.Forms; using System.Runtime.InteropServices;
public class MyWatch : Form {
    [DllImport("user32.dll")] static extern IntPtr RegisterPowerSettingNotification(IntPtr window, ref Guid setting, int flags);
    [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);
    [DllImport("user32.dll")] static extern bool SendNotifyMessageW(IntPtr window, int message, IntPtr first, IntPtr second);
    [DllImport("user32.dll")] static extern void mouse_event(int flags, int x, int y, int data, IntPtr extra);
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, [Out] byte[] path, ref uint modes, [Out] byte[] mode, IntPtr topology);
    [DllImport("user32.dll")] static extern int SetDisplayConfig(uint paths, IntPtr path, uint modes, IntPtr mode, uint flags);
    public static volatile int Lid = -1, Power = -1, Changes = 0, Closings = 0, Openings = 0, LidTime = 0;   // Lid: 1 open, 0 closed. Power: 0 the screens are dark
    static Thread thread;
    public static void Begin() { if (thread != null) return; thread = new Thread(Run); thread.IsBackground = true; thread.SetApartmentState(ApartmentState.STA); thread.Start(); }
    static void Run() {
        MyWatch window = new MyWatch(); IntPtr handle = window.Handle;
        Guid lid = new Guid("ba3e0f4d-b817-4094-a2d1-d56379e6a0f3"), power = new Guid("02731015-4510-4526-99e6-e5a17ebd1aea");
        RegisterPowerSettingNotification(handle, ref lid, 0); RegisterPowerSettingNotification(handle, ref power, 0);
        Application.Run(); GC.KeepAlive(window); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x7E) Changes++;
        if (m.Msg == 0x218 && m.WParam.ToInt64() == 0x8013 && m.LParam != IntPtr.Zero) {
            Guid what = (Guid)Marshal.PtrToStructure(m.LParam, typeof(Guid)); int value = Marshal.ReadInt32(m.LParam, 20);
            if (what.ToString() == "ba3e0f4d-b817-4094-a2d1-d56379e6a0f3") {
                if (Lid == 1 && value == 0) { Closings++; LidTime = Environment.TickCount; }
                if (Lid == 0 && value == 1) { Openings++; LidTime = Environment.TickCount; }
                Lid = value; }
            else Power = value; }
        base.WndProc(ref m); }
    static string Kind(uint type) { if (type == 0x80000000 || type == 6 || type == 11 || type == 13) return "inside"; if (type == 0 || type == 4 || type == 5 || type == 10 || type == 12) return "outside"; return "unknown"; }
    static bool Read(uint flags, out byte[] path, out uint paths, out byte[] mode, out uint modes) {
        path = mode = null; modes = 0; if (GetDisplayConfigBufferSizes(flags, out paths, out modes) != 0) return false;
        path = new byte[72 * (paths + 1)]; mode = new byte[64 * (modes + 1)]; return QueryDisplayConfig(flags, ref paths, path, ref modes, mode, IntPtr.Zero) == 0; }
    // The screens that show a picture now, for example "outside 1920x1080".
    public static string Active() {
        byte[] path, mode; uint paths, modes; if (!Read(2, out path, out paths, out mode, out modes)) return "?";
        string text = "";
        for (int i = 0; i < paths; i++) { uint at = BitConverter.ToUInt32(path, 72 * i + 12); string size = "";
            if (at < modes) size = " " + BitConverter.ToUInt32(mode, (int)(64 * at + 16)) + "x" + BitConverter.ToUInt32(mode, (int)(64 * at + 20));
            text += (text == "" ? "" : ", ") + Kind(BitConverter.ToUInt32(path, 72 * i + 36)) + size; }
        return text == "" ? "none" : text; }
    // True when a monitor is plugged in and on, also when Windows does not use it.
    public static bool HasOutside() {
        byte[] path, mode; uint paths, modes; if (!Read(1, out path, out paths, out mode, out modes)) return false;
        for (int i = 0; i < paths; i++) if (BitConverter.ToInt32(path, 72 * i + 60) != 0 && Kind(BitConverter.ToUInt32(path, 72 * i + 36)) == "outside") return true;
        return false; }
    // "Projector only" without the picture of Windows for it. 0 means it worked.
    public static int UseOutside() { return SetDisplayConfig(0, IntPtr.Zero, 0, IntPtr.Zero, 0x80 | 0x8); }
    public static void Wake() { SetThreadExecutionState(3); SendNotifyMessageW((IntPtr)0xffff, 0x112, (IntPtr)0xF170, (IntPtr)(-1)); mouse_event(1, 1, 0, 0, IntPtr.Zero); mouse_event(1, -1, 0, 0, IntPtr.Zero); }
}
'@
    }
    [MyWatch]::Begin()
}

# All of it as one object. LidAge: seconds since the lid moved.
function Read-Watch {
    $age = 9999
    if ([MyWatch]::LidTime -ne 0) { $age = ([Environment]::TickCount - [MyWatch]::LidTime) / 1000 }
    New-Object PSObject -Property @{ Lid = [MyWatch]::Lid; Closed = [MyWatch]::Closings; Opened = [MyWatch]::Openings; Changes = [MyWatch]::Changes; Power = [MyWatch]::Power; State = [MyWatch]::Active(); LidAge = $age }
}

# A short history of the screens. usb.ps1 sends the last lines to the second Windows, so a problem can be read from the main PC.
$EventFile = Join-Path $env:ProgramData 'MyWindows\events.txt'
function Write-ScreenEvent([string]$Text) {
    try {
        $lines = @()
        if (Test-Path $EventFile) { $lines = @([IO.File]::ReadAllLines($EventFile)) }
        $lines += "$(Get-Date -Format 'MM-dd HH:mm:ss') $Text"
        if ($lines.Count -gt 60) { $lines = $lines[($lines.Count - 40)..($lines.Count - 1)] }
        [IO.File]::WriteAllLines($EventFile, [string[]]$lines)
    } catch { }
}

# Why the second Windows must be opened again on the screen, or nothing. $Start: when it was opened. $Good: 8 seconds later, when all was quiet.
function Get-ScreenProblem($Start, $Good, $Now) {
    if ($Now.Closed -ne $Start.Closed) { return 'the lid was closed' }
    if ($Now.Opened -ne $Start.Opened -and $Now.Changes -ne $Start.Changes) { return 'the lid was opened' }
    if ($Good -and $Now.State -ne $Good.State) { return 'the screens changed' }
}

# Waits until the graphics driver has finished: no change for 2 seconds, at most 10 seconds.
function Wait-QuietScreen {
    $last = ''; $quiet = 0
    for ($i = 0; $i -lt 20 -and $quiet -lt 4; $i++) {
        Start-Sleep -Milliseconds 500
        $now = Read-Watch
        $sign = "$($now.State) $($now.Changes) $($now.Lid)"
        if ($sign -eq $last) { $quiet++ } else { $quiet = 0; $last = $sign }
    }
    $now
}

# The largest size a monitor names in its own data (EDID): width, height and pixel clock in MHz.
function Read-Edid([byte[]]$Data) {
    $best = $null
    $places = @(54, 72, 90, 108)
    if ($Data.Length -ge 256 -and $Data[128] -eq 2 -and $Data[130] -ge 4) { for ($at = 128 + $Data[130]; $at + 18 -le 255; $at += 18) { $places += $at } }
    foreach ($at in $places) {
        if ($Data.Length -lt $at + 18) { continue }
        $clock = ($Data[$at] + 256 * $Data[$at + 1]) / 100
        if ($clock -eq 0) { continue }
        $width = $Data[$at + 2] + 256 * [Math]::Floor($Data[$at + 4] / 16)
        $height = $Data[$at + 5] + 256 * [Math]::Floor($Data[$at + 7] / 16)
        if (-not $best -or $width * $height -gt $best[0] * $best[1]) { $best = @([int]$width, [int]$height, $clock) }
    }
    if ($best) { , $best }
}

# The screens that are on now. Kind: 'inside' (the second PC's own), 'outside' (HDMI, DVI, VGA, DisplayPort) or 'unknown'.
function Get-Monitors {
    foreach ($link in @(Get-WmiObject -Namespace root\wmi -Class WmiMonitorConnectionParams -ErrorAction SilentlyContinue)) {
        if (-not $link -or -not $link.Active) { continue }
        $type = [int64]$link.VideoOutputTechnology
        $kind = 'unknown'
        if (@(0, 4, 5, 10, 12) -contains $type) { $kind = 'outside' }
        if (@(6, 11, 13, 2147483648, -2147483648) -contains $type) { $kind = 'inside' }
        $id = $link.InstanceName -replace '_\d+$', ''
        $size = $null
        try { $size = Read-Edid ([byte[]](Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Enum\$id\Device Parameters" -ErrorAction Stop).EDID) } catch { }
        New-Object PSObject -Property @{ Id = $id; Type = $type; Kind = $kind; Size = $size }
    }
}

# The best size: not larger than the monitor itself, as large as possible, 60 pictures per second when there is a choice.
function Select-ScreenMode($Modes, $Size) {
    $best = $null
    foreach ($mode in $Modes) {
        if ($Size -and ($mode[0] -gt $Size[0] -or $mode[1] -gt $Size[1])) { continue }
        if (-not $best) { $best = $mode; continue }
        $more = $mode[0] * $mode[1] - $best[0] * $best[1]
        if ($more -gt 0 -or ($more -eq 0 -and [Math]::Abs($mode[2] - 60) -lt [Math]::Abs($best[2] - 60))) { $best = $mode }
    }
    if ($best) { , $best }
}

# Takes away the black frame that AMD/ATI drivers put around the picture on HDMI monitors. Returns lines for the report.
function Remove-BlackFrame([switch]$ReportOnly) {
    if (-not @(Get-WmiObject Win32_VideoController | Where-Object { $_.Name -match 'Radeon|\bATI\b|\bAMD\b' }).Count) { return }
    $tool = Join-Path $here 'frame.ps1'
    if (-not (Test-Path -LiteralPath $tool)) { return }
    $file = Join-Path (Split-Path -Parent $ScreenFile) 'frame.txt'
    [IO.File]::Delete($file)
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}" "{1}"' -f $tool, $file
    if ($ReportOnly) { $arguments += ' -ReportOnly' }
    $run = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $arguments -WindowStyle Hidden -PassThru
    if (-not $run.WaitForExit(20000)) { try { $run.Kill() } catch { }; return 'frame: the graphics driver did not answer' }
    if (Test-Path $file) { [IO.File]::ReadAllLines($file) } else { 'frame: the program for it stopped' }
}

# What this PC does with its lid, sleep and sign-in screen, as text for the report. Reads only, changes nothing.
function Read-LidAction([string]$Text) {
    if (-not $Text) { $Text = & (Join-Path $env:SystemRoot 'System32\cmd.exe') /c 'powercfg.exe -q 2>nul' | Out-String }
    $guid = '[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
    $names = @(
        @('lid', '5ca83367-6e45-459f-a27b-476b1d01c936', '0 = nothing happens, 1 = sleep'),
        @('sleep after', '29f6c1db-86da-48c5-9fdb-f2b67b1f44da', 'seconds, 0 = never'),
        @('hibernate after', '9d7815a6-7ee4-497e-8888-515a05f02364', 'seconds, 0 = never'),
        @('password after sleep', '0e796bdb-100d-47d6-a2d5-f7d2daa51f51', '1 = asks')
    )
    foreach ($name in $names) {
        $at = $Text.IndexOf($name[1])
        if ($at -lt 0) { continue }
        $part = $Text.Substring($at + 36)
        $next = [regex]::Match($part, $guid)
        if ($next.Success) { $part = $part.Substring(0, $next.Index) }
        $found = @([regex]::Matches($part, '0x([0-9a-f]{8})') | ForEach-Object { [Convert]::ToInt32($_.Groups[1].Value, 16) })
        if ($found.Count -ge 2) { "$($name[0]): plugged in $($found[-2]), battery $($found[-1]) ($($name[2]))" }
    }
    $saver = Get-ItemProperty 'HKCU:\Control Panel\Desktop' -ErrorAction SilentlyContinue
    if ($saver -and $saver.'SCRNSAVE.EXE') { "screen saver: after $($saver.ScreenSaveTimeOut) s, asks to sign in $($saver.ScreenSaverIsSecure)" }
}

# Uses only the monitor when one is connected to a laptop, in its best size. Returns the size of the screen now.
# Every step may fail on an old graphics driver; then the screen simply stays as it is.
function Use-BestScreen([switch]$ReportOnly) {
    $note = @()
    $now = $null
    try {
        Add-ScreenTools
        $screens = @(Get-Monitors)
        $outside = @($screens | Where-Object { $_.Kind -eq 'outside' })
        if (-not $ReportOnly) {
            # Also when Windows uses only the second PC's own screen although the monitor is there. The old way below stays as a second try.
            try {
                Start-ScreenWatch
                if ([MyWatch]::HasOutside() -and [MyWatch]::Active() -notmatch '^outside [0-9x]+$') {
                    $was = [MyWatch]::Active()
                    $note += "screens $was, monitor only: result $([MyWatch]::UseOutside())"
                    for ($i = 0; $i -lt 12 -and [MyWatch]::Active() -notmatch '^outside [0-9x]+$'; $i++) { Start-Sleep -Milliseconds 500 }
                    Start-Sleep -Seconds 1
                    $screens = @(Get-Monitors)
                    $outside = @($screens | Where-Object { $_.Kind -eq 'outside' })
                }
            } catch { $note += "watch: $($_.Exception.Message)" }
            if ($outside.Count -ge 1 -and @($screens | Where-Object { $_.Kind -eq 'inside' }).Count -ge 1) {
                Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\DisplaySwitch.exe') -ArgumentList '/external'
                for ($i = 0; $i -lt 10; $i++) {
                    Start-Sleep -Seconds 1
                    if (@(Get-Monitors | Where-Object { $_.Kind -eq 'inside' }).Count -eq 0) { break }
                }
                Start-Sleep -Seconds 2
                $note += 'switched to the monitor only'
            }
            $now = [MyScreen]::Now()
            if ($outside.Count -eq 1 -and $outside[0].Size -and @(Get-Monitors).Count -eq 1) {
                $best = Select-ScreenMode ([MyScreen]::All()) $outside[0].Size
                if ($best -and ($best[0] * $best[1] -gt $now[0] * $now[1])) { $note += "changed to $($best -join 'x'), result $([MyScreen]::Set($best[0], $best[1], $best[2]))"; Start-Sleep -Seconds 2 }
            }
        }
        $now = [MyScreen]::Now()
        $lines = @("now $($now -join 'x')")
        foreach ($screen in $screens) { $lines += "$($screen.Kind) screen, output type $($screen.Type), own size $($screen.Size -join 'x') MHz, $($screen.Id)" }
        $sizes = @([MyScreen]::All() | Sort-Object { - $_[0] * $_[1] } | Group-Object { "$($_[0])x$($_[1])" } | Select-Object -First 6 |
            ForEach-Object { "$($_.Name)@" + (@($_.Group | ForEach-Object { $_[2] } | Sort-Object -Unique) -join '/') })
        $lines += "possible $($sizes -join ' ')"
        foreach ($card in @(Get-WmiObject Win32_VideoController)) { $lines += "graphics $($card.Name), driver $($card.DriverVersion)" }
        $lines += "processor $(@(Get-WmiObject Win32_Processor)[0].Name -replace '\s+', ' '), PC $((Get-WmiObject Win32_ComputerSystem).Model)"
        $lines += $note
        try { $lines += @(Read-LidAction) } catch { }
        $folder = Split-Path -Parent $ScreenFile
        if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null }
        try { $lines += @(Remove-BlackFrame -ReportOnly:$ReportOnly) } catch { $lines += "frame: $($_.Exception.Message)" }
        [IO.File]::WriteAllLines($ScreenFile, [string[]]$lines)
    } catch { try { [IO.File]::WriteAllText($ScreenFile, "screen problem: $($_.Exception.Message)") } catch { } }
    if (-not $now) { $bounds = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $now = @($bounds.Width, $bounds.Height, 60) }
    , $now
}

# $Screen: width, height and pictures per second of the screen of this PC.
# $Mode: 'desktop' for the sharpest picture, or the lighter picture during a game, as written by Read-Mode.
function Get-StreamArguments([string]$Address, $Screen, [string]$Mode = 'desktop') {
    $size = '--720'; $speed = 20000; $fps = 60
    if ($Screen[0] -ge 1920 -and $Screen[1] -ge 1080) { $size = '--1080'; $speed = 40000 }
    if ($Screen[0] -ge 2560 -and $Screen[1] -ge 1440) { $size = '--1440'; $speed = 45000 }
    if ($Screen[2] -ge 20 -and $Screen[2] -lt 50) { $fps = $Screen[2] }
    $more = ''
    if ($Mode -match $GameMode) {
        $width = [int]$matches[1]; $height = [int]$matches[2]
        if ($width -le $Screen[0] -and $height -le $Screen[1]) { $size = "--resolution ${width}x$height" } else { $size = '--720' }
        $fps = [int]$matches[3]; $speed = [int]$matches[4]
        if ($Mode -match '\|novsync') { $more += ' --no-vsync' }
        if ($Mode -match '\|software') { $more += ' --video-decoder software' }
    }
    "stream $Address Desktop $size --fps $fps --bitrate $speed --game-optimization --display-mode fullscreen --capture-system-keys fullscreen$more"
}

$ModeFile = Join-Path $env:ProgramData 'MyWindows\mode.txt'   # written by usb.ps1
$GameMode = '^game\|(\d{3,4})x(\d{3,4})x(\d{2,3})\|(\d{4,5})(\|(novsync|software))*$'
$LightGames = $true   # set from settings.txt below
function Test-LightGames([string]$Setting, [Version]$Windows) {
    if ($Setting -eq 'on') { return $true }
    if ($Setting -eq 'off') { return $false }
    $Windows.Major -lt 10
}
function Read-Mode {
    if (-not $LightGames) { return 'desktop' }
    try { $text = [IO.File]::ReadAllText($ModeFile).Trim(); if ($text -match $GameMode) { return $text } } catch { }
    'desktop'
}

# Closes Moonlight the normal way, so that it writes its numbers about the picture. Only when that does not work, by force.
function Close-Moonlight($Run) {
    try { $Run.Refresh(); if ($Run.CloseMainWindow() -and $Run.WaitForExit(4000)) { return } } catch { }
    try { $Run.Kill(); [void]$Run.WaitForExit(5000) } catch { }
}

# What Moonlight measured since the given time, in one line: how many pictures came, were opened and shown, and how long that took.
function Get-PictureNumbers([string]$Text) {
    $at = $Text.LastIndexOf('Global video stats')
    if ($at -lt 0) { return }
    $part = $Text.Substring($at)
    $line = 'picture'
    foreach ($item in @(@('', 'Video stream: (\d+x\d+)'), @('came', 'from network: ([\d.]+)'), @('opened', 'Decoding frame rate: ([\d.]+)'), @('shown', 'Rendering frame rate: ([\d.]+)'),
        @('lost %', 'your network connection: ([\d.]+)'), @('late %', 'network jitter: ([\d.]+)'), @('opening ms', 'Average decoding time: ([\d.]+)'), @('waiting ms', 'queue delay: ([\d.]+)'), @('showing ms', 'V-sync latency\): ([\d.]+)'))) {
        $found = [regex]::Match($part, $item[1])
        if ($found.Success) { $line += " $($item[0]) $($found.Groups[1].Value)" -replace '  ', ' ' }
    }
    $line
}

function Write-PictureNumbers([DateTime]$Since, [string]$Folder) {
    try {
        $logs = @(foreach ($place in @([IO.Path]::GetTempPath(), $Folder)) { Get-ChildItem -Path $place -Filter 'Moonlight-*.log' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $Since } })
        $newest = $logs | Sort-Object LastWriteTime | Select-Object -Last 1
        if (-not $newest) { return }
        $stream = New-Object IO.FileStream($newest.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
        try { $text = (New-Object IO.StreamReader($stream)).ReadToEnd() } finally { $stream.Close() }
        $line = Get-PictureNumbers $text
        if ($line) { Write-ScreenEvent $line }
    } catch { }
}

# Waits until Moonlight ends. Returns 'left' when the user closed it, 'lost' when the second Windows went off, and 'screen' when
# the lid was moved or the screens changed: then the picture must be opened again, or it stays dark or gets a wrong size.
# 'mode' means that a game was opened or closed, so the picture is opened again in the other size.
$script:repairs = @()
function Watch-Stream($Run, [string]$Address, [string]$Mode = 'desktop') {
    $misses = 0; $other = 0
    $start = $null; $good = $null; $last = $null; $odd = 0; $second = 0
    try { Start-ScreenWatch; $start = Read-Watch } catch { }
    while (-not $Run.WaitForExit(1000)) {
        $second++
        if ($second -ge 8 -and (Read-Mode) -ne $Mode) { $other++ } else { $other = 0 }
        if ($other -ge 2) { Write-ScreenEvent "opening again for: $(Read-Mode)"; Close-Moonlight $Run; return 'mode' }
        if ($start) {
            $now = Read-Watch
            $sign = "$($now.State), lid $($now.Lid), power $($now.Power), changes $($now.Changes)"
            if ($sign -ne $last) { Write-ScreenEvent $sign; $last = $sign }
            if ($second -ge 8) {
                if (-not $good) { $good = $now }
                $why = Get-ScreenProblem $start $good $now
                if ($why) { $odd++ } else { $odd = 0 }
                if ($odd -ge 2) {
                    $script:repairs = @($script:repairs | Where-Object { ((Get-Date) - $_).TotalMinutes -lt 3 })
                    if ($script:repairs.Count -ge 3) { Write-ScreenEvent "$why, left as it is"; $start = $now; $good = $now; $odd = 0 }   # it does not help, so no endless blinking
                    else {
                        $script:repairs += (Get-Date)
                        Write-ScreenEvent "$why, opening again"
                        try { $Run.Kill(); [void]$Run.WaitForExit(5000) } catch { }
                        $now = Wait-QuietScreen
                        try { [MyWatch]::Wake() } catch { }
                        Write-ScreenEvent "after closing Moonlight: $($now.State), lid $($now.Lid), power $($now.Power)"
                        return 'screen'
                    }
                }
            }
        }
        if ($second % 4 -ne 0) { continue }
        if (Test-Address $Address) { $misses = 0 } else { $misses++ }
        if ($misses -ge 3) {
            # Moonlight may still show its "connection lost" message, so close it.
            try { $Run.Kill(); [void]$Run.WaitForExit(5000) } catch { }
            return 'lost'
        }
    }
    # Moonlight ended by itself because the lid was moved.
    if ($start) { $now = Read-Watch; if ($now.LidAge -lt 12 -and $second -ge 3) { Write-ScreenEvent 'Moonlight ended after the lid moved, opening again'; [void](Wait-QuietScreen); return 'screen' } }
    # A Windows that is shutting down stops answering within some seconds.
    $misses = 0
    for ($i = 0; $i -lt 10; $i++) {
        if (Test-Address $Address) { $misses = 0 } else { $misses++ }
        if ($misses -ge 2) { return 'lost' }
        Start-Sleep -Milliseconds 1500
    }
    'left'
}

# Only one copy. The file is freed by Windows when this program ends.
function Get-Lock([string]$Path, [int]$Seconds) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        try { return [IO.File]::Open($Path, 'OpenOrCreate', 'Write', 'None') } catch { Start-Sleep -Milliseconds 500 }
    } while ((Get-Date) -lt $deadline)
}

if ($FunctionsOnly) { return }

$settings  = Read-SettingsFile (Join-Path $here 'settings.txt')
$moonlight = Find-Moonlight
if (-not $moonlight) { Show-Message 'Moonlight is missing. Run INSTALL from the USB stick again.'; exit 1 }
$addresses = @($settings['VM_NAME'], $settings['VM_IP'])
$LightGames = Test-LightGames $settings['LIGHT_GAMES'] ([Environment]::OSVersion.Version)
$stay = -not $PrepareOnly

# A second click while it is already open does nothing. After leaving, the first copy needs up to 20 seconds to end.
$lock = $null
if ($stay) { $lock = Get-Lock (Join-Path $here 'running.lock') 25; if (-not $lock) { exit 0 } }

$checked = $false
$why = ''
$wake = $true    # only when this program is started; after that there is a button for it
while ($true) {
    $address = $null
    foreach ($try in $addresses) { if (-not $address -and (Test-Address $try)) { $address = $try } }
    if (-not $address) {
        if ($stay) { $address = Wait-Windows $addresses -Wake:$wake -Mac $settings['HOST_MAC'] -Ip $settings['HOST_IP']; if (-not $address) { exit 0 } }
        else { $address = Find-Address $addresses 3; if (-not $address) { Show-Message 'The second Windows is not on yet. Turn it on at the main PC, then try again.'; exit 1 } }
    }
    if (-not $checked) {
        if (-not (Test-Paired $moonlight $address)) {
            if (-not (Connect-First $moonlight $address $settings['VM_PIN'] 4)) {
                Show-Message 'The connection was not accepted. On the main PC run "Connect the second PC again.cmd", then try again here.'
                exit 1
            }
        }
        $checked = $true
    }
    if ($PrepareOnly) { exit 0 }
    $wake = $false
    if ($why -ne 'mode') { $screen = Use-BestScreen }   # a game changes nothing on the screens
    $mode = Read-Mode
    $began = Get-Date
    Write-ScreenEvent "opening the second Windows, screen $($screen -join 'x'), $mode"
    $run = Start-Process -FilePath $moonlight -ArgumentList (Get-StreamArguments $address $screen $mode) -WorkingDirectory (Split-Path -Parent $moonlight) -PassThru
    if (-not $stay) { exit 0 }
    $null = $run.Handle
    $why = Watch-Stream $run $address $mode
    Write-PictureNumbers $began (Split-Path -Parent $moonlight)
    if ($why -eq 'left') { exit 0 }
}
