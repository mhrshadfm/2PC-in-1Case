# A test for a laptop that turns its external monitor dark when the lid is closed. LID-TEST.cmd starts it.
# It stops two programs for a short time (Dell QuickSet and the AMD/ATI service "External Events Utility"), then tries six ways
# with the lid closed, one after the other. During each one it shows a large number on the monitor. When a picture comes back,
# the number tells which way works. At the end everything is set back and the second Windows opens again. Nothing stays changed.
# Without -Step it runs as the normal user and starts itself again as administrator, only for the service.
# Written for PowerShell 2.0. The results go to lid-test.txt and, like the other screen events, to the second Windows.
param([string]$Step, [string]$Words, [string]$Result, [switch]$PartsOnly)
$place = Split-Path -Parent $MyInvocation.MyCommand.Path
$justParts = [bool]$PartsOnly

$TextClose = "Close the lid of the laptop completely now and leave it closed for 2 minutes.`nKeep looking at this monitor, also when it gets dark.`nWhen a picture comes back, remember the first number that you see."
$TextHold  = "There is a picture!`nRemember this number. Do not open the lid yet."
$TextOpen  = "Finished.`nOpen the lid of the laptop."
$TextWait  = 'Please wait some seconds ...'
$TextAsk   = "While the lid was closed, what was the first number that you saw on the monitor?`nClick it or press it. If the monitor was dark all the time, press 0."
$TextNoLid = "This laptop does not tell Windows when its lid is closed.`nThe test was not done."

# What the answer means, for the page at the end and the window of LID-TEST.cmd.
function Get-Advice([string]$Answer) {
    if ($Answer -eq '1') { return "Number 1: it is enough to turn the two programs off.`nSet LID_FIX=on in %LOCALAPPDATA%\MyWindows\settings.txt, then run INSTALL.cmd again." }
    if ($Answer -match '^[2-6]$') { return "Number ${Answer}: this way brings the picture back, but 2PCin1Case does not do it by itself yet.`nPlease report it on GitHub with the lines of lid-test-$env:COMPUTERNAME.txt." }
    if ($Answer -eq '0') { return "None of the six ways helped on this laptop.`nKeep the lid open, or report it on GitHub with the lines of lid-test-$env:COMPUTERNAME.txt." }
    'There was no answer, so nothing is known. Nothing was changed. You can start LID-TEST.cmd again.'
}

