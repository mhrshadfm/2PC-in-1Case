# Plays a second PC with a pretend monitor, lid, sound and Moonlight, and checks what play.ps1 and lid-test.ps1 do with them.
# Run-Tests.ps1 starts every case on a hidden desktop. One case by hand:
#   powershell -ExecutionPolicy Bypass -File tests\Run-Hidden.ps1 -Script tests\Simulate-SecondPC.ps1 -Each stay
# The pretend parts have the same names as the real ones, so the scripts use them and nothing on this PC changes.
param([string]$Case)
$second = Join-Path (Split-Path $PSScriptRoot) 'For the second PC\files'
$place = Join-Path $env:TEMP "2pcin1case-test-$PID-$Case"
[void][IO.Directory]::CreateDirectory("$place\MyWindows")
$env:ProgramData = $place   # the reports go there

Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Threading;
public static class Sim {
    public static string State = "outside 1920x1080", Log = ""; public static int[] Mode = { 1920, 1080, 60 }; public static bool Monitor = true, Stuck = false;
    // After some seconds the lid is closed (0) or opened (1). When the screens change, Windows also turns the laptop's own screen on.
    public static void Plan(double seconds, int lid, bool change) {
        Thread t = new Thread(delegate() { Thread.Sleep((int)(seconds * 1000)); Move(lid, change); }); t.IsBackground = true; t.Start(); }
    public static void Move(int lid, bool change) {
        if (lid == 0) MyWatch.Closings++; else MyWatch.Openings++; MyWatch.Lid = lid;
        if (change) { MyWatch.Changes++; State = "outside 1366x768, inside 1366x768"; Mode = new int[] { 1366, 768, 60 }; } }
}
public static class MyWatch {
    public static volatile int Lid = 1, Power = 1, Changes = 0, Closings = 0, Openings = 0, LidTime = 0, Sleeps = 0, Locked = 0;
    public static void Begin() { } public static string Active() { return Sim.State; } public static bool HasOutside() { return Sim.Monitor; }
    public static void Wake() { Sim.Log += "wake "; } public static string Ask() { return "on 6000"; }
    public static int UseOutside() { Sim.Log += "use "; if (!Sim.Stuck) Sim.State = "outside 1920x1080"; return Sim.Stuck ? 31 : 0; }
}
public static class MyScreen {
    public static int[] Now() { return Sim.Mode; } public static List<int[]> All() { List<int[]> l = new List<int[]>(); l.Add(new int[] { 1920, 1080, 60 }); l.Add(new int[] { 1024, 768, 60 }); return l; }
    public static int Set(int w, int h, int z) { Sim.Log += "set "; if (Sim.Stuck) return -2; Sim.Mode = new int[] { w, h, z }; return 0; }
}
public class PretendDevice { public string Id = "", Name = ""; public int State = 1, Form = 9; public bool Default; }
public static class MySound { public static string DefaultId(int role) { return "monitor"; } public static List<PretendDevice> All() { return new List<PretendDevice>(); } public static int Use(string id) { return 0; } }
public static class LidTools {
    public static string Ask() { return MyWatch.Lid == 0 ? "D6 - AE -" : "D6 1 AE 6000"; } public static void Dark() { Sim.Log += "dark "; }
    public static int Quick(int w, int h, int z) { Sim.Log += w + "x" + h + " "; Sim.Mode = new int[] { w, h, z }; return 0; }
    public static int Force(int which) { Sim.Log += "force" + which + " "; Sim.State = "outside 1024x768"; Sim.Mode = new int[] { 1024, 768, 60 }; return 0; }
}
'@

function Tell([string]$Name, [bool]$Ok, [string]$More) { "$(if ($Ok) { 'ok ' } else { 'BAD' }) $Name [$More]" }

if ('full', 'early', 'never' -contains $Case) {
    # lid-test.ps1 with play.ps1 next to it, as on the second PC.
    foreach ($name in 'play.ps1', 'lid-test.ps1') { [IO.File]::Copy((Join-Path $second $name), (Join-Path $place $name), $true) }
    . (Join-Path $place 'lid-test.ps1') -PartsOnly
    # No real service, no real graphics driver, and somebody who presses 3 at the question.
    function Get-Service { } ; function Stop-Service { throw 'not in a test' } ; function Start-Service { throw 'not in a test' } ; function Get-Process { }
    $script:driver = @()
    function Invoke-Amd($Form, [string]$What) { $script:driver += $What; if ($What -like 'list*') { '0 0 2 0 1 Laptop'; '0 5 3 10 3 Monitor' } else { "$What ok" } }
    $wait = (Get-Item function:Wait-Page).ScriptBlock
    function Wait-Page($Form, [double]$Seconds, [int]$Lid = -9, [switch]$Answer) {
        if ($Seconds -eq 180) { $Form.Controls['row'].Controls[3].PerformClick() }
        if ($Seconds -eq 20) { $Seconds = 0.5 }
        & $wait $Form $Seconds $Lid -Answer:$Answer
    }
} else { . (Join-Path $second 'play.ps1') -FunctionsOnly }
function Use-BestScreen { [Sim]::Log += 'LONGWAY '; , @(1366, 768, 60) }
function Use-MonitorSound { }

