# 2PCin1Case, start to finish: check -> programs -> place -> Windows ISO -> second Windows -> streaming -> second PC.
# Safe to run again: finished steps are skipped. Start it with "1 - SET UP this PC.cmd".
# It never partitions, formats or erases a disk. The second Windows is one big file on a drive that you choose.
param([switch]$FunctionsOnly)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Programs.ps1')

# ---------- This PC ----------
# What is missing on this PC, as sentences for the owner. Stop: setup cannot work. Note: it may work, but was not tested.
function Test-ThisPC($Pc) {
    $result = @()
    if ($Pc.Build -lt 22000 -or -not $Pc.Is64) { $result += [pscustomobject]@{ Kind = 'Stop'; Text = 'This PC needs 64-bit Windows 11.' } }
    if ($Pc.MemoryGB -lt 15) { $result += [pscustomobject]@{ Kind = 'Stop'; Text = 'This PC needs at least 16 GB of memory (RAM), because two Windows share it. 32 GB is better.' } }
    elseif ($Pc.MemoryGB -lt 30) { $result += [pscustomobject]@{ Kind = 'Note'; Text = 'With less than 32 GB of memory (RAM), two big games at the same time will probably not fit.' } }
    if ($Pc.Threads -lt 4) { $result += [pscustomobject]@{ Kind = 'Stop'; Text = 'This processor has too few threads for two Windows.' } }
    if (-not $Pc.Virtualization) { $result += [pscustomobject]@{ Kind = 'Stop'; Text = 'Virtualization is turned off. Turn it on in the BIOS/UEFI of this PC (Intel VT-x, Intel Virtualization Technology, or SVM on AMD), then run this again.' } }
    if (-not @($Pc.Cards | Where-Object { $_ -match 'NVIDIA' }).Count) { $result += [pscustomobject]@{ Kind = 'Note'; Text = '2PCin1Case was only tested with an NVIDIA card (RTX 3080). Other cards may work, but nobody has tried it yet.' } }
    $result
}

function Get-ThisPC {
    $system = Get-CimInstance Win32_ComputerSystem
    $cpu = @(Get-CimInstance Win32_Processor)
    [pscustomobject]@{
        Build = [Environment]::OSVersion.Version.Build
        Is64 = $env:PROCESSOR_ARCHITECTURE -eq 'AMD64'
        MemoryGB = [math]::Round($system.TotalPhysicalMemory / 1GB, 1)
        Threads = $system.NumberOfLogicalProcessors
        Virtualization = $system.HypervisorPresent -or [bool]@($cpu | Where-Object { $_.VirtualizationFirmwareEnabled }).Count
        Cards = @(Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name })
    }
}

# ---------- Where the second Windows lives ----------
# Drives inside this PC with enough free space. USB drives are left out: they are too slow and can be pulled out.
function Select-Places($Volumes, [int]$NeedGB = 100) {
    @($Volumes | Where-Object { $_.Letter -and $_.FileSystem -eq 'NTFS' -and $_.Bus -ne 'USB' -and $_.FreeGB -ge $NeedGB } | Sort-Object FreeGB -Descending)
}

function Get-Volumes {
    foreach ($volume in Get-Volume | Where-Object { $_.DriveType -eq 'Fixed' -and $_.DriveLetter }) {
        $bus = try { "$((Get-Partition -DriveLetter $volume.DriveLetter -ErrorAction Stop | Get-Disk).BusType)" } catch { '' }
        [pscustomobject]@{ Letter = "$($volume.DriveLetter)"; Label = $volume.FileSystemLabel; FileSystem = "$($volume.FileSystem)"; FreeGB = [int][math]::Floor($volume.SizeRemaining / 1GB); Bus = $bus }
    }
}

# How large the file of the second Windows may become. On the drive of your own Windows it takes half of the free space, but at least the 64 GB that it needs.
function Get-DefaultSize([int]$FreeGB, [bool]$IsSystemDrive) { [int][math]::Max(64, [math]::Floor($FreeGB * $(if ($IsSystemDrive) { 0.5 } else { 0.9 }))) }