function Add-LidTools {
    if ('LidTools' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices;
public static class LidTools {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Physical { public IntPtr Handle; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string Name; }
    [DllImport("user32.dll")] static extern IntPtr GetDesktopWindow();
    [DllImport("user32.dll")] static extern IntPtr MonitorFromWindow(IntPtr window, int flags);
    [DllImport("user32.dll")] static extern bool SendNotifyMessageW(IntPtr window, int message, IntPtr first, IntPtr second);
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Mode {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Device; public short V1, V2, Size, Extra; public int Fields, X, Y, Turn, Fixed;
        public short C1, C2, C3, C4, C5; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string Form; public short Log; public int Bits, Width, Height, Flags, Hz;
        public int I1, I2, I3, I4, I5, I6, I7, I8; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettingsW(string device, int number, ref Mode mode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsW(ref Mode mode, int flags);
    [DllImport("user32.dll")] static extern int SetDisplayConfig(uint paths, IntPtr path, uint modes, IntPtr mode, uint flags);
    // Sets the size also when it is the same as before, only for now. 0 means it worked.
    public static int Quick(int width, int height, int hz) {
        Mode m = new Mode(); m.Size = (short)Marshal.SizeOf(typeof(Mode)); if (!EnumDisplaySettingsW(null, -1, ref m)) return -100;
        m.Width = width; m.Height = height; m.Hz = hz; m.Bits = 32; m.Fields = 0x40000 | 0x80000 | 0x100000 | 0x400000; return ChangeDisplaySettingsW(ref m, 0x40000000); }
    // 1 = the laptop's own screen only, 8 = the monitor only, also when Windows thinks that nothing changed. 0 means it worked.
    public static int Force(int which) { return SetDisplayConfig(0, IntPtr.Zero, 0, IntPtr.Zero, (uint)(0x80 | 0x100 | which)); }
    [DllImport("dxva2.dll")] static extern bool GetNumberOfPhysicalMonitorsFromHMONITOR(IntPtr monitor, out uint count);
    [DllImport("dxva2.dll", CharSet = CharSet.Unicode)] static extern bool GetPhysicalMonitorsFromHMONITOR(IntPtr monitor, uint count, [Out] Physical[] list);
    [DllImport("dxva2.dll")] static extern bool DestroyPhysicalMonitor(IntPtr monitor);
    [DllImport("dxva2.dll")] static extern bool GetVCPFeatureAndVCPFeatureReply(IntPtr monitor, byte code, IntPtr type, out uint now, out uint max);
    static string One(IntPtr monitor, byte code) { uint now, max; for (int i = 0; i < 2; i++) if (GetVCPFeatureAndVCPFeatureReply(monitor, code, IntPtr.Zero, out now, out max)) return now.ToString(); return "-"; }
    // Asks the monitor itself through the cable: D6 = 1 on, 2 to 5 off; AE = pictures per second x 100. "-" = no answer.
    public static string Ask() {
        IntPtr screen = MonitorFromWindow(GetDesktopWindow(), 1); uint count;
        if (!GetNumberOfPhysicalMonitorsFromHMONITOR(screen, out count) || count == 0) return "none";
        Physical[] list = new Physical[count]; if (!GetPhysicalMonitorsFromHMONITOR(screen, count, list)) return "not readable";
        string text = ""; foreach (Physical p in list) { text += "D6 " + One(p.Handle, 0xD6) + " AE " + One(p.Handle, 0xAE) + " "; DestroyPhysicalMonitor(p.Handle); }
        return text.Trim(); }
    public static void Dark() { SendNotifyMessageW((IntPtr)0xffff, 0x112, (IntPtr)0xF170, (IntPtr)2); }
}
'@
}

# Runs in a separate program, so that a problem inside the old graphics driver cannot stop the test.
# list: every screen the driver knows. force / free: the driver takes this screen as plugged in / decides itself again.
function Add-AmdTools {
    if ('AmdLid' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class AmdLid {
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate IntPtr Memory(int size);
    static Memory give = delegate(int size) { return Marshal.AllocHGlobal(size); };
    const string Driver = "atiadlxx.dll"; const CallingConvention C = CallingConvention.Cdecl;
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Main_Control_Create(Memory give, int onlyConnected);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Main_Control_Destroy();
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Adapter_NumberOfAdapters_Get(ref int count);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_DisplayInfo_Get(int adapter, ref int count, ref IntPtr list, int detect);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_ForcibleDisplay_Get(int adapter, int display, ref int status);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_ForcibleDisplay_Set(int adapter, int display, int status);
    // Each line: adapter, screen, type (2 = the laptop's own), connection, 1 = plugged in + 2 = in use, name.
    public static List<string> Read(int detect) {
        List<string> lines = new List<string>(); int adapters = 0; ADL_Adapter_NumberOfAdapters_Get(ref adapters);
        for (int a = 0; a < adapters && a < 64; a++) {
            int count = 0; IntPtr list = IntPtr.Zero;
            if (ADL_Display_DisplayInfo_Get(a, ref count, ref list, detect) != 0 || list == IntPtr.Zero) continue;
            for (int i = 0; i < count && i < 32; i++) {
                IntPtr one = new IntPtr(list.ToInt64() + 552 * i); if (Marshal.ReadInt32(one, 8) != a) continue;
                lines.Add(a + " " + Marshal.ReadInt32(one, 0) + " " + Marshal.ReadInt32(one, 532) + " " + Marshal.ReadInt32(one, 540) + " " + (Marshal.ReadInt32(one, 548) & 3) + " " + Marshal.PtrToStringAnsi(new IntPtr(one.ToInt64() + 20)).Trim()); }
            Marshal.FreeHGlobal(list); }
        return lines; }
    public static List<string> Run(string what, int adapter, int display) {
        List<string> lines = new List<string>(); int code = ADL_Main_Control_Create(give, 1);
        if (code != 0) { lines.Add("driver code " + code); return lines; }
        try {
            if (what == "list") return Read(0);
            int was = -1; int got = ADL_Display_ForcibleDisplay_Get(adapter, display, ref was);
            int set = ADL_Display_ForcibleDisplay_Set(adapter, display, what == "force" ? 1 : 0);
            lines.Add(what + ": was " + was + " (" + got + "), result " + set);
            foreach (string line in Read(1)) lines.Add(line);
        } finally { ADL_Main_Control_Destroy(); }
        return lines; }
}
'@
}

if ($Step -eq 'amd') {
    try {
        Add-AmdTools
        $w = @($Words -split ',')
        $lines = [AmdLid]::Run($w[0], [int]$w[1], [int]$w[2])
    } catch { $problem = $_.Exception; while ($problem.InnerException) { $problem = $problem.InnerException }; $lines = @($problem.Message -replace '\s+', ' ') }
    [IO.File]::WriteAllLines($Result, [string[]]@($lines))
    exit 0
}

$PowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

# The first part, as the normal user.
if (-not $Step -and -not $justParts) {
    $home2 = Join-Path $env:LOCALAPPDATA 'MyWindows'
    $copy = Join-Path $home2 'lid-test.ps1'
    $report = Join-Path $home2 'lid-test.txt'
    if (-not (Test-Path (Join-Path $home2 'play.ps1'))) { Write-Host 'My Windows is not installed here. Run INSTALL.cmd first.' -ForegroundColor Yellow; exit 1 }
    Copy-Item -LiteralPath (Join-Path $place 'lid-test.ps1') $copy -Force
    [IO.File]::Delete($report)
    [Environment]::CurrentDirectory = $home2   # the stick may be pulled out
    Set-Location -LiteralPath $home2
    Write-Host 'The lid test starts. Choose Yes if Windows asks, then read the text on the monitor.' -ForegroundColor Cyan
    $file = [regex]::Escape((Join-Path $home2 'play.ps1'))
    foreach ($one in @(Get-WmiObject Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_ -and $_.CommandLine -match $file })) { Stop-Process -Id $one.ProcessId -Force -ErrorAction SilentlyContinue }
    Get-Process Moonlight -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    $quick = @(Get-WmiObject Win32_Process -Filter "Name='quickset.exe'" | Where-Object { $_ -and $_.ExecutablePath } | ForEach-Object { $_.ExecutablePath })
    Get-Process quickset -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    try {
        $run = Start-Process -FilePath $PowerShell -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -Step run -Words "quickset stopped {1}"' -f $copy, $quick.Count) -Verb RunAs -PassThru -ErrorAction Stop
        $run.WaitForExit()
    } catch { Write-Host "The test did not start: $($_.Exception.Message)" -ForegroundColor Yellow }
    foreach ($path in $quick) { try { Start-Process -FilePath $path } catch { } }
    try { Copy-Item $report (Join-Path (Split-Path -Parent $place) "lid-test-$env:COMPUTERNAME.txt") -Force -ErrorAction Stop } catch { }
    $answer = ''
    if (Test-Path $report) { foreach ($line in [IO.File]::ReadAllLines($report)) { if ($line -match 'ANSWER: (\w+)$') { $answer = $matches[1] } } }
    Write-Host (Get-Advice $answer) -ForegroundColor Green
    Write-Host 'The test is finished. My Windows opens again now.'
    $link = Join-Path ([Environment]::GetFolderPath('Desktop')) 'My Windows.lnk'
    if (Test-Path $link) { Start-Process $link }
    exit 0
}

. (Join-Path $place 'play.ps1') -FunctionsOnly

function Write-Test([string]$Text) {
    $short = $Text; if ($short.Length -gt 420) { $short = $short.Substring(0, 420) }   # longer lines do not fit into the message of usb.ps1
    Write-ScreenEvent "lid test: $short"
    try { [IO.File]::AppendAllText((Join-Path $place 'lid-test.txt'), "$(Get-Date -Format 'MM-dd HH:mm:ss') $Text`r`n") } catch { }
}

# The page over the whole monitor: a large number, a text below it, and buttons 0 to 6 for the question at the end.
function New-Page {
    $form = New-Object System.Windows.Forms.Form
    $form.FormBorderStyle = 'None'; $form.StartPosition = 'Manual'; $form.TopMost = $true; $form.KeyPreview = $true; $form.ShowInTaskbar = $false
    $form.BackColor = [System.Drawing.Color]::FromArgb(20, 60, 140); $form.ForeColor = [System.Drawing.Color]::White
    $big = New-Object System.Windows.Forms.Label
    $big.Name = 'big'; $big.Dock = 'Fill'; $big.TextAlign = 'MiddleCenter'; $big.Font = New-Object System.Drawing.Font('Arial', 260, [System.Drawing.FontStyle]::Bold)
    $small = New-Object System.Windows.Forms.Label
    $small.Name = 'small'; $small.Dock = 'Bottom'; $small.Height = 330; $small.TextAlign = 'MiddleCenter'; $small.Font = New-Object System.Drawing.Font('Segoe UI', 24)
    $row = New-Object System.Windows.Forms.FlowLayoutPanel
    $row.Name = 'row'; $row.Dock = 'Bottom'; $row.Height = 130; $row.Visible = $false
    foreach ($n in 0..6) {
        $button = New-Object System.Windows.Forms.Button
        $button.Text = "$n"; $button.TabStop = $false; $button.Size = New-Object System.Drawing.Size(130, 110); $button.Font = New-Object System.Drawing.Font('Arial', 36); $button.ForeColor = [System.Drawing.Color]::Black; $button.BackColor = [System.Drawing.Color]::White
        $button.Add_Click({ $this.FindForm().Tag = $this.Text })
        $row.Controls.Add($button)
    }
    $form.Controls.AddRange(@($big, $small, $row))
    $form.Add_KeyDown({ $key = "$($_.KeyCode)"; if ($key -match '^(D|NumPad)([0-6])$') { $this.Tag = $matches[2] } elseif ($key -eq 'Escape') { $this.Tag = 'stop' } })
    $form
}

function Set-Page($Form, [string]$Big, [string]$Small, [switch]$Question) {
    $Form.Controls['big'].Text = $Big
    $Form.Controls['small'].Text = $Small
    $Form.Controls['row'].Visible = [bool]$Question
    $colours = @(@(20, 60, 140), @(150, 40, 40), @(20, 110, 50), @(110, 40, 130), @(160, 90, 0), @(0, 110, 120), @(90, 90, 20))
    $c = $colours[0]; if ($Big -match '^[1-6]$') { $c = $colours[[int]$Big] }
    $Form.BackColor = [System.Drawing.Color]::FromArgb($c[0], $c[1], $c[2])
    $Form.Tag = $null
}

# Waits and keeps the page alive in the size of the screen. Ends earlier when the lid gets the value $Lid or when there is an answer.
function Wait-Page($Form, [double]$Seconds, [int]$Lid = -9, [switch]$Answer) {
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($clock.Elapsed.TotalSeconds -lt $Seconds) {
        $size = [System.Windows.Forms.SystemInformation]::PrimaryMonitorSize
        if ($Form.Width -ne $size.Width -or $Form.Height -ne $size.Height -or $Form.Left -ne 0 -or $Form.Top -ne 0) { $Form.SetBounds(0, 0, $size.Width, $size.Height) }
        [System.Windows.Forms.Application]::DoEvents()
        if ([MyWatch]::Lid -eq $Lid) { return }
        if ($Answer -and $Form.Tag) { return }
        Start-Sleep -Milliseconds 100
    }
}

# Asks the graphics driver in a separate program, at most 20 seconds.
function Invoke-Amd($Form, [string]$What) {
    $file = Join-Path $place 'lid-amd.txt'
    [IO.File]::Delete($file)
    $run = Start-Process -FilePath $PowerShell -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "{0}" -Step amd -Words "{1}" -Result "{2}"' -f (Join-Path $place 'lid-test.ps1'), $What, $file) -WindowStyle Hidden -PassThru
    $null = $run.Handle
    for ($i = 0; $i -lt 100 -and -not $run.HasExited; $i++) { Wait-Page $Form 0.2 }
    if (-not $run.HasExited) { try { $run.Kill() } catch { }; return 'no answer in 20 s' }
    if (Test-Path $file) { [IO.File]::ReadAllLines($file); [IO.File]::Delete($file) } else { "ended with code $($run.ExitCode)" }
}

# One way to get the picture back. Returns what it did, with the results of Windows (0 = accepted).
function Start-Way($Form, [int]$Number, $Screen, [string]$Display) {
    switch ($Number) {
        1 { 'programs stopped only' }
        2 { [LidTools]::Dark(); Wait-Page $Form 2.5; [MyWatch]::Wake(); 'monitor off and on' }
        3 { "1280x720: $([LidTools]::Quick(1280, 720, 60))" }
        4 { "$($Screen -join 'x'): $([LidTools]::Quick($Screen[0], $Screen[1], $Screen[2]))" }
        5 {
            if ($Display) { "driver $((@(Invoke-Amd $Form "force,$Display") -join ' / '))" } else { 'driver: no screen known' }
            "monitor only $([LidTools]::Force(8))"
            Wait-Page $Form 1.5
            "$($Screen -join 'x'): $([LidTools]::Quick($Screen[0], $Screen[1], $Screen[2]))"
        }
        6 {
            "laptop only $([LidTools]::Force(1))"
            Wait-Page $Form 1.5
            "monitor only $([LidTools]::Force(8))"
            Wait-Page $Form 2
            $modes = @([MyScreen]::All())
            $best = $null
            foreach ($m in $modes) { if ($m[2] -ge 50 -and $m[2] -le 75 -and (-not $best -or $m[0] * $m[1] -gt $best[0] * $best[1])) { $best = $m } }
            if ($best) { "largest of $($modes.Count), $($best -join 'x'): $([LidTools]::Quick($best[0], $best[1], $best[2]))" }
        }
    }
}

function Start-LidTest([string]$Note, [double]$Hold = 10, [double]$Patience = 300) {
    $form = $null; $display = ''; $forced = $false; $services = @()
    try {
        Add-ScreenTools; Start-ScreenWatch; Add-LidTools
        $screen = [MyScreen]::Now()
        $form = New-Page
        Set-Page $form '' $TextWait
        $form.Show(); $form.Activate()
        Wait-Page $form 0.5
        $list = @(Invoke-Amd $form 'list,0,0')
        foreach ($line in $list) { if (-not $display -and $line -match '^(\d+) (\d+) ([013-9]) \d+ 3 ') { $display = "$($matches[1]),$($matches[2])" } }
        Write-Test "start, $Note, screen $($screen -join 'x'), $([MyWatch]::Active()), lid $([MyWatch]::Lid), monitor $([LidTools]::Ask()), driver $($list -join ' / ')"
        foreach ($service in @(Get-Service | Where-Object { $_.DisplayName -match 'External Events? Utility' -and $_.Status -eq 'Running' })) {
            $services += $service.Name
            try { Stop-Service -Name $service.Name -Force -ErrorAction Stop } catch { Write-Test "service: $($_.Exception.Message)" }
        }
        Get-Process atieclxx -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
        Write-Test "services stopped: $($services -join ', '), still running: $(@(Get-Process atieclxx, atiesrxx, quickset -ErrorAction SilentlyContinue | ForEach-Object { $_.ProcessName }) -join ', ')"
        if ([MyWatch]::Lid -lt 0) { Write-Test 'Windows says nothing about the lid'; Set-Page $form '' $TextNoLid; Wait-Page $form 15; return }

        Set-Page $form '' $TextClose
        $form.Activate()
        Wait-Page $form $Patience 0 -Answer
        if ([MyWatch]::Lid -ne 0) { Write-Test 'the lid was not closed'; return }
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $last = 0
        foreach ($number in 1..6) {
            if ([MyWatch]::Lid -ne 0) { break }
            $last = $number
            Set-Page $form "$number" $TextHold
            Wait-Page $form 0.3
            if ($number -eq 5 -and $display) { $forced = $true }
            $did = @(Start-Way $form $number $screen $display) -join ', '
            Wait-Page $form $Hold 1
            Write-Test "$number after $([int]$clock.Elapsed.TotalSeconds) s: $did; now $([MyWatch]::Active()), $([MyScreen]::Now() -join 'x'), lid $([MyWatch]::Lid), monitor $([LidTools]::Ask())"
        }
        if ([MyWatch]::Lid -eq 0) { Set-Page $form '' $TextOpen; Wait-Page $form $Patience 1 }
        Write-Test "the lid was open again after $([int]$clock.Elapsed.TotalSeconds) s, last number $last"

        Set-Page $form '' $TextWait
        Wait-Page $form 0.3
        if ($forced) { $forced = $false; Write-Test "driver $((@(Invoke-Amd $form "free,$display") -join ' / '))" }
        [void](Wait-QuietScreen)
        [void](Restore-Picture $screen)
        Set-Page $form '?' $TextAsk -Question
        $form.Activate()
        Wait-Page $form 180 -Answer
        $answer = 'none'; if ($form.Tag) { $answer = $form.Tag }
        Write-Test "ANSWER: $answer"
        Set-Page $form '' "$(Get-Advice $answer)`nThis page closes by itself."
        Wait-Page $form 20 -Answer
    } catch { Write-Test "problem: $($_.Exception.Message -replace '\s+', ' ')" }
    finally {
        if ($forced) { try { [void](Invoke-Amd $form "free,$display") } catch { } }
        foreach ($name in $services) { try { Start-Service -Name $name -ErrorAction Stop } catch { Write-Test "service: $($_.Exception.Message)" } }
        if ($form) { $form.Dispose() }
        Write-Test 'end'
    }
}

if ($justParts) { return }
[Environment]::CurrentDirectory = $place
Set-Location -LiteralPath $place
Start-LidTest $Words
