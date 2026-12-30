# Opens the second Windows with Moonlight.
# The first time it also connects with the saved pairing code. Works on old Windows versions too (PowerShell 2.0).
# It stays active: when that Windows is off or restarts, it waits and opens it again by itself.
# When it is started and the main PC is off, it turns the main PC on through the network (Wake on LAN).
# When a monitor is connected to a laptop, it uses that monitor in its best size, also after the lid was closed or opened.
# (Some laptops turn the monitor dark when the lid is closed. That comes from programs of the laptop maker: see LID_FIX in
# usb-setup.ps1, and lid-test.ps1 for other laptops.)
# On an old PC it opens a lighter picture during games and internet programs, because its graphics chip is too slow for the big
# one (usb.ps1 asks the second Windows). LIGHT_GAMES in settings.txt: auto (only before Windows 10), on or off.
# With a monitor the sound goes to the monitor too, once for each monitor.
# When no picture comes, it opens Moonlight again instead of waiting in front of a dark screen.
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
    [DllImport("wtsapi32.dll")] static extern bool WTSRegisterSessionNotification(IntPtr window, int flags);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Physical { public IntPtr Handle; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Name; }
    [DllImport("user32.dll")] static extern IntPtr GetDesktopWindow();
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window, int flags);
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr monitor, out uint count);
    [DllImport("dxva2.dll", CharSet = CharSet.Unicode)] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr monitor, uint count, [Out] Physical[] list);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitor(IntPtr monitor);
    [DllImport("dxva2.dll")] static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr monitor, byte code, IntPtr type, out uint now, out uint max);
    public static volatile int Lid = -1, Power = -1, Changes = 0, Closings = 0, Openings = 0, LidTime = 0;   // Lid: 1 open, 0 closed. Power: 0 the screens are dark
    public static volatile int Sleeps = 0, Locked = 0;   // how often this PC went to sleep, and whether its sign-in screen is shown
    static Thread thread;
    public static void Begin() { if (thread != null) return; thread = new Thread(Run); thread.IsBackground = true; thread.SetApartmentState(ApartmentState.STA); thread.Start(); }
    static void Run() {
        MyWatch window = new MyWatch(); IntPtr handle = window.Handle;
        Guid lid = new Guid("ba3e0f4d-b817-4094-a2d1-d56379e6a0f3"), power = new Guid("02731015-4510-4526-99e6-e5a17ebd1aea");
        RegisterPowerSettingNotification(handle, ref lid, 0); RegisterPowerSettingNotification(handle, ref power, 0);
        WTSRegisterSessionNotification(handle, 0);
        Application.Run(); GC.KeepAlive(window); }
    protected override void WndProc(ref Message m) {
        if (m.Msg == 0x7E) Changes++;
        if (m.Msg == 0x218 && m.WParam.ToInt64() == 4) Sleeps++;
        if (m.Msg == 0x2B1 && m.WParam.ToInt64() == 7) Locked = 1;
        if (m.Msg == 0x2B1 && m.WParam.ToInt64() == 8) Locked = 0;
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
    // Asks the monitor itself through its cable, because Windows does not notice a dark one. "on 6000" = on, 60.00 pictures per second.
    public static string Ask() {
        IntPtr screen = MonitorFromWindow(GetDesktopWindow(), 1); uint count, now, max;
        if (!GetNumberOfPhysicalMonitorsFromHMONITOR(screen, out count) || count == 0) return "unknown";
        Physical[] list = new Physical[count]; if (!GetPhysicalMonitorsFromHMONITOR(screen, count, list)) return "unknown";
        string text = "no answer";
        for (int i = 0; i < count; i++) {
            for (int t = 0; t < 2 && text == "no answer"; t++) if (GetVCPFeatureAndVCPFeatureReply(list[i].Handle, 0xD6, IntPtr.Zero, out now, out max)) {
                text = now == 1 ? "on" : "off (" + now + ")";
                if (GetVCPFeatureAndVCPFeatureReply(list[i].Handle, 0xAE, IntPtr.Zero, out now, out max)) text += " " + now; }
            DestroyPhysicalMonitor(list[i].Handle); }
        return text; }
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
    New-Object PSObject -Property @{ Lid = [MyWatch]::Lid; Closed = [MyWatch]::Closings; Opened = [MyWatch]::Openings; Changes = [MyWatch]::Changes; Power = [MyWatch]::Power; State = [MyWatch]::Active(); LidAge = $age; Sleeps = [MyWatch]::Sleeps; Locked = [MyWatch]::Locked }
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
# Closing the lid alone is no problem: the picture stays on the monitor.
function Get-ScreenProblem($Start, $Good, $Now) {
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
        @('password after sleep', '0e796bdb-100d-47d6-a2d5-f7d2daa51f51', '1 = asks'),
        @('screens off after', '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e', 'seconds, 0 = never'),
        @('battery empty', '637ea02f-bbcb-4015-8e2c-a1c7b9c0b546', '1 = sleep, 2 = hibernate, 3 = turns off')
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

# ---------- Sound ----------
$SoundFile = Join-Path $env:ProgramData 'MyWindows\sound.txt'   # the sound devices of this PC; usb.ps1 sends it to the second Windows
$SoundMemory = Join-Path $here 'sound-set.txt'                  # monitors that already got the sound once

function Add-SoundTools {
    if ('MySound' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
// State: 1 works, 2 turned off in Windows, 4 not there, 8 nothing plugged in. Form: 1 speakers, 3 headphones, 5 headset, 8 S/PDIF, 9 HDMI or DisplayPort.
public class MySoundDevice { public string Id = "", Name = "", Bus = ""; public int Form = -1, State = 0; public bool Default = false; }
public static class MySound {
    [StructLayout(LayoutKind.Sequential)] public struct Key { public Guid Group; public int Number; public Key(string group, int number) { Group = new Guid(group); Number = number; } }
    [StructLayout(LayoutKind.Sequential)] public struct Value { public short Type, A, B, C; public IntPtr Data, More; }
    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IDevices {
        [PreserveSig] int EnumAudioEndpoints(int flow, int states, out IList list); [PreserveSig] int GetDefaultAudioEndpoint(int flow, int role, out IDevice device); [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IDevice device); }
    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IList { [PreserveSig] int GetCount(out int count); [PreserveSig] int Item(int number, out IDevice device); }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IDevice {
        [PreserveSig] int Activate(ref Guid what, int context, IntPtr more, [MarshalAs(UnmanagedType.IUnknown)] out object part); [PreserveSig] int OpenPropertyStore(int access, out IProperties properties);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id); [PreserveSig] int GetState(out int state); }
    [ComImport, Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IProperties { [PreserveSig] int GetCount(out int count); [PreserveSig] int GetAt(int number, out Key key); [PreserveSig] int GetValue(ref Key key, out Value value); }
    [ComImport, Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IVolume {
        [PreserveSig] int A1(IntPtr x); [PreserveSig] int A2(IntPtr x); [PreserveSig] int A3(out int count); [PreserveSig] int A4(float level, IntPtr who); [PreserveSig] int SetLevel(float level, IntPtr who); [PreserveSig] int A6(out float level); [PreserveSig] int GetLevel(out float level);
        [PreserveSig] int A8(int channel, float level, IntPtr who); [PreserveSig] int A9(int channel, float level, IntPtr who); [PreserveSig] int A10(int channel, out float level); [PreserveSig] int A11(int channel, out float level); [PreserveSig] int SetMute(int mute, IntPtr who); [PreserveSig] int GetMute(out int mute); }
    // The part of Windows behind the "Set Default" button of the Sound window.
    [ComImport, Guid("F8679F50-850A-41CF-9C72-430F290290C8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IPolicy {
        [PreserveSig] int B1(); [PreserveSig] int B2(); [PreserveSig] int B3(); [PreserveSig] int B4(); [PreserveSig] int B5(); [PreserveSig] int B6(); [PreserveSig] int B7(); [PreserveSig] int B8(); [PreserveSig] int B9(); [PreserveSig] int B10();
        [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role); [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string id, int visible); }
    [DllImport("ole32.dll")] static extern int PropVariantClear(ref Value value);
    static IDevices Open() { return (IDevices)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("BCDE0395-E52F-467C-8E3D-C4579291692E"))); }
    static IPolicy Policy() { return (IPolicy)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("870AF99C-171D-4F9E-AF0D-E63DF40C2BC9"))); }
    static string Text(IProperties from, string group, int number) { Key key = new Key(group, number); Value value; if (from.GetValue(ref key, out value) != 0) return ""; string text = value.Type == 31 ? Marshal.PtrToStringUni(value.Data) : ""; PropVariantClear(ref value); return text; }
    public static string DefaultId(int role) { IDevice device; string id; if (Open().GetDefaultAudioEndpoint(0, role, out device) != 0 || device == null || device.GetId(out id) != 0) return ""; return id; }
    public static List<MySoundDevice> All() {
        List<MySoundDevice> all = new List<MySoundDevice>(); IList list; int count; if (Open().EnumAudioEndpoints(0, 11, out list) != 0 || list.GetCount(out count) != 0) return all;
        string standard = DefaultId(1);
        for (int i = 0; i < count; i++) { IDevice device; if (list.Item(i, out device) != 0) continue; MySoundDevice one = new MySoundDevice(); device.GetId(out one.Id); device.GetState(out one.State); one.Default = one.Id == standard;
            IProperties from; if (device.OpenPropertyStore(0, out from) == 0) {
                one.Name = Text(from, "a45c254e-df1c-4efd-8020-67d146a850e0", 14); one.Bus = Text(from, "a45c254e-df1c-4efd-8020-67d146a850e0", 24);
                Key key = new Key("1da5d803-d492-4edd-8c23-e0c0ffee7f0e", 0); Value value; if (from.GetValue(ref key, out value) == 0 && value.Type == 19) one.Form = (int)(value.Data.ToInt64() & 0xffff); }
            all.Add(one); }
        return all; }
    // All of these return 0 when it worked.
    public static int Use(string id) { IPolicy policy = Policy(); int bad = 0; for (int role = 0; role < 3; role++) { int answer = policy.SetDefaultEndpoint(id, role); if (answer != 0) bad = answer; } return bad; }
    public static int Show(string id) { return Policy().SetEndpointVisibility(id, 1); }
    static IVolume Volume(string id) { IDevice device; if (Open().GetDevice(id, out device) != 0) return null; Guid what = new Guid("5CDF2C82-841E-4546-9722-0CF74078229A"); object part; if (device.Activate(ref what, 23, IntPtr.Zero, out part) != 0) return null; return (IVolume)part; }
    // Volume in percent, -1 when it is muted, -2 when it cannot be read.
    public static int Level(string id) { IVolume volume = Volume(id); if (volume == null) return -2; int mute; float level; if (volume.GetMute(out mute) != 0 || volume.GetLevel(out level) != 0) return -2; return mute != 0 ? -1 : (int)Math.Round(level * 100); }
    public static int SetLevel(string id, int percent) { IVolume volume = Volume(id); if (volume == null) return -1; volume.SetMute(0, IntPtr.Zero); return volume.SetLevel(percent / 100f, IntPtr.Zero); }
}
'@
}

function Test-MonitorSound($Device) { $Device.Form -eq 9 -or $Device.Name -match 'HDMI|DisplayPort' }

# What to do with the sound: 'none' (no monitor with sound), 'show' (it is turned off in Windows), 'use', 'already', or 'left' when
# another device was chosen by hand after the monitor had the sound once.
function Select-MonitorSound($Devices, [string[]]$Known) {
    $monitors = @($Devices | Where-Object { Test-MonitorSound $_ })
    $ready = @($monitors | Where-Object { $_.State -eq 1 })
    $what = 'none'; $device = $null
    if ($ready.Count) {
        $device = $ready[0]
        foreach ($one in $ready) { if ($one.Default) { $device = $one } }
        if ($device.Default) { $what = 'already' } elseif ($Known -contains $device.Id) { $what = 'left' } else { $what = 'use' }
    } elseif (@($monitors | Where-Object { $_.State -eq 2 }).Count) { $what = 'show'; $device = @($monitors | Where-Object { $_.State -eq 2 })[0] }
    New-Object PSObject -Property @{ What = $what; Device = $device }
}

# With a monitor the sound goes there too. Old Windows keeps playing on the laptop's own speakers. It is done once for each
# monitor, so a device that is chosen later by hand (Control Panel > Sound) stays. INSTALL starts from the beginning again.
function Use-MonitorSound([switch]$ReportOnly) {
    $lines = @()
    try {
        Add-SoundTools
        $known = @()
        if (Test-Path -LiteralPath $SoundMemory) { $known = @([IO.File]::ReadAllLines($SoundMemory)) }
        $pick = Select-MonitorSound ([MySound]::All()) $known
        if (-not $ReportOnly) {
            $outside = $false
            try { Start-ScreenWatch; $outside = [MyWatch]::Active() -match 'outside' } catch { }
            # The sound of a monitor appears some seconds after its picture.
            for ($i = 0; $i -lt 5 -and $outside -and $pick.What -eq 'none'; $i++) { Start-Sleep -Seconds 1; $pick = Select-MonitorSound ([MySound]::All()) $known }
            if ($pick.What -eq 'show') {
                $lines += "turned on in Windows: $($pick.Device.Name), result $([MySound]::Show($pick.Device.Id))"
                Start-Sleep -Seconds 2
                $pick = Select-MonitorSound ([MySound]::All()) $known
            }
            if ($pick.What -eq 'use') {
                $lines += "sound now on the monitor: result $([MySound]::Use($pick.Device.Id))"
                Start-Sleep -Milliseconds 500
            }
            if (@('use', 'already') -contains $pick.What) {
                $level = [MySound]::Level($pick.Device.Id)
                if ($known -notcontains $pick.Device.Id) {
                    if ($level -ge -1 -and $level -lt 20) { $lines += "it was silent ($level), now 60: result $([MySound]::SetLevel($pick.Device.Id, 60))" }
                    if ([MySound]::DefaultId(1) -eq $pick.Device.Id) { [IO.File]::WriteAllLines($SoundMemory, [string[]]($known + $pick.Device.Id)) }
                }
            }
            if ($pick.What -eq 'left') { $lines += 'another device was chosen by hand, so it stays' }
        }
        $list = @([MySound]::All())
        $states = @{ 1 = 'works'; 2 = 'turned off'; 8 = 'nothing plugged in' }
        foreach ($one in $list) {
            $mark = ''; if ($one.Default) { $mark = ' <- used now' }
            $lines += "$($one.Name) ($($one.Bus), kind $($one.Form)): $($states[$one.State]), volume $([MySound]::Level($one.Id))$mark"
        }
        # Only when the monitor has no sound: is the sound part of the graphics card there, and does it have a driver?
        if (-not @($list | Where-Object { (Test-MonitorSound $_) -and $_.State -eq 1 }).Count) {
            foreach ($part in @(Get-WmiObject Win32_PnPEntity -Filter "PNPDeviceID LIKE 'HDAUDIO%' OR Service='HDAudBus'")) { if ($part) { $lines += "part $($part.Name), code $($part.ConfigManagerErrorCode), $($part.PNPDeviceID)" } }
        }
    } catch { $lines += "sound problem: $($_.Exception.Message)" }
    try {
        $folder = Split-Path -Parent $SoundFile
        if (-not (Test-Path $folder)) { New-Item -ItemType Directory -Path $folder | Out-Null }
        [IO.File]::WriteAllLines($SoundFile, [string[]]$lines)
    } catch { }
}

# ---------- Picture ----------
# After the lid was moved and the screens changed: the monitor only, in the size as before. Returns the size of the screen like
# Use-BestScreen. $Screen: the size before. When this does not lead back to it, the long way of Use-BestScreen is taken.
function Restore-Picture($Screen) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $steps = @()
    $only = '^outside [0-9x]+$'
    $good = $false
    try {
        Add-ScreenTools
        Start-ScreenWatch
        $sound = ''
        try { Add-SoundTools; $sound = [MySound]::DefaultId(1) } catch { }
        for ($try = 1; $try -le 3 -and [MyWatch]::HasOutside(); $try++) {
            $lid = [MyWatch]::Lid
            $steps += "lid $lid"
            if ([MyWatch]::Active() -notmatch $only) { $steps += "monitor $([MyWatch]::UseOutside())" }
            for ($i = 0; $i -lt 12 -and [MyWatch]::Active() -notmatch $only; $i++) { Start-Sleep -Milliseconds 400 }
            Start-Sleep -Milliseconds 500
            $now = [MyScreen]::Now()
            if ($now[0] -ne $Screen[0] -or $now[1] -ne $Screen[1]) { $steps += "size $([MyScreen]::Set($Screen[0], $Screen[1], $Screen[2]))"; Start-Sleep -Milliseconds 700 }
            if ([MyWatch]::Lid -eq $lid) { break }
            [void](Wait-QuietScreen)   # the lid moved again in the meantime
        }
        try { [MyWatch]::Wake() } catch { }
        $now = [MyScreen]::Now()
        $good = [MyWatch]::Active() -match $only -and $now[0] -eq $Screen[0] -and $now[1] -eq $Screen[1] -and [Math]::Abs($now[2] - $Screen[2]) -le 1
        # The sound of the monitor goes away with its signal and comes back a little later.
        if ($good -and $sound) {
            for ($i = 0; $i -lt 10 -and [MySound]::DefaultId(1) -ne $sound; $i++) {
                if (@([MySound]::All() | Where-Object { $_.Id -eq $sound -and $_.State -eq 1 }).Count) { $steps += "sound $([MySound]::Use($sound))" }
                Start-Sleep -Milliseconds 400
            }
        }
        $steps += "now $([MyWatch]::Active()) $($now -join 'x')"
    } catch { $steps += $_.Exception.Message; $good = $false }
    Write-ScreenEvent "signal: $($steps -join ', '), good $good, $([int]$clock.Elapsed.TotalSeconds) s"
    if ($good) { return , $now }
    $now = Use-BestScreen
    Use-MonitorSound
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

# LIGHT_GAMES and LID_FIX in settings.txt: on, off, or auto = only before Windows 10.
function Test-Choice([string]$Setting, [Version]$Windows) {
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

# The logs of Moonlight that are there now. The newest one cannot be found by its time, because the clock of an old laptop jumps back.
function Get-MoonlightLogs([string]$Folder) {
    $logs = @{}
    foreach ($place in @([IO.Path]::GetTempPath(), $Folder)) { foreach ($file in @(Get-ChildItem -Path $place -Filter 'Moonlight-*.log' -ErrorAction SilentlyContinue)) { if ($file) { $logs[$file.FullName] = $file.LastWriteTimeUtc.Ticks } } }
    $logs
}

# The log that was not there before, or was written since then.
function Find-NewLog($Before, [string]$Folder) {
    $now = Get-MoonlightLogs $Folder
    foreach ($name in @($now.Keys)) { if (-not $Before.ContainsKey($name) -or $Before[$name] -ne $now[$name]) { return $name } }
}

# $Tail: only the last bytes, so a long log is quick to read.
function Read-OpenFile([string]$Path, [int]$Tail) {
    $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]([int][IO.FileShare]::ReadWrite -bor [int][IO.FileShare]::Delete))
    try {
        if ($Tail -and $stream.Length -gt $Tail) { [void]$stream.Seek(-$Tail, [IO.SeekOrigin]::End) }
        (New-Object IO.StreamReader($stream)).ReadToEnd()
    } finally { $stream.Close() }
}