function Read-Place($Settings) {
    $places = @(Select-Places @(Get-Volumes))   # one drive alone would not be a list, and then it has no Count
    if (-not $places.Count) { throw 'No drive inside this PC has 100 GB of free space. Make space, or add an SSD and prepare it in Windows ("Create and format hard disk partitions", NTFS). Then run this again.' }
    Write-Host '   Where should the second Windows live? It becomes one big file there. Your own files are not touched.'
    foreach ($place in $places) { Write-Host ("     {0}:  {1,5} GB free   {2}" -f $place.Letter, $place.FreeGB, $place.Label) }
    do { $letter = "$(Read-Host '   Type the letter of the drive and press Enter')".Trim().TrimEnd(':', '\').ToUpper(); $place = $places | Where-Object { $_.Letter -eq $letter } } until ($place)
    $most = [int]($place.FreeGB - 30)
    $size = [math]::Min($most, (Get-DefaultSize $place.FreeGB ($env:SystemDrive -eq "${letter}:")))
    do {
        $text = "$(Read-Host "   How many GB may it use at most? 64 to $most, or only Enter for $size")".Trim()
        if (-not $text) { $text = "$size" }
        $number = 0
    } until ([int]::TryParse($text, [ref]$number) -and $number -ge 64 -and $number -le $most)
    $Settings.Drive = $letter
    $Settings.DiskGB = $number
    Save-Settings $Settings
}

# ---------- Windows ISO ----------
# The usual folder, and the real one when it was moved to another drive.
function Get-DownloadFolders {
    $folders = @(Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads')
    try { $folders += (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path } catch { }
    $folders | Where-Object { $_ } | Select-Object -Unique
}

function Find-WindowsIso {
    New-Item -ItemType Directory -Force -Path $IsoFolder | Out-Null
    $found = @(Get-ChildItem -LiteralPath $IsoFolder -Filter *.iso -File -ErrorAction SilentlyContinue) +
             @(Get-ChildItem -LiteralPath @(Get-DownloadFolders) -Filter 'Win11*.iso' -File -ErrorAction SilentlyContinue)
    $found | Where-Object { $_.Length -gt 3GB } | Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Assert-WindowsIso([string]$Path) {
    $mounted = Mount-DiskImage -ImagePath $Path -PassThru
    try {
        $letter = $null
        foreach ($try in 1..20) { $letter = ($mounted | Get-Volume).DriveLetter; if ($letter) { break }; Start-Sleep -Seconds 1 }
        if (-not $letter) { throw 'The ISO file could not be opened.' }
        $signature = Get-AuthenticodeSignature "${letter}:\setup.exe"
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Microsoft') { throw 'This ISO is not signed by Microsoft. Download it from the Microsoft page.' }
        # Builds 28000 to 28999 are version 26H1, which Microsoft made only for certain new devices.
        if ((Get-Item "${letter}:\setup.exe").VersionInfo.ProductVersion -match '^10\.0\.28\d{3}\.') {
            throw 'This ISO is Windows 11 version 26H1, which is not meant for this PC. Download the normal version (26H2) from the Microsoft page.'
        }
        $wim = "${letter}:\sources\install.wim"
        if (-not (Test-Path $wim)) { throw 'This ISO was made with Media Creation Tool. Download "Disk Image (ISO) for x64" from the Microsoft page.' }
        if (@(Get-WindowsImage -ImagePath $wim | ForEach-Object { $_.ImageName }) -notcontains 'Windows 11 Pro') { throw 'This ISO does not contain Windows 11 Pro.' }
    } finally { Dismount-DiskImage -ImagePath $Path | Out-Null }
}

function Wait-WindowsIso {
    $iso = Find-WindowsIso
    if (-not $iso) {
        Write-Warn 'The Windows 11 ISO is missing. I am opening the Microsoft page now.'
        Write-Note 'Choose "Windows 11 (multi-edition ISO for x64 devices)", then English, then 64-bit Download.'
        Write-Note 'Leave this window open. It continues by itself when the download is finished.'
        Start-Process 'https://www.microsoft.com/software-download/windows11'
        while (-not $iso) { Start-Sleep -Seconds 10; $iso = Find-WindowsIso }
        Start-Sleep -Seconds 5
    }
    if ($iso.DirectoryName -ne $IsoFolder) {
        Write-Note "Using $($iso.FullName)"
    }
    Assert-WindowsIso $iso.FullName
    $iso.FullName
}

# App Sandbox always installs the first Windows in the ISO, and that is never Pro (it is Education or Home).
# So this makes a small ISO on the drive that you chose that contains only Windows 11 Pro. The original ISO is not changed.
function New-ProIso([string]$Source, [string]$Drive) {
    $target = "${Drive}:\2PCin1Case Windows 11 Pro.iso"
    $stamp = (Get-Item -LiteralPath $Source).LastWriteTimeUtc
    if ((Test-Path -LiteralPath $target) -and (Get-Item -LiteralPath $target).LastWriteTimeUtc -eq $stamp) { return $target }
    if ((Get-Volume -DriveLetter $Drive).SizeRemaining -lt 60GB) { throw "Drive ${Drive}: needs at least 60 GB of free space." }

    $work = "${Drive}:\2PCin1Case-setup-temp"   # own names on the drive, so nothing of the owner is ever replaced
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
    New-Item -ItemType Directory -Force -Path "$work\disc\sources" | Out-Null
    try {
        Write-Note 'Taking Windows 11 Pro out of the ISO (5 to 15 minutes)...'
        $mounted = Mount-DiskImage -ImagePath $Source -PassThru
        try {
            $letter = $null
            foreach ($try in 1..20) { $letter = ($mounted | Get-Volume).DriveLetter; if ($letter) { break }; Start-Sleep -Seconds 1 }
            if (-not $letter) { throw 'The ISO file could not be opened.' }
            $wim = "${letter}:\sources\install.wim"
            $pro = Get-WindowsImage -ImagePath $wim | Where-Object { $_.ImageName -eq 'Windows 11 Pro' } | Select-Object -First 1
            if (-not $pro) { throw 'This ISO does not contain Windows 11 Pro.' }
            Export-WindowsImage -SourceImagePath $wim -SourceIndex $pro.ImageIndex -DestinationImagePath "$work\disc\sources\install.wim" | Out-Null
        } finally { Dismount-DiskImage -ImagePath $Source | Out-Null }

        $made = @(Get-WindowsImage -ImagePath "$work\disc\sources\install.wim")
        if ($made.Count -ne 1 -or $made[0].ImageName -ne 'Windows 11 Pro') { throw 'Windows 11 Pro could not be taken out of the ISO.' }
        Write-Note 'Making the Pro ISO...'
        Write-Iso "$work\disc" "$work\pro.iso" 'WIN11PRO'
        (Get-Item -LiteralPath "$work\pro.iso").LastWriteTimeUtc = $stamp
        Move-Item -LiteralPath "$work\pro.iso" -Destination $target -Force
    } finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
    $target
}

# Puts a folder into an ISO file with the ISO maker that is part of Windows.
function Write-Iso([string]$Folder, [string]$Path, [string]$Label) {
    if (-not ('IsoWriter' -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
public static class IsoWriter {
    public static long Save(object source, string path) {
        IStream stream = (IStream)source;
        byte[] buffer = new byte[4 * 1024 * 1024];
        long total = 0;
        IntPtr count = Marshal.AllocHGlobal(4);
        try {
            using (FileStream file = new FileStream(path, FileMode.CreateNew, FileAccess.Write)) {
                while (true) {
                    Marshal.WriteInt32(count, 0);
                    stream.Read(buffer, buffer.Length, count);
                    int read = Marshal.ReadInt32(count);
                    if (read <= 0) break;
                    file.Write(buffer, 0, read);
                    total += read;
                }
            }
        } finally { Marshal.FreeHGlobal(count); }
        return total;
    }
}
"@
    }
    $image = New-Object -ComObject IMAPI2FS.MsftFileSystemImage
    $root = $null; $result = $null; $stream = $null
    try {
        $image.FileSystemsToCreate = 4      # UDF, the format that allows files over 4 GB
        $image.FreeMediaBlocks = 0          # no DVD size limit
        $image.VolumeName = $Label
        $root = $image.Root
        $root.AddTree($Folder, $false)
        $result = $image.CreateResultImage()
        $stream = $result.ImageStream
        $expected = [long]$result.TotalBlocks * $result.BlockSize
        $saved = [IsoWriter]::Save($stream, $Path)
        if ($saved -ne $expected) { throw "The Pro ISO is not complete ($saved of $expected bytes)." }
    } finally {
        # Windows keeps the source files open until these are released, and then they cannot be deleted.
        foreach ($item in $stream, $result, $root, $image) { if ($item) { [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($item) } }
        [GC]::Collect(); [GC]::WaitForPendingFinalizers()
    }
}

# ---------- Second Windows ----------
# Memory to start with, in MB: about 3/8 of this PC (32 GB: 12), at most 16 GB, and never more than what is free now.
function Get-VMRam([double]$TotalGB, [double]$FreeGB) {
    $want = [math]::Floor(($TotalGB + 0.5) * 0.375 / 2) * 2
    $can  = [math]::Floor(($FreeGB - 1) / 2) * 2
    [int][math]::Max(4, [math]::Min([math]::Min($want, 16), $can)) * 1024
}

# Half of the processor threads for the second Windows. Both sides may use them; Windows shares the time.
function Get-VMThreads([int]$Threads) { [int][math]::Max(2, [math]::Min(16, [math]::Floor($Threads / 2))) }

# The strongest card, when there is more than one: NVIDIA, then AMD, then Intel. Returns nothing when App Sandbox names no cards.
function Select-Card($Cards) {
    foreach ($maker in 'NVIDIA', 'AMD|Radeon', 'Intel') { $card = @($Cards | Where-Object { $_.name -match $maker })[0]; if ($card) { return $card } }
}

function New-SecondWindows($Settings, [string]$Iso) {
    $adapter = Get-LanAdapter
    $folder = "$($Settings.Drive):\2PCin1Case-VM"
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
    $os = Get-CimInstance Win32_OperatingSystem
    $ram = Get-VMRam ($os.TotalVisibleMemorySize / 1MB) ($os.FreePhysicalMemory / 1MB)
    $threads = Get-VMThreads (Get-CimInstance Win32_ComputerSystem).NumberOfLogicalProcessors
    $card = try { Select-Card (Invoke-Sandbox GET '/v1/host').gpus } catch { $null }
    Write-Note "Disk up to $($Settings.DiskGB) GB, RAM $($ram / 1024) GB, $threads processor threads, network $adapter$(if ($card) { ", $($card.name)" })"
    $machine = @{
        name = $VMName; osType = 'windows11'; imagePath = $Iso; diskDirectory = $folder
        ramMb = $ram; hddGb = [int]$Settings.DiskGB; cpuCores = $threads; gpuMode = 1
        networkMode = 2; netAdapter = $adapter
        adminUser = $Settings.WindowsUser; adminPass = $Settings.WindowsPassword
        sshEnabled = $true; sshDeployKey = $true
    }
    if ($card -and $card.id) { $machine.gpuId = $card.id }
    Invoke-Sandbox POST '/v1/vms' $machine | Out-Null
}

function Wait-WindowsInstall([int]$Minutes = 120) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    $last = ''; $missing = 0; $stopped = 0; $restarts = 0
    while ((Get-Date) -lt $deadline) {
        $vm = Get-SandboxVM
        if (-not $vm) {
            if (++$missing -ge 12) { throw 'App Sandbox could not build the Windows. Open its window to see the error.' }
        } else {
            $missing = 0
            $now = if ($vm.state -eq 'building') { "building ($($vm.progress)%)" } else { "$($vm.state)" }
            if ($now -ne $last) { Write-Note "$(Get-Date -Format HH:mm)  $now"; $last = $now }
            if ($vm.state -eq 'online') { return }
            if ($vm.state -eq 'stopped') {
                if (++$stopped -ge 18) {
                    if (++$restarts -gt 3) { throw 'The second Windows keeps turning off. Open App Sandbox to see the error.' }
                    Invoke-Sandbox POST "/v1/vms/$VMName/start" @{ openDisplay = $false } | Out-Null
                    $stopped = 0
                }
            } else { $stopped = 0 }
        }
        Start-Sleep -Seconds 10
    }
    throw "Windows was not installed within $Minutes minutes."
}

function Install-GuestPrograms($Settings) {
    $stage = Join-Path $env:TEMP '2pcin1case-setup\files'
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    try {
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Stream-Setup.ps1') -Destination $stage
        foreach ($name in 'Sunshine*.msi', 'ViGEmBus*.exe') { Get-ChildItem -LiteralPath $ProgramsFolder -Filter $name | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $stage } }
        $login = @{ StreamUser = $Settings.StreamUser; StreamPassword = $Settings.StreamPassword; Pin = $Settings.VmPin; StreamName = $VMName }
        [IO.File]::WriteAllText((Join-Path $stage 'stream.json'), ($login | ConvertTo-Json))
        Invoke-Guest 'if not exist C:\2PCin1Case-Setup mkdir C:\2PCin1Case-Setup'
        # Only administrators of that Windows can read this folder.
        Invoke-Guest 'icacls C:\2PCin1Case-Setup /inheritance:r /grant:r *S-1-5-18:(OI)(CI)F *S-1-5-32-544:(OI)(CI)F >nul'
        Copy-ToGuest $stage
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    Invoke-Guest 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\2PCin1Case-Setup\Stream-Setup.ps1 -Action Install' | ForEach-Object { Write-Note $_ }
    if ($LASTEXITCODE -ne 0) { throw 'Sunshine could not be installed in the second Windows.' }
}

function Wait-SecondPC([int]$Minutes = 60) {
    Write-Note "Waiting up to $Minutes minutes for the second PC. Run INSTALL.cmd there now."
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        Invoke-Guest 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\2PCin1Case-Setup\Stream-Setup.ps1 -Action Pair -Minutes 5' | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Good "The second PC is connected."; return }
        if ($LASTEXITCODE -ne 2) { Start-Sleep -Seconds 10 }
    }
    Write-Warn 'The second PC has not connected yet. When it is ready, run "Connect the second PC again.cmd".'
}

if ($FunctionsOnly) { return }

# ---------- Run ----------
$exitCode = 0
New-Item -ItemType Directory -Force -Path (Join-Path $DataFolder 'logs') | Out-Null
Start-Transcript -LiteralPath (Join-Path $DataFolder "logs\setup-$(Get-Date -Format yyyyMMdd-HHmmss).txt") | Out-Null
try {
    Assert-Admin
    Write-Host '2PCin1Case: one PC, two Windows, two people at the same time.' -ForegroundColor White
    Write-Host 'This installs a second Windows on this PC. It takes about 1 hour, mostly without you.'
    Write-Host 'Nothing on your disks is partitioned, formatted or erased.'
    $settings = Get-Settings -CreateIfMissing
    Save-PasswordsFile $settings

    Write-Step '1/8  Checking this PC'
    $findings = @(Test-ThisPC (Get-ThisPC))
    foreach ($finding in $findings) { if ($finding.Kind -eq 'Note') { Write-Warn $finding.Text } }
    $stop = @($findings | Where-Object { $_.Kind -eq 'Stop' } | ForEach-Object { $_.Text })
    if ($stop.Count) { throw ($stop -join ' ') }
    [void](Get-LanAdapter)
    if (-not (Test-Path "$env:SystemRoot\System32\OpenSSH\ssh.exe")) { throw 'The Windows feature "OpenSSH Client" is missing. Add it in Settings > System > Optional features.' }
    if ((Get-CimInstance Win32_OptionalFeature -Filter "Name='VirtualMachinePlatform'").InstallState -ne 1) {
        if ((Read-Host '   Windows needs its feature "Virtual Machine Platform" for this. Turn it on now? Y or N') -notmatch '^[yY]') { throw 'It was not turned on. Nothing was changed.' }
        Enable-WindowsOptionalFeature -Online -FeatureName VirtualMachinePlatform -All -NoRestart | Out-Null
        throw 'The Windows feature is on. Restart the PC and run this again.'
    }
    Write-Good 'This PC is ready.'

    Write-Step '2/8  Programs'
    Install-Programs
    Write-Good 'All programs are here and unchanged.'

    Start-SandboxApp
    $vm = Get-SandboxVM

    Write-Step '3/8  A place for the second Windows'
    if ($vm) { Write-Good 'Already done.' }
    else {
        if (-not $settings.Drive -or -not $settings.DiskGB -or -not (Test-Path "$($settings.Drive):\")) { Read-Place $settings }
        Write-Good "Drive $($settings.Drive):, at most $($settings.DiskGB) GB"
    }

    Write-Step '4/8  Windows 11 ISO'
    if ($vm) { Write-Good 'Already done.' }
    else {
        $iso = Wait-WindowsIso
        Write-Good (Split-Path $iso -Leaf)
        $iso = New-ProIso $iso $settings.Drive
        Write-Good "Windows 11 Pro is ready: $iso"
    }

    Write-Step '5/8  Installing the second Windows (20 to 60 minutes)'
    Write-Note 'Please do not play games on this PC meanwhile.'
    if (-not $vm) { New-SecondWindows $settings $iso }
    elseif ($vm.state -eq 'stopped') { Start-SecondWindows }
    Wait-WindowsInstall
    Wait-Guest
    Write-Good 'Windows is installed.'

    Write-Step '6/8  Installing the programs inside it'
    Install-GuestPrograms $settings
    Write-Note 'Restarting it once to check that everything starts by itself...'
    Invoke-Guest 'shutdown /r /t 2'
    Start-Sleep -Seconds 45
    Wait-Guest
    $info = @(Invoke-Guest 'powershell -NoProfile -ExecutionPolicy Bypass -File C:\2PCin1Case-Setup\Stream-Setup.ps1 -Action Info')
    $settings.VmIp = ("$($info -match '^IP=')" -replace '^IP=', '').Trim()
    $gpu = ("$($info -match '^GPU=')" -replace '^GPU=', '').Trim()
    Save-Settings $settings
    Write-Good "Programs installed. Address: $($settings.VmIp)"
    if ($gpu -match 'NVIDIA|AMD|Radeon|Intel') { Write-Good "Graphics card: $gpu" } else { Write-Warn "The graphics card is not visible inside it yet. I see: $gpu" }

    Write-Step '7/8  Starting it together with this PC'
    & (Join-Path $PSScriptRoot 'Start-SecondWindows.ps1') -Install | ForEach-Object { Write-Note $_ }

    Write-Step '8/8  The second PC'
    Save-SecondPCPackage $settings $VMName $settings.VmIp
    try { & (Join-Path $PSScriptRoot 'Setup-Usb.ps1') } catch { Write-Warn $_.Exception.Message }
    Wait-SecondPC

    Write-Host "`nFINISHED. Passwords are in: $PasswordsFile" -ForegroundColor Green
    Write-Host 'Next: run "2 - Always ready ON.cmd", so the second Windows is only on when it is needed.'
} catch {
    $exitCode = 1
    Write-Host "`nSTOPPED: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Fix that and run "1 - SET UP this PC.cmd" again. It continues from where it stopped.'
} finally { Stop-Transcript | Out-Null }
exit $exitCode
