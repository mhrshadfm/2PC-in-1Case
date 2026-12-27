# Changes the memory (RAM) of the running second Windows. Loaded by Keep-SecondWindows.ps1 and Install-Service.ps1.
# All sizes are in GB. Changing memory needs administrator rights.

if (-not ('Hcs' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
// The Windows service that runs virtual machines (Host Compute Service).
public static class Hcs {
    const string Dll = "computecore.dll";
    [DllImport(Dll, CharSet = CharSet.Unicode)] static extern int HcsOpenComputeSystem(string id, uint access, out IntPtr system);
    [DllImport(Dll)] static extern void HcsCloseComputeSystem(IntPtr system);
    [DllImport(Dll)] static extern IntPtr HcsCreateOperation(IntPtr context, IntPtr callback);
    [DllImport(Dll)] static extern void HcsCloseOperation(IntPtr operation);
    [DllImport(Dll)] static extern int HcsWaitForOperationResult(IntPtr operation, uint milliseconds, out IntPtr document);
    [DllImport(Dll, CharSet = CharSet.Unicode)] static extern int HcsEnumerateComputeSystems(string query, IntPtr operation);
    [DllImport(Dll, CharSet = CharSet.Unicode)] static extern int HcsModifyComputeSystem(IntPtr system, IntPtr operation, string configuration, IntPtr identity);
    [DllImport("kernel32.dll")] static extern IntPtr LocalFree(IntPtr memory);

    static string Finish(int result, IntPtr operation) {
        string text = null;
        if (result >= 0) {
            IntPtr document;
            result = HcsWaitForOperationResult(operation, 60000, out document);
            if (document != IntPtr.Zero) { text = Marshal.PtrToStringUni(document); LocalFree(document); }
        }
        if (result < 0) throw new Exception("Windows answered 0x" + result.ToString("X8") + " " + text);
        return text;
    }
    public static string List() {
        IntPtr operation = HcsCreateOperation(IntPtr.Zero, IntPtr.Zero);
        try { return Finish(HcsEnumerateComputeSystems(null, operation), operation); } finally { HcsCloseOperation(operation); }
    }
    public static void Modify(string id, string configuration) {
        IntPtr system;
        int result = HcsOpenComputeSystem(id, 0x10000000, out system);
        if (result < 0) throw new Exception("The virtual machine could not be opened: 0x" + result.ToString("X8"));
        try {
            IntPtr operation = HcsCreateOperation(IntPtr.Zero, IntPtr.Zero);
            try { Finish(HcsModifyComputeSystem(system, operation, configuration, IntPtr.Zero), operation); } finally { HcsCloseOperation(operation); }
        } finally { HcsCloseComputeSystem(system); }   // always close: an open handle would keep the machine alive
    }
}
'@
}

function Set-GuestMemory([int]$GB) {
    $system = @([Hcs]::List() | ConvertFrom-Json | ForEach-Object { $_ } | Where-Object { $_.Owner -eq $VMName -or $_.Id -eq $VMName })[0]
    if (-not $system) { throw 'The running second Windows was not found.' }
    [Hcs]::Modify($system.Id, (@{ ResourcePath = 'VirtualMachine/ComputeTopology/Memory/SizeInMB'; RequestType = 'Update'; Settings = $GB * 1024 } | ConvertTo-Json -Compress))
}

# The memory size that the second Windows sees now.
function Get-GuestMemorySize {
    $answer = "$(Invoke-Guest 'powershell -NoProfile -Command "(Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory"')"
    if ($answer -notmatch '\d{9,}') { throw 'The second Windows did not tell its memory size.' }
    [int][math]::Round([double]$Matches[0] / 1GB)
}

# Free memory inside the second Windows, and whether the second PC is connected. Uses small built-in tools, so games are not disturbed.
function Read-GuestStatus([string[]]$Lines) {
    $free = $null; $connected = $false
    foreach ($line in $Lines) {
        if ($line -match '^"\d[^"]*","([\d.]+)"') { $free = [double]$Matches[1] / 1024 }
        elseif ($line -match 'CLIENT CONNECTED') { $connected = $true }
        elseif ($line -match 'CLIENT DISCONNECTED') { $connected = $false }
    }
    if ($null -eq $free) { throw 'The second Windows did not tell its free memory.' }
    [pscustomobject]@{ Free = $free; Connected = $connected }
}
function Get-GuestStatus {
    # PowerShell 5 drops plain quotes when it starts ssh.exe, so they are written as \".
    $command = 'typeperf -sc 1 "\Memory\Available MBytes" & findstr /C:"CLIENT " "C:\Program Files\Sunshine\config\sunshine.log"'
    Read-GuestStatus @(Invoke-Guest $command.Replace('"', '\"'))
}

# Decides what to do. Owner: 'here' (using this PC), 'idle' (signed in, but away or locked), 'away' (nobody signed in).
function Select-MemoryAction([double]$Size, [double]$GuestFree, [double]$HostFree, [double]$HostTotal, [string]$Owner) {
    $min  = 6
    $step = 4
    $max  = [math]::Floor($HostTotal) - $(if ($Owner -eq 'away') { 8 } else { 12 })   # 32 GB PC: 24 for the second Windows when you are signed out, else 20
    # This PC is running out of memory: take back what the second Windows does not use.
    if ($HostFree -lt 3 -and $GuestFree -ge 3) {
        $to = [math]::Max($min, [math]::Ceiling($Size - $GuestFree + 2))
        if ($to -lt $Size) { return [pscustomobject]@{ Action = 'shrink'; To = [int]$to } }
    }
    # The second Windows is running out of memory.
    if ($GuestFree -lt 1.5) {
        $to = [math]::Min($Size + $step, $max)
        if ($to -gt $Size) {
            if ($Owner -eq 'here') { return [pscustomobject]@{ Action = 'ask'; To = [int]$to } }
            $keep = if ($Owner -eq 'away') { 1.5 } else { 4 }   # leave this much free for this PC
            if ($HostFree - ($to - $Size) -ge $keep) { return [pscustomobject]@{ Action = 'grow'; To = [int]$to } }
        }
    }
    [pscustomobject]@{ Action = 'none'; To = [int]$Size }
}