function Write-PictureNumbers($Before, [string]$Folder) {
    try {
        $file = Find-NewLog $Before $Folder
        if (-not $file) { return }
        $line = Get-PictureNumbers (Read-OpenFile $file)
        if ($line) { Write-ScreenEvent $line }
    } catch { }
}

# How far Moonlight is: 'unknown' (no log), 'opening', 'picture', or 'ended' when it only shows a message about a lost connection.
function Get-StreamState($Before, [string]$Folder, [bool]$Picture) {
    try {
        $file = Find-NewLog $Before $Folder
        if (-not $file) { return 'unknown' }
        $tail = 0; if ($Picture) { $tail = 30000 }
        $text = Read-OpenFile $file $tail
        if ($text -match 'Connection terminated') { return 'ended' }
        if ($Picture -or $text -match 'Received first video packet') { return 'picture' }
        'opening'
    } catch { 'unknown' }
}

# Waits until Moonlight ends. Returns 'left' when the user closed it, 'lost' when the second Windows went off, 'lid' when the lid was
# moved, and 'screen' when the screens changed: then the picture must be opened again, or it stays dark or gets a wrong size.
# 'mode' means that a game or an internet program was opened or closed, so the picture is opened again in the other size.
# 'stuck' means that Moonlight is open but shows no picture (30 seconds), or only a message that the connection ended.
$script:repairs = @()
$script:dark = 0   # how often in a row no picture came
function Watch-Stream($Run, [string]$Address, [string]$Mode = 'desktop', $Before, [string]$Folder, [int]$Patience = 30) {
    $misses = 0; $other = 0; $picture = $false
    $start = $null; $good = $null; $last = $null; $odd = 0; $second = 0; $stuck = 0; $lid = -1; $ask = 0
    try { Start-ScreenWatch; $start = Read-Watch; $lid = $start.Lid } catch { }
    while (-not $Run.WaitForExit(1000)) {
        $second++
        if ($second -ge 8 -and (Read-Mode) -ne $Mode) { $other++ } else { $other = 0 }
        if ($other -ge 2) { Write-ScreenEvent "opening again for: $(Read-Mode)"; Close-Moonlight $Run; return 'mode' }
        if ($start) {
            $now = Read-Watch
            $sign = "$($now.State), lid $($now.Lid), power $($now.Power), changes $($now.Changes)"
            if ($now.Sleeps) { $sign += ", slept $($now.Sleeps) times" }
            if ($now.Locked) { $sign += ', locked' }
            if ($sign -ne $last) { Write-ScreenEvent $sign; $last = $sign }
            # Some seconds after the lid moved, the monitor itself says whether it still has a picture.
            if ($now.Lid -ne $lid) { $lid = $now.Lid; $ask = $second + 5 }
            if ($second -eq $ask) { Write-ScreenEvent "lid $lid, the monitor says: $([MyWatch]::Ask())" }
            if ($second -ge 8) {
                if (-not $good) { $good = $now; if ($start.State -match '^outside [0-9x]+$') { $good = $start } }   # not when the screens changed in these 8 seconds
                $why = Get-ScreenProblem $start $good $now
                if ($why) { $odd++ } else { $odd = 0 }
                if ($why -like 'the lid*') {
                    Write-ScreenEvent "$why, opening again"
                    try { $Run.Kill(); [void]$Run.WaitForExit(5000) } catch { }
                    [void](Wait-QuietScreen)   # Windows changes the screens itself when the lid opens
                    return 'lid'
                }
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
        if ($Before) {
            $state = Get-StreamState $Before $Folder $picture
            if ($state -eq 'picture' -and -not $picture) { $picture = $true; $script:dark = 0; Write-ScreenEvent "the picture is there after $second s" }
            # When the second Windows is turning off, the lines below see that it does not answer any more.
            if (($state -eq 'ended' -or ($state -eq 'opening' -and $second -ge $Patience)) -and (Test-Address $Address)) {
                $stuck++
                if ($stuck -eq 3) {
                    $script:dark++
                    # After 4 tries it does not help. Then the message of Moonlight stays, so that it can be read.
                    if ($script:dark -gt 4) { Write-ScreenEvent "no picture ($state), left as it is" }
                    else { Write-ScreenEvent "no picture ($state) after $second s, opening again"; Close-Moonlight $Run; return 'stuck' }
                }
            } else { $stuck = 0 }
        }
        if (Test-Address $Address) { $misses = 0 } else { $misses++ }
        if ($misses -ge 3) {
            # Moonlight may still show its "connection lost" message, so close it.
            try { $Run.Kill(); [void]$Run.WaitForExit(5000) } catch { }
            return 'lost'
        }
    }
    # Moonlight ended by itself because the lid was moved.
    if ($start) { $now = Read-Watch; if ($now.LidAge -lt 12 -and $second -ge 3) { Write-ScreenEvent 'Moonlight ended after the lid moved, opening again'; [void](Wait-QuietScreen); return 'lid' } }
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

# INSTALL starts this program from the USB stick. When the stick is pulled out, a program that still stands in its folder
# cannot start anything any more. So it moves to its own folder on this PC first.
[Environment]::CurrentDirectory = $here
Set-Location -LiteralPath $here

$settings  = Read-SettingsFile (Join-Path $here 'settings.txt')
$moonlight = Find-Moonlight
if (-not $moonlight) { Show-Message 'Moonlight is missing. Run INSTALL from the USB stick again.'; exit 1 }
$addresses = @($settings['VM_NAME'], $settings['VM_IP'])
$LightGames = Test-Choice $settings['LIGHT_GAMES'] ([Environment]::OSVersion.Version)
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
    if ($why -eq 'lid') { $screen = Restore-Picture $screen }
    elseif ($why -ne 'mode') { $screen = Use-BestScreen; Use-MonitorSound }   # a game changes nothing on the screens
    $mode = Read-Mode
    $folder = Split-Path -Parent $moonlight
    $before = Get-MoonlightLogs $folder
    Write-ScreenEvent "opening the second Windows, screen $($screen -join 'x'), $mode"
    $run = Start-Process -FilePath $moonlight -ArgumentList (Get-StreamArguments $address $screen $mode) -WorkingDirectory $folder -PassThru
    if (-not $stay) { exit 0 }
    $null = $run.Handle
    $why = Watch-Stream $run $address $mode $before $folder
    Write-PictureNumbers $before $folder
    Write-ScreenEvent "Moonlight ended: $why"
    if ($why -eq 'left') { exit 0 }
}
