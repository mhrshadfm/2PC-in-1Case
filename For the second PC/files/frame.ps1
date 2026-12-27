# Takes away the black frame around the picture on an HDMI monitor. AMD/ATI graphics drivers make the picture
# smaller there ("underscan"), as if the monitor were an old TV. This sets it to 0, the same as "Overscan 0%" in Catalyst.
# play.ps1 runs it as a separate program, so that a problem inside an old driver cannot stop anything else.
# Writes what it found and did into the file $Result. Written for PowerShell 2.0. Needs no administrator.
param([string]$Result, [switch]$ReportOnly)

function Add-FrameTools {
    if ('AmdFrame' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Runtime.InteropServices;
public static class AmdFrame {
    [UnmanagedFunctionPointer(CallingConvention.StdCall)] delegate IntPtr Memory(int size);
    static Memory give = delegate(int size) { return Marshal.AllocHGlobal(size); };
    const string Driver = "atiadlxx.dll"; const CallingConvention C = CallingConvention.Cdecl;
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Main_Control_Create(Memory give, int onlyConnected);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Main_Control_Destroy();
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Adapter_NumberOfAdapters_Get(ref int count);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_DisplayInfo_Get(int adapter, ref int count, ref IntPtr list, int detect);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_Underscan_Get(int adapter, int display, ref int now, ref int normal, ref int min, ref int max, ref int step);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_Underscan_Set(int adapter, int display, int value);
    [DllImport(Driver, CallingConvention = C)] static extern int ADL_Display_PixelFormat_Get(int adapter, int display, ref int format);

    // One line for each screen that is on. Sizes of ADLDisplayInfo from AMD's adl_structures.h: 552 bytes,
    // number of the screen at 0, its adapter at 8, its name at 20, connected (1) and in use (2) at 548.
    public static List<string> Run(bool change) {
        List<string> lines = new List<string>();
        int code = ADL_Main_Control_Create(give, 1);
        if (code != 0) { lines.Add("frame: the graphics driver gave code " + code); return lines; }
        try {
            int adapters = 0; ADL_Adapter_NumberOfAdapters_Get(ref adapters);
            for (int a = 0; a < adapters && a < 64; a++) {
                int count = 0; IntPtr list = IntPtr.Zero;
                if (ADL_Display_DisplayInfo_Get(a, ref count, ref list, 0) != 0 || list == IntPtr.Zero) continue;
                for (int i = 0; i < count && i < 32; i++) {
                    IntPtr one = new IntPtr(list.ToInt64() + 552 * i);
                    int display = Marshal.ReadInt32(one, 0);
                    if (Marshal.ReadInt32(one, 8) != a || (Marshal.ReadInt32(one, 548) & 3) != 3) continue;
                    string text = "frame: " + Marshal.PtrToStringAnsi(new IntPtr(one.ToInt64() + 20)).Trim();
                    int now = 0, normal = 0, min = 0, max = 0, step = 0, format = 0;
                    int got = ADL_Display_Underscan_Get(a, display, ref now, ref normal, ref min, ref max, ref step);
                    if (got != 0) text += ", underscan cannot be read (code " + got + ")";
                    else {
                        text += ", underscan " + now + " (possible " + min + " to " + max + ")";
                        if (change && now != min) {
                            int set = ADL_Display_Underscan_Set(a, display, min);
                            ADL_Display_Underscan_Get(a, display, ref now, ref normal, ref min, ref max, ref step);
                            text += ", set to " + min + ": code " + set + ", now " + now;
                        }
                    }
                    try { if (ADL_Display_PixelFormat_Get(a, display, ref format) == 0) text += ", pixel format " + format; } catch (EntryPointNotFoundException) { }
                    lines.Add(text);
                }
                Marshal.FreeHGlobal(list);
            }
        } finally { ADL_Main_Control_Destroy(); }
        if (lines.Count == 0) lines.Add("frame: the graphics driver names no screen");
        return lines;
    }
}
'@
}

try { Add-FrameTools; $lines = [AmdFrame]::Run(-not $ReportOnly) }
catch { $problem = $_.Exception; while ($problem.InnerException) { $problem = $problem.InnerException }; $lines = @("frame: $($problem.Message)" -replace '\s+', ' ') }
if ($Result) { [IO.File]::WriteAllLines($Result, [string[]]@($lines)) } else { $lines }
