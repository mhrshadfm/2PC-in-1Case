# Runs a script on a desktop of its own that is never shown, so a test of windows does not disturb the person at this PC.
# Example: powershell -ExecutionPolicy Bypass -File tests\Run-Hidden.ps1 -Script tests\Simulate-SecondPC.ps1 -Each full,early
# -Each: the script is started once for each of these words, all at the same time. -Bits 32: like an old second PC.
# -Seconds: after this time a script that still runs is ended. Returns for each word how it ended and what it wrote.
param([Parameter(Mandatory = $true)][string]$Script, [string[]]$Each = @(''), [int]$Seconds = 90, [ValidateSet(32, 64)][int]$Bits = 32)

if (-not ('HiddenDesktop' -as [type])) {
    Add-Type -TypeDefinition @'
using System; using System.IO; using System.Text; using System.ComponentModel; using System.Runtime.InteropServices;
public class HiddenRun { public IntPtr Process; public int Id; }
public static class HiddenDesktop {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct Startup { public int Size; public string R1, Desktop, Title; public int X, Y, W, H, CW, CH, Fill, Flags; public short Show, R2; public IntPtr R3, In, Out, Error; }
    [StructLayout(LayoutKind.Sequential)] struct Result { public IntPtr Process, Thread; public int ProcessId, ThreadId; }
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr CreateDesktopW(string name, IntPtr a, IntPtr b, int flags, uint access, IntPtr security);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool CreateProcessW(string file, StringBuilder command, IntPtr a, IntPtr b, bool inherit, int flags, IntPtr environment, string folder, ref Startup start, out Result result);
    [DllImport("kernel32.dll")] static extern int WaitForSingleObject(IntPtr handle, int milliseconds);
    [DllImport("kernel32.dll")] static extern bool TerminateProcess(IntPtr handle, int code);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    static string name = "2PCin1Case-test-" + System.Diagnostics.Process.GetCurrentProcess().Id;
    static IntPtr desktop = IntPtr.Zero;   // it disappears when this program ends
    public static HiddenRun Start(string command, string output) {
        if (desktop == IntPtr.Zero) desktop = CreateDesktopW(name, IntPtr.Zero, IntPtr.Zero, 0, 0x10000000, IntPtr.Zero);
        if (desktop == IntPtr.Zero) throw new Win32Exception(Marshal.GetLastWin32Error());
        using (FileStream file = new FileStream(output, FileMode.Create, FileAccess.Write, FileShare.ReadWrite | FileShare.Inheritable)) {
            Startup start = new Startup(); start.Size = Marshal.SizeOf(typeof(Startup)); start.Desktop = "winsta0\\" + name; start.Flags = 0x100;
            start.Out = start.Error = file.SafeFileHandle.DangerousGetHandle(); Result result;
            if (!CreateProcessW(null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, true, 0x08000000, IntPtr.Zero, null, ref start, out result)) throw new Win32Exception(Marshal.GetLastWin32Error());
            CloseHandle(result.Thread);
            HiddenRun run = new HiddenRun(); run.Process = result.Process; run.Id = result.ProcessId; return run; } }
    // True when it ended by itself in this time. Otherwise it is ended now.
    public static bool Wait(HiddenRun run, int milliseconds) {
        bool ended = WaitForSingleObject(run.Process, milliseconds) == 0;
        if (!ended) TerminateProcess(run.Process, 1);
        CloseHandle(run.Process); return ended; }
}
'@
}

$folder = if ($Bits -eq 32 -and (Test-Path "$env:SystemRoot\SysWOW64")) { 'SysWOW64' } else { 'System32' }
$program = "$env:SystemRoot\$folder\WindowsPowerShell\v1.0\powershell.exe"
$path = (Resolve-Path -LiteralPath $Script).ProviderPath
$Each = @($Each | ForEach-Object { $_ -split ',' })   # "-File" gives all words as one text
$until = (Get-Date).AddSeconds($Seconds)
$runs = @(foreach ($word in $Each) {
    $output = Join-Path $env:TEMP "2pcin1case-hidden-$PID-$([guid]::NewGuid().ToString('N')).txt"
    [pscustomobject]@{ Word = $word; Output = $output; Run = [HiddenDesktop]::Start("`"$program`" -NoProfile -ExecutionPolicy Bypass -File `"$path`" $word", $output) }
})
foreach ($run in $runs) {
    $ended = [HiddenDesktop]::Wait($run.Run, [math]::Max(0, [int]($until - (Get-Date)).TotalMilliseconds))
    [pscustomobject]@{ Word = $run.Word; Ended = $ended; Text = [IO.File]::ReadAllText($run.Output).Trim() }
    try { [IO.File]::Delete($run.Output) } catch { }
}
