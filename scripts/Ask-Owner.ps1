# Runs in the session of the owner of this PC, with normal rights, from sign-in to sign-out.
# - Tells the service every 10 seconds whether the owner is using this PC.
# - Shows the question when the second Windows needs more memory.
#   The window does not take the keyboard away.
param([switch]$FunctionsOnly)
. (Join-Path $PSScriptRoot 'Common.ps1')
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public class QuietForm : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000088; return p; } }   // on top, never active, not in Alt+Tab
}
public static class OwnerInput {
    [StructLayout(LayoutKind.Sequential)] struct LastInput { public uint Size; public uint Time; }
    [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LastInput info);
    [DllImport("shell32.dll")] static extern int SHQueryUserNotificationState(out int state);
    public static double IdleMinutes() {
        LastInput info = new LastInput(); info.Size = 8;
        if (!GetLastInputInfo(ref info)) return 0;
        return unchecked((uint)Environment.TickCount - info.Time) / 60000.0;
    }
    // A full-screen game or a presentation: the owner is here, even without mouse or keyboard (game controller).
    public static bool FullScreen() { int state; return SHQueryUserNotificationState(out state) == 0 && (state == 3 || state == 4); }
}
"@

function Get-OwnerInfo {
    $mine = (Get-Process -Id $PID).SessionId
    $locked = [bool](Get-Process -Name LogonUI -ErrorAction SilentlyContinue | Where-Object { $_.SessionId -eq $mine })
    $idle = if ([OwnerInput]::FullScreen()) { 0 } else { [OwnerInput]::IdleMinutes() }
    [pscustomobject]@{ Locked = $locked; IdleMinutes = [math]::Round($idle, 1) }
}

# Writes a complete file in one step, so the service never reads half of it.
function Write-OwnerFile([string]$Name, $Value) {
    $path = Join-Path $OwnerFolder $Name
    [IO.File]::WriteAllText("$path.new", ($Value | ConvertTo-Json -Compress))
    Move-Item -LiteralPath "$path.new" -Destination $path -Force
}

function New-QuestionForm($Question) {
    $text = "The second PC needs more memory (RAM).`nGive it $($Question.To) GB instead of $($Question.From) GB?`nFree on this PC now: $($Question.HostFree) GB"
    $form = New-Object QuietForm
    $form.Text = '2PCin1Case'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ShowInTaskbar = $false
    $form.BackColor = [Drawing.Color]::White
    $form.Font = New-Object Drawing.Font('Segoe UI', 11)
    $form.AutoScaleMode = 'None'
    $form.ClientSize = New-Object Drawing.Size(420, 178)
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.StartPosition = 'Manual'
    $form.Location = New-Object Drawing.Point(($area.Right - $form.Width - 16), ($area.Bottom - $form.Height - 16))
    $label = New-Object Windows.Forms.Label
    $label.Text = $text
    $label.SetBounds(18, 16, 384, 92)
    $yes = New-Object Windows.Forms.Button
    $yes.Text = 'Yes'
    $yes.SetBounds(216, 120, 186, 40)
    $yes.Add_Click({ $w = $this.FindForm(); $w.Tag = 'yes'; $w.Hide() })
    $no = New-Object Windows.Forms.Button
    $no.Text = 'Not now'
    $no.SetBounds(18, 120, 186, 40)
    $no.Add_Click({ $w = $this.FindForm(); $w.Tag = 'no'; $w.Hide() })
    $form.Add_FormClosing({ if (-not $this.Tag) { $this.Tag = 'no' } })
    $form.Controls.AddRange(@($label, $yes, $no))
    $form
}

# Returns 'yes', 'no' or 'none' (no answer, or the question was withdrawn).
function Show-Question($Question, [int]$Seconds = 120) {
    $form = New-QuestionForm $Question
    try {
        $form.Show()
        $deadline = (Get-Date).AddSeconds($Seconds)
        while (-not $form.Tag -and (Get-Date) -lt $deadline) { [Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 50 }
        if ($form.Tag) { "$($form.Tag)" } else { 'none' }
    } finally { $form.Dispose() }
}

if ($FunctionsOnly) { return }

# Only one copy per sign-in.
$mutex = New-Object Threading.Mutex $false, 'Local\2PCin1CaseAskOwner'
if (-not $mutex.WaitOne(0)) { return }
$questionFile = Join-Path $TalkFolder 'question.json'
$lastId = ''
$round = 0
while (Test-Path -LiteralPath $OwnerFolder) {   # the folder goes away when the service is removed
    try {
        if (($round++ % 5) -eq 0) { Write-OwnerFile 'owner.json' (Get-OwnerInfo) }
        if (Test-Path -LiteralPath $questionFile) {
            $question = Get-Content -LiteralPath $questionFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($question.Id -and $question.Id -ne $lastId) {
                $lastId = $question.Id
                Write-OwnerFile 'answer.json' ([pscustomobject]@{ Id = $lastId; Answer = (Show-Question $question) })
            }
        }
    } catch { }   # a file was just being changed: the next round reads it again
    Start-Sleep -Seconds 2
}