# Puts Moonlight on the second PC, makes the shortcuts and opens the second Windows.
# Started by INSTALL.cmd. Written for the old PowerShell 2.0 of Windows 7 and newer. Needs no internet on old Windows.
param([switch]$FunctionsOnly)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path (Split-Path -Parent $here) "log-$env:COMPUTERNAME.txt"

# Shows a line and also writes it to the log on the USB stick. Never pass the pairing code to this.
function Say([string]$Text, [string]$Color = 'Gray') {
    Write-Host $Text -ForegroundColor $Color
    try { Add-Content -LiteralPath $log -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Text) -Encoding UTF8 } catch { }
}

# Moonlight 6.2.0 needs 64-bit Windows 10 version 1809 or newer.
function Test-NewWindows([Version]$Windows, [bool]$Is64) {
    $Is64 -and $Windows.Major -ge 10 -and $Windows.Build -ge 17763
}

# Returns the exit code, or the reason why the program could not be started.
function Start-AsAdmin([string]$File, [string]$Arguments) {
    try {
        $run = Start-Process -FilePath $File -ArgumentList $Arguments -Verb RunAs -PassThru
        try { $null = $run.Handle } catch { }
        $null = $run.WaitForExit()
        $run.ExitCode
    } catch { $_.Exception.Message }
}

