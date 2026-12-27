// The Windows service "2PCin1Case". It starts with this PC, before anybody signs in, and keeps
// Keep-SecondWindows.ps1 running. When this PC turns off or restarts it first shuts the second Windows down normally.
// Built by Install-Service.ps1 with the C# compiler that is part of Windows.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Threading;

public class SecondPCService : ServiceBase {
    const int AcceptPreshutdown = 0x100, PreshutdownMessage = 0x0F;
    const int PreshutdownMilliseconds = 240000;   // Windows waits this long for a normal shutdown of the second Windows

    readonly object gate = new object();
    readonly ManualResetEvent ending = new ManualResetEvent(false);
    Process keeper;

    public static void Main() { ServiceBase.Run(new SecondPCService()); }

    public SecondPCService() {
        ServiceName = "2PCin1Case";
        // .NET has no setting for "tell me before the PC turns off", so it is added to the accepted messages here.
        FieldInfo accepted = typeof(ServiceBase).GetField("acceptedCommands", BindingFlags.Instance | BindingFlags.NonPublic);
        accepted.SetValue(this, (int)accepted.GetValue(this) | AcceptPreshutdown);
    }

    protected override void OnStart(string[] args) {
        SetPreshutdownTime();
        Thread thread = new Thread(KeepRunning);
        thread.IsBackground = true;
        thread.Start();
    }

    void KeepRunning() {
        do {
            Process process = null;
            lock (gate) {
                if (ending.WaitOne(0)) return;
                try { process = keeper = StartScript("-Service"); } catch (Exception problem) { EventLog.WriteEntry(problem.Message, EventLogEntryType.Error); }
            }
            if (process != null) process.WaitForExit();
        } while (!ending.WaitOne(30000));   // it ended by itself: start it again after 30 seconds
    }

    static Process StartScript(string mode) {
        string folder = AppDomain.CurrentDomain.BaseDirectory;
        ProcessStartInfo info = new ProcessStartInfo();
        info.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        info.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + Path.Combine(folder, "Keep-SecondWindows.ps1") + "\" " + mode;
        info.WorkingDirectory = folder;
        info.UseShellExecute = false;
        info.CreateNoWindow = true;
        return Process.Start(info);
    }

    // Ends only the script. App Sandbox and the second Windows keep running.
    void EndKeeper() {
        ending.Set();
        lock (gate) {
            try { if (keeper != null && !keeper.HasExited) { keeper.Kill(); keeper.WaitForExit(5000); } } catch (InvalidOperationException) { }
        }
    }

    protected override void OnStop() { EndKeeper(); }

    protected override void OnCustomCommand(int command) {
        if (command != PreshutdownMessage) return;
        EndKeeper();
        try { using (Process process = StartScript("-BeforeShutdown")) process.WaitForExit(PreshutdownMilliseconds - 15000); }
        finally { Stop(); }
    }

    [StructLayout(LayoutKind.Sequential)] struct PreshutdownInfo { public uint Milliseconds; }
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr OpenSCManager(string machine, string database, uint access);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr OpenService(IntPtr manager, string name, uint access);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool ChangeServiceConfig2(IntPtr service, uint level, ref PreshutdownInfo info);
    [DllImport("advapi32.dll")] static extern bool CloseServiceHandle(IntPtr handle);

    // Without this Windows waits only 10 seconds.
    void SetPreshutdownTime() {
        IntPtr manager = OpenSCManager(null, null, 1);
        IntPtr service = manager == IntPtr.Zero ? IntPtr.Zero : OpenService(manager, ServiceName, 2);
        PreshutdownInfo info; info.Milliseconds = PreshutdownMilliseconds;
        if (service == IntPtr.Zero || !ChangeServiceConfig2(service, 7, ref info)) EventLog.WriteEntry("The shutdown waiting time could not be set.", EventLogEntryType.Warning);
        if (service != IntPtr.Zero) CloseServiceHandle(service);
        if (manager != IntPtr.Zero) CloseServiceHandle(manager);
    }
}