# A program that stays open for some seconds, instead of Moonlight, and the log that Moonlight would write.
function Start-Pretend([int]$Seconds) {
    $run = Start-Process "$env:SystemRoot\System32\PING.EXE" -ArgumentList "-n $($Seconds + 1) 127.0.0.1" -WindowStyle Hidden -PassThru
    $null = $run.Handle
    $run
}
function Watch([int]$Seconds, [string]$Log, [string]$Mode = 'desktop') {
    $before = Get-MoonlightLogs $place
    $run = Start-Pretend $Seconds
    [IO.File]::WriteAllText("$place\Moonlight-$PID.log", $Log)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $answer = Watch-Stream $run 'pretend' $Mode $before $place 4
    $script:took = [int]$clock.Elapsed.TotalSeconds
    if (-not $run.HasExited) { $run.Kill(); $answer = "$answer, but Moonlight is still open" }
    $answer
}
$there = 'Received first video packet after 5 ms'
$script:up = $true
function Test-Address([string]$Address, [int]$Port) { $script:up }

try {
    switch ($Case) {
        # ----- Restore-Picture, after the lid was moved
        'closed' { [MyWatch]::Lid = 0; $s = Restore-Picture @(1920, 1080, 60); Tell 'the lid is closed and the picture is fine: nothing is changed' ($s[0] -eq 1920 -and [Sim]::Log -eq 'wake ') ([Sim]::Log) }
        'opened' { [Sim]::Move(1, $true); $s = Restore-Picture @(1920, 1080, 60); Tell 'the lid was opened: the monitor gets its size back' ($s[0] -eq 1920 -and [Sim]::Log -eq 'use set wake ') ([Sim]::Log) }
        'refused' { [Sim]::Move(1, $true); [Sim]::Stuck = $true; [void](Restore-Picture @(1920, 1080, 60)); Tell 'the graphics driver refuses: the long way is used' ([Sim]::Log -match 'LONGWAY') ([Sim]::Log) }
        'alone' { [Sim]::Monitor = $false; [Sim]::State = 'inside 1366x768'; [Sim]::Mode = @(1366, 768, 60); [void](Restore-Picture @(1366, 768, 60)); Tell 'no monitor: only the long way' ([Sim]::Log -eq 'wake LONGWAY ') ([Sim]::Log) }
        # ----- Watch-Stream, while the second Windows is shown
        'stay' { [Sim]::Plan(9, 0, $false); [Sim]::Plan(13, 1, $false); $w = Watch 18 $there; Tell 'the lid is moved and no screen changes: Moonlight stays open' ($w -eq 'left' -and $took -ge 17) "$w after $took s" }
        'lid' { [Sim]::Plan(9, 0, $false); [Sim]::Plan(11, 1, $true); $w = Watch 50 $there; Tell 'opening the lid changes the screens: opened again' ($w -eq 'lid' -and $took -lt 25) "$w after $took s" }
        'dark' { $w = Watch 50 'Starting RTSP handshake...'; Tell 'no picture comes: opened again' ($w -eq 'stuck' -and $took -lt 30) "$w after $took s" }
        'ended' { $w = Watch 50 "$there`nConnection terminated: -1"; Tell 'only a message about a lost connection: opened again' ($w -eq 'stuck' -and $took -lt 30) "$w after $took s" }
        'off' { $script:up = $false; $w = Watch 50 "$there`nConnection terminated: 0"; Tell 'the second Windows was shut down' ($w -eq 'lost' -and $took -lt 30) "$w after $took s" }
        'game' { [IO.File]::WriteAllText($ModeFile, 'game|1600x900x60|20000'); $w = Watch 50 $there; Tell 'a game was opened: opened again with the lighter picture' ($w -eq 'mode' -and (Read-Mode) -like 'game*' -and $took -lt 25) "$w after $took s" }
        # ----- lid-test.ps1
        'full' { [Sim]::Plan(4, 0, $false); [Sim]::Plan(31, 1, $true); Start-LidTest 'test' 2 60
            $text = [IO.File]::ReadAllText("$place\lid-test.txt")
            Tell 'lid test: six ways, the question, and the driver is free again' ($text -match '(?s) 1 after .* 6 after .*ANSWER: 3' -and $script:driver -contains 'force,0,5' -and $script:driver[-1] -eq 'free,0,5' -and [Sim]::State -eq 'outside 1920x1080') "$($script:driver -join ' / '), $([Sim]::State)" }
        'early' { [Sim]::Plan(3, 0, $false); [Sim]::Plan(7, 1, $true); Start-LidTest 'test' 2 60
            $text = [IO.File]::ReadAllText("$place\lid-test.txt")
            Tell 'lid test: the lid is opened too early, it stops there' ($text -match 'ANSWER: 3' -and $text -notmatch ' 5 after ' -and $script:driver -notmatch 'force') "$($script:driver -join ' / ')" }
        'never' { Start-LidTest 'test' 1 3
            $text = [IO.File]::ReadAllText("$place\lid-test.txt")
            Tell 'lid test: the lid is never closed, nothing is tried' ($text -match 'the lid was not closed' -and $text -notmatch 'ANSWER' -and -not [Sim]::Log) "$([Sim]::Log)" }
        default { Tell "there is no case '$Case'" $false '' }
    }
} catch { Tell $Case $false "$($_.Exception.Message), line $($_.InvocationInfo.ScriptLineNumber)" }
finally { try { [IO.Directory]::Delete($place, $true) } catch { } }