# Windows 7 and 8 may miss a small Microsoft update (KB2999226) that Moonlight needs.
function Install-Runtime([Version]$Windows, [string]$Arch) {
    $file = Join-Path $env:SystemRoot 'System32\ucrtbase.dll'
    if ($Windows.Major -ge 10 -or (Test-Path $file)) { return }
    if ($Windows.Major -ne 6 -or $Windows.Minor -ne 1) { throw 'A Microsoft update (KB2999226) is missing. Install it from Windows Update, then run INSTALL again.' }
    Say 'Installing a small Microsoft update (1 to 5 minutes). Choose Yes if Windows asks.'
    $update = Join-Path $here "Windows6.1-KB2999226-$Arch.msu"
    if (-not (Test-Path -LiteralPath $update)) { throw "The file Windows6.1-KB2999226-$Arch.msu is missing. Run ""Connect the second PC again.cmd"" on the main PC with internet, then copy this folder again." }
    $code = Start-AsAdmin (Join-Path $env:SystemRoot 'System32\wusa.exe') "`"$update`" /quiet /norestart"
    Say "Microsoft update result: $code"
    if (-not (Test-Path $file)) {
        # Windows 7 gives no exit code of a program that was started as administrator, so an empty one can also mean "restart".
        if ("$code" -eq '3010' -or "$code" -eq '') { throw 'Restart this PC, then run INSTALL again. If you see this again after that, install the update KB2999226 from Windows Update.' }
        throw "The Microsoft update KB2999226 could not be installed (result $code)."
    }
}

# The version without a setup program: it is only unpacked, so it needs no internet.
# The pack is a compressed list of files (name, size, content), because Windows 7 has no unzip command.
function Copy-Moonlight([string]$Arch, [string]$Folder) {
    $pack = Join-Path $here "moonlight-$Arch.pack"
    if (-not (Test-Path -LiteralPath $pack)) { throw "The file $pack is missing. Copy the whole folder to the USB stick again." }
    Get-Process Moonlight -ErrorAction SilentlyContinue | Stop-Process -Force
    $file = [IO.File]::OpenRead($pack)
    try {
        $unzip = New-Object IO.Compression.GZipStream($file, [IO.Compression.CompressionMode]::Decompress)
        $reader = New-Object IO.BinaryReader($unzip)
        $count = $reader.ReadInt32()
        for ($i = 0; $i -lt $count; $i++) {
            $path = Join-Path $Folder $reader.ReadString()
            $size = $reader.ReadInt32()
            $bytes = $reader.ReadBytes($size)
            if ($bytes.Length -ne $size) { throw 'A file on the USB stick is damaged. Copy the folder to the stick again.' }
            $parent = Split-Path -Parent $path
            if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Path $parent | Out-Null }
            [IO.File]::WriteAllBytes($path, $bytes)
        }
    } finally { $file.Close() }
}

# An open "My Windows" keeps its old program in memory, opens Moonlight again and does not let the new one start. So it is ended first.
function Stop-OldPlay([string]$Folder) {
    $file = [regex]::Escape((Join-Path $Folder 'play.ps1'))
    $old = @(Get-WmiObject Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_ -and $_.CommandLine -match $file })
    foreach ($one in $old) { Stop-Process -Id $one.ProcessId -Force -ErrorAction SilentlyContinue }
    $old.Count
}

# What Moonlight wrote about sound, the first picture and problems, from its last logs. For the log on the USB stick. Needs play.ps1.
function Get-MoonlightNotes([string]$Folder) {
    $files = @(foreach ($place in @([IO.Path]::GetTempPath(), $Folder)) { Get-ChildItem -Path $place -Filter 'Moonlight-*.log' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -le (Get-Date).AddMinutes(5) } })
    foreach ($file in @($files | Sort-Object LastWriteTime | Select-Object -Last 4)) {
        "$($file.Name), $($file.Length) bytes, $($file.LastWriteTime.ToString('MM-dd HH:mm:ss'))"
        $lines = @((Read-OpenFile $file.FullName) -split '\r?\n' | Where-Object { $_ -match 'audio|fail|error|terminat|first |Starting|decoder|renderer|resolution|unable|hung|reset' })
        if ($lines.Count -gt 40) { $lines = @($lines[0..24]) + '...' + @($lines[($lines.Count - 14)..($lines.Count - 1)]) }
        foreach ($line in $lines) { if ($line.Length -gt 170) { $line.Substring(0, 170) } else { $line } }
    }
}

# LIGHT_GAMES and LID_FIX may have been changed on this PC (see README), so these lines stay. Everything else comes from the USB stick.
function Copy-Settings([string]$From, [string]$To) {
    $lines = @([IO.File]::ReadAllLines($From))
    $old = @()
    if ([IO.File]::Exists($To)) { $old = @([IO.File]::ReadAllLines($To)) }
    foreach ($choice in '^\s*LIGHT_GAMES\s*=', '^\s*LID_FIX\s*=') {
        $kept = @($old | Where-Object { $_ -match $choice })
        if ($kept.Count) { $lines = @($lines | Where-Object { $_ -notmatch $choice }) + $kept }
    }
    [IO.File]::WriteAllLines($To, [string[]]$lines)
}

function New-Shortcut([string]$Path) {
    $shell = New-Object -ComObject WScript.Shell
    $link = $shell.CreateShortcut($Path)
    $link.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $link.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}"' -f (Join-Path $home2 'play.ps1')
    $link.IconLocation = "$moonlight,0"
    $link.WorkingDirectory = $home2   # not the USB stick, which may be pulled out at any time
    $link.WindowStyle = 7
    $link.Save()
}

if ($FunctionsOnly) { return }

try {
    $windows = [Environment]::OSVersion.Version
    $is64 = ($env:PROCESSOR_ARCHITECTURE -eq 'AMD64') -or ($env:PROCESSOR_ARCHITEW6432 -eq 'AMD64')
    $arch = 'x86'
    if ($is64) { $arch = 'x64' }
    Say '----- INSTALL started -----'
    Say "Windows $windows $([Environment]::OSVersion.ServicePack) $arch, PowerShell $($PSVersionTable.PSVersion)"

    if (-not (Test-Path -LiteralPath (Join-Path $here 'settings.txt'))) {
        throw 'settings.txt is missing. Run "1 - SET UP this PC.cmd" on the main PC first, then copy this folder again.'
    }

    # Keep everything on this PC, so the USB stick is not needed again.
    $home2 = Join-Path $env:LOCALAPPDATA 'MyWindows'
    if (-not (Test-Path $home2)) { New-Item -ItemType Directory -Path $home2 | Out-Null }
    $ended = Stop-OldPlay $home2
    if ($ended) { Say 'Ended the old My Windows program. The second Windows stays on.' }
    . (Join-Path $here 'play.ps1') -FunctionsOnly
    try { foreach ($line in @(Get-MoonlightNotes (Join-Path $home2 'Moonlight'))) { Add-Content -LiteralPath $log -Value "    $line" -Encoding UTF8 } } catch { }

    # The only question of INSTALL: old Windows asks for its password again when it wakes up from sleep. That is the lock.
    $more = ''
    if (@(try { Read-LidAction } catch { }) -match '^password after sleep: .*[1-9]\d* ?[,(]') {
        Write-Host ''
        Write-Host 'QUESTION: after sleep, this PC asks for its Windows password again (it looks locked).' -ForegroundColor Cyan
        Write-Host 'Without it, anybody who wakes this PC up gets in without a password.' -ForegroundColor Cyan
        Write-Host 'The password when this PC starts stays in both cases.' -ForegroundColor Cyan
        $yes = Read-Host 'Stop asking after sleep? Type Y and press Enter for yes. Only Enter keeps it as it is'
        if ("$yes".Trim() -match '^(y|yes)$') { $more = ' -NoWakePassword'; Say 'Answer: no password after sleep.' } else { Say 'Answer: the password after sleep stays.' }
    }

    $moonlight = Join-Path $env:ProgramFiles 'Moonlight Game Streaming\Moonlight.exe'
    if (-not (Test-Path $moonlight) -and (Test-NewWindows $windows $is64)) {
        Say 'Installing Moonlight 6.2.0. Choose Yes if Windows asks.'
        $code = Start-AsAdmin (Join-Path $here 'MoonlightSetup-6.2.0.exe') '/install /quiet /norestart'
        if (-not (Test-Path $moonlight)) { Say "The setup program did not work (result $code). Using the copy that needs no setup." 'Yellow' }
    }
    if (-not (Test-Path $moonlight)) {
        Install-Runtime $windows $arch
        $open = @(Get-Process Moonlight -ErrorAction SilentlyContinue)
        if ($open.Count) { Say 'Closing the open window of My Windows first. The second Windows stays on.'; $open | Stop-Process -Force; Start-Sleep -Seconds 3 }
        Say 'Copying Moonlight 6.0.1 to this PC...'
        $folder = Join-Path $home2 'Moonlight'
        Copy-Moonlight $arch $folder
        $moonlight = Join-Path $folder 'Moonlight.exe'
    }
    Say "Moonlight is ready: $moonlight" 'Green'

    Copy-Item -LiteralPath (Join-Path $here 'play.ps1') $home2 -Force
    Copy-Item -LiteralPath (Join-Path $here 'frame.ps1') $home2 -Force
    Copy-Settings (Join-Path $here 'settings.txt') (Join-Path $home2 'settings.txt')
    $saved = Read-SettingsFile (Join-Path $home2 'settings.txt')
    if (Test-Choice $saved['LID_FIX'] $windows) { $more += ' -LidFix' }
    $desktop = [Environment]::GetFolderPath('Desktop')
    New-Shortcut (Join-Path $desktop 'My Windows.lnk')
    New-Shortcut (Join-Path ([Environment]::GetFolderPath('Startup')) 'My Windows.lnk')
    Say 'The shortcut "My Windows" is on the desktop.' 'Green'

    # USB sticks and hard disks of this PC in the second Windows. The rest works without it, so a problem here does not stop INSTALL.
    Say 'Preparing the USB drives. Choose Yes if Windows asks.'
    $usbResult = Join-Path $env:ProgramData 'MyWindows\usb-setup.txt'
    $before = [IO.File]::GetLastWriteTimeUtc($usbResult)
    $code = Start-AsAdmin "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" ('-NoProfile -ExecutionPolicy Bypass -File "{0}"{1}' -f (Join-Path $here 'usb-setup.ps1'), $more)
    # Windows 7 gives no exit code of a program that was started as administrator, so the new result file counts.
    $answer = "result $code"
    if ((Test-Path $usbResult) -and [IO.File]::GetLastWriteTimeUtc($usbResult) -ne $before) { $answer = [IO.File]::ReadAllText($usbResult).Trim() }
    if ($answer -eq 'READY' -or "$code" -eq '0') { Say 'USB sticks and hard disks of this PC are shown in My Windows from now on.' 'Green' }
    else { Say "NOTE: USB drives are not shown in My Windows yet: $answer" 'Yellow' }

    $lidResult = Join-Path $env:ProgramData 'MyWindows\lid.txt'
    if ((Test-Path $lidResult) -and [IO.File]::ReadAllText($lidResult).Trim() -eq 'READY') { Say 'This PC stays on when its lid is closed.' 'Green' }
    else { Say 'NOTE: closing the lid may still turn this PC off. Control Panel > Power Options > Choose what closing the lid does > Do nothing.' 'Yellow' }

    # What was done about the lid, and why this PC slept or turned off before. It helps to find the cause of a problem.
    $powerReport = Join-Path $env:ProgramData 'MyWindows\power-report.txt'
    if (Test-Path $powerReport) { foreach ($line in [IO.File]::ReadAllLines($powerReport)) { try { Add-Content -LiteralPath $log -Value "    $line" -Encoding UTF8 } catch { }; if ($line -match '^(lid switch|lid programs|password after)') { Write-Host $line } } }

    # A stick must not open a window of this old Windows over the second Windows. (Control Panel > AutoPlay turns it on again.)
    try {
        $autoPlay = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\AutoplayHandlers'
        if (-not (Test-Path $autoPlay)) { New-Item -Path $autoPlay -Force | Out-Null }
        Set-ItemProperty -Path $autoPlay -Name 'DisableAutoplay' -Value 1 -Type DWord
    } catch { Say "NOTE: AutoPlay could not be turned off: $($_.Exception.Message)" 'Yellow' }

    [void](Use-BestScreen -ReportOnly)
    if (Test-Path $ScreenFile) { foreach ($line in [IO.File]::ReadAllLines($ScreenFile)) { Say "Screen: $line" } }
    # With a monitor the sound goes there from now on. play.ps1 does the same when the second Windows opens.
    $SoundMemory = Join-Path $home2 'sound-set.txt'
    [IO.File]::Delete($SoundMemory)
    Use-MonitorSound
    if (Test-Path $SoundFile) { foreach ($line in [IO.File]::ReadAllLines($SoundFile)) { Say "Sound: $line" } }
    $answers = $false
    foreach ($address in @($saved['VM_NAME'], $saved['VM_IP'])) {
        $ok = Test-Address $address
        Say "Main PC answers at ${address}: $ok"
        if ($ok) { $answers = $true }
    }
    if (-not $answers) {
        throw 'Moonlight is installed, but this PC cannot reach the main PC. Connect this PC to the same router, best with a LAN cable, check that the main PC is on, then run INSTALL again.'
    }

    & (Join-Path $home2 'play.ps1') -PrepareOnly
    if ($LASTEXITCODE -ne 0) { throw 'The main PC did not accept the connection. Run "Connect the second PC again.cmd" there, then open "My Windows" here.' }
    Start-Process (Join-Path $desktop 'My Windows.lnk')
    Say 'Your Windows opens now, and from now on every time this PC is turned on.' 'Green'
    Say 'To leave it, press Ctrl + Alt + Shift + Q. To open it again, use My Windows on the desktop.'
    Say 'Finished.' 'Green'
} catch {
    Say "STOPPED: $($_.Exception.Message)" 'Red'
    exit 1
}