# Checks the scripts without installing or changing anything on this PC. Run: powershell -ExecutionPolicy Bypass -File tests\Run-Tests.ps1
$root = Split-Path $PSScriptRoot
$scripts = Join-Path $root 'scripts'
$second = Join-Path $root 'For the second PC\files'
$script:good = 0; $script:bad = 0
function Check([string]$Name, [bool]$Ok) { if ($Ok) { $script:good++ } else { $script:bad++; Write-Host "FAILED: $Name" -ForegroundColor Red } }

# ---------- Every script can be read, and nothing here can change a disk ----------
$files = @(Get-ChildItem $scripts, $second -Filter *.ps1)
foreach ($file in $files) {
    $problems = $null
    [void][Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$problems)
    Check "$($file.Name) can be read" (-not $problems)
    Check "$($file.Name) never changes a disk" ((Get-Content $file.FullName -Raw) -notmatch 'New-Partition|Format-Volume|Initialize-Disk|Clear-Disk|Set-Disk|Remove-Partition|Resize-Partition|Set-Partition|\bdiskpart\b')
}
# The second PC may have PowerShell 2.0 (Windows 7): no newer commands or spellings there.
foreach ($file in Get-ChildItem $second -Filter *.ps1) {
    Check "$($file.Name) has only plain letters" ((Get-Content $file.FullName -Raw) -notmatch '[^\x00-\x7F]')
    $tree = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
    $names = @($tree.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
    Check "$($file.Name) has no commands that Windows 7 does not know" (-not @($names | Where-Object { $_ -match '^(Get-CimInstance|Invoke-WebRequest|Invoke-RestMethod|Expand-Archive|Get-FileHash|ConvertTo-Json|ConvertFrom-Json|Get-Net.*|Register-ScheduledTask|Unblock-File|Get-Volume)$' }).Count)
    Check "$($file.Name) has no spellings that Windows 7 does not know" (-not @($tree.FindAll({ $a = $args[0]; ($a -is [Management.Automation.Language.TypeExpressionAst] -and "$a" -match 'pscustomobject|ordered') -or ($a -is [Management.Automation.Language.ConvertExpressionAst] -and "$($a.Type)" -match 'pscustomobject|ordered') -or ($a -is [Management.Automation.Language.BinaryExpressionAst] -and "$($a.Operator)" -match '^(I|C)?(Not)?In$') }, $true)).Count)
}

# The folder may have [ and ] in its name. Without -LiteralPath these commands would search with them and find nothing.
foreach ($file in $files) {
    $tree = [Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$null)
    $loose = @($tree.FindAll({ $args[0] -is [Management.Automation.Language.CommandAst] }, $true) | Where-Object {
        $_.GetCommandName() -match '^(Test-Path|Copy-Item|Move-Item|Remove-Item|Get-Item|Get-ChildItem|Get-Content|Set-Content|Add-Content|Start-Transcript)$' -and
        "$_" -match '\$(here|PSScriptRoot|Auto|Root|DataFolder|ProgramsFolder|SandboxFolder|SecondPCFolder|IsoFolder|log|pack|update|tool)\b' -and "$_" -notmatch '-LiteralPath' })
    Check "$($file.Name) works in a folder with square brackets$(if ($loose) { ": $($loose -join ' / ')" })" (-not $loose.Count)
}

# ---------- Choosing sizes and places ----------
& {
    . (Join-Path $scripts 'Setup.ps1') -FunctionsOnly
    Check 'RAM: 32 GB PC' ((Get-VMRam 31.8 20) -eq 12288)
    Check 'RAM: 16 GB PC' ((Get-VMRam 15.8 11) -eq 6144)
    Check 'RAM: 64 GB PC stops at 16' ((Get-VMRam 63.8 50) -eq 16384)
    Check 'RAM: not more than is free' ((Get-VMRam 31.8 9.5) -eq 8192)
    Check 'RAM: never less than Windows needs' ((Get-VMRam 15.8 2) -eq 4096)
    Check 'Threads' ((Get-VMThreads 16) -eq 8 -and (Get-VMThreads 4) -eq 2 -and (Get-VMThreads 64) -eq 16)
    $cards = [pscustomobject]@{ id = 1; name = 'Intel(R) UHD Graphics 770' }, [pscustomobject]@{ id = 2; name = 'NVIDIA GeForce RTX 3080' }
    Check 'Card: NVIDIA before Intel' ((Select-Card $cards).id -eq 2)
    Check 'Card: none named' ($null -eq (Select-Card @()))
    Check 'ISO: the real Downloads folder is searched' ((Get-DownloadFolders) -contains (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path)
    & {
        # Two folders, and a file that only claims to be large (it takes no space).
        $IsoFolder = Join-Path $env:TEMP "2pcin1case-test-$PID-iso"; $moved = Join-Path $env:TEMP "2pcin1case-test-$PID-moved"
        function Get-DownloadFolders { (Join-Path $moved 'missing'), $moved }
        New-Item -ItemType Directory -Path $moved | Out-Null
        try {
            $file = [IO.File]::Create((Join-Path $moved 'Win11_26H2_English_x64.iso'))
            & fsutil.exe sparse setflag $file.Name | Out-Null
            $file.SetLength(4GB); $file.Close()
            Check 'ISO: found in a moved Downloads folder' ((Find-WindowsIso).Name -eq 'Win11_26H2_English_x64.iso')
        } finally { foreach ($folder in $IsoFolder, $moved) { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue } }
    }
    $volumes = [pscustomobject]@{ Letter = 'C'; FileSystem = 'NTFS'; FreeGB = 300; Bus = 'NVMe' }, [pscustomobject]@{ Letter = 'E'; FileSystem = 'NTFS'; FreeGB = 900; Bus = 'USB' },
               [pscustomobject]@{ Letter = 'F'; FileSystem = 'exFAT'; FreeGB = 900; Bus = 'SATA' }, [pscustomobject]@{ Letter = 'G'; FileSystem = 'NTFS'; FreeGB = 50; Bus = 'SATA' }, [pscustomobject]@{ Letter = 'D'; FileSystem = 'NTFS'; FreeGB = 700; Bus = 'SATA' }
    Check 'Places: only fitting drives, the emptiest first' (((Select-Places $volumes) | ForEach-Object { $_.Letter }) -join '' -eq 'DC')
    $chosen = [pscustomobject]@{ Drive = ''; DiskGB = 0 }
    & {
        $answers = New-Object Collections.Queue (, @('c', '100'))
        function Get-Volumes { $volumes[0] }
        function Read-Host { $answers.Dequeue() }
        function Write-Host { }
        function Save-Settings { }
        try { Read-Place $chosen } catch { }
    }
    Check 'Places: a PC with only one fitting drive' ($chosen.Drive -eq 'C' -and $chosen.DiskGB -eq 100)
    Check 'Size: half on the Windows drive' ((Get-DefaultSize 300 $true) -eq 150 -and (Get-DefaultSize 700 $false) -eq 630)
    Check 'Size: the suggested one is always accepted' (-not @(100..140 | Where-Object { (Get-DefaultSize $_ $true) -lt 64 -or (Get-DefaultSize $_ $true) -gt $_ - 30 }).Count)
    $pc = [pscustomobject]@{ Build = 26200; Is64 = $true; MemoryGB = 31.8; Threads = 16; Virtualization = $true; Cards = @('NVIDIA GeForce RTX 3080') }
    Check 'PC: a good one' (-not @(Test-ThisPC $pc).Count)
    $pc.MemoryGB = 7.9; $pc.Build = 19045; $pc.Virtualization = $false; $pc.Cards = @('AMD Radeon RX 6800')
    $found = @(Test-ThisPC $pc)
    Check 'PC: every problem is named' (@($found | Where-Object { $_.Kind -eq 'Stop' }).Count -eq 3 -and @($found | Where-Object { $_.Kind -eq 'Note' }).Count -eq 1)
    Check 'On the chosen drive only files with our own name are made' (@([regex]::Matches((Get-Content "$root\scripts\Setup.ps1" -Raw), 'rive\)?\}?:\\(?!2PCin1Case)[A-Za-z]')).Count -eq 0)
    $named = @([regex]::Matches((Get-Content "$root\scripts\Setup.ps1" -Raw), 'rive\)?\}?:\\(2PCin1Case[^"]*)"') | ForEach-Object { $_.Groups[1].Value } | Where-Object { $_ -ne '2PCin1Case-setup-temp' })
    $remove = Get-Content "$root\scripts\Remove.ps1" -Raw
    Check 'Removing names everything that stays on the chosen drive' ($named.Count -ge 2 -and -not @($named | Where-Object { -not $remove.Contains($_) }).Count)
    Check 'The project is never inside a folder that gets deleted' ((Test-SafeRoot 'C:\2PCin1Case') -and (Test-SafeRoot "$env:ProgramFiles\2PCin1Case") -and -not (Test-SafeRoot $ServiceFolder) -and -not (Test-SafeRoot "$TalkFolder\x"))
    Check 'Passwords are strong enough and different' ((New-Password).Length -eq 11 -and (New-Password) -cne (New-Password) -and (New-Pin) -match '^\d{4}$')
    & {
        $place = Join-Path $env:TEMP "2pcin1case-test-$PID-programs"
        $ProgramsFolder = Join-Path $place 'programs'; $DataFolder = Join-Path $place 'data'; $SandboxFolder = Join-Path $place 'data\app'
        $ProgramList = [pscustomobject]@{ files = @(); microsoft = @(); sandbox = 'sandbox.zip'; openssh = 'openssh.zip' }
        $app = Join-Path $SandboxFolder 'AppSandbox'
        New-Item -ItemType Directory -Path $ProgramsFolder, "$place\zip\tools" | Out-Null
        try {
            foreach ($name in 'zip\AppSandbox.exe', 'zip\library.dll', 'zip\tools\agent.exe', 'programs\openssh.zip') { [IO.File]::WriteAllText((Join-Path $place $name), $name) }
            Compress-Archive -Path "$place\zip\*" -DestinationPath (Join-Path $ProgramsFolder 'sandbox.zip')
            & {
                function Expand-Archive([string]$LiteralPath, [string]$DestinationPath, [switch]$Force) {
                    New-Item -ItemType Directory -Force -Path $DestinationPath | Out-Null
                    [IO.File]::WriteAllText((Join-Path $DestinationPath 'AppSandbox.exe'), 'half')
                    throw 'The PC went off.'
                }
                try { Install-Programs } catch { }
            }
            Install-Programs
            $there = @(Get-ChildItem -LiteralPath $app -Recurse -File | ForEach-Object { $_.FullName.Substring($app.Length + 1) } | Sort-Object)
            Check 'Programs: complete after an interruption' (($there -join ' ') -eq 'AppSandbox.exe library.dll openssh.zip tools\agent.exe' -and [IO.File]::ReadAllText((Join-Path $app 'AppSandbox.exe')) -eq 'zip\AppSandbox.exe')
        } finally { Remove-Item -LiteralPath $place -Recurse -Force }
    }
    foreach ($file in $ProgramList.files) { if (Test-Path (Join-Path $ProgramsFolder $file.name)) { Check "Program $($file.name) is unchanged" (Test-Program (Join-Path $ProgramsFolder $file.name) $file.sha256) } }
}

# ---------- Taking the service away ----------
& {
    . (Join-Path $scripts 'Install-Service.ps1') -FunctionsOnly
    $steps = New-Object Collections.ArrayList
    $problem = & {
        # Nothing real is touched: these only leave their names here.
        function Stop-Service { [void]$steps.Add('stop') }
        function Start-Service { [void]$steps.Add('start') }
        function Close-Sandbox { throw 'The second Windows did not turn off.' }
        try { Stop-Everything } catch { $_.Exception.Message }
    }
    Check 'Service: it goes on when the second Windows does not turn off' ("$problem" -match 'did not turn off' -and ($steps -join ' ') -eq 'stop start')
    $text = Get-Content -LiteralPath (Join-Path $scripts 'Install-Service.ps1') -Raw
    Check 'Service: everything is off before anything is deleted' ($text -match '(?s)Going back to the older way.*?Stop-Everything\s+Remove-Everything')
}

# ---------- Sharing the memory, and turning on ----------
& {
    . (Join-Path $scripts 'Keep-SecondWindows.ps1') -FunctionsOnly
    Check 'Memory: enough on both sides' ((Select-MemoryAction 12 4 10 32 'here').Action -eq 'none')
    $a = Select-MemoryAction 12 1 10 32 'here';  Check 'Memory: ask while the owner is here' ($a.Action -eq 'ask' -and $a.To -eq 16)
    $a = Select-MemoryAction 12 1 10 32 'away';  Check 'Memory: grow while nobody is here' ($a.Action -eq 'grow' -and $a.To -eq 16)
    $a = Select-MemoryAction 16 8 2 32 'here';   Check 'Memory: give back when this PC needs it' ($a.Action -eq 'shrink' -and $a.To -eq 10)
    Check 'Memory: a 16 GB PC never grows it' ((Select-MemoryAction 6 1 5 16 'here').Action -eq 'none')
    $status = Read-GuestStatus @('"(PDH-CSV 4.0)","\\X\Memory\Available MBytes"', '"12/27/2026 10:00:00.000","2048.000000"', 'CLIENT CONNECTED', 'CLIENT DISCONNECTED')
    Check 'Status of the second Windows' ($status.Free -eq 2 -and -not $status.Connected)
    . (Join-Path $second 'play.ps1') -FunctionsOnly
    $packet = New-WakePacket '0A-1B-2C-3D-4E-5F'
    Check 'Signal: heard for this card' (Test-WakePacket $packet @('0A-1B-2C-3D-4E-5F'))
    Check 'Signal: not for another card' (-not (Test-WakePacket $packet @('0A-1B-2C-3D-4E-60')))
    Check 'Signal: a broken one is ignored' (-not (Test-WakePacket $packet[0..90] @('0A-1B-2C-3D-4E-5F')))
    Check 'This PC does not turn off without permission' (-not $MayTurnOff)
}

# ---------- The folder for the second PC ----------
& {
    . (Join-Path $scripts 'Common.ps1')
    $place = Join-Path $env:TEMP "2pcin1case-test-$PID-folder"
    $ProgramsFolder = Join-Path $place 'programs'; $SecondPCFolder = Join-Path $place 'For the second PC'
    function Get-NetIPConfiguration { }
    function Get-LanAdapter { 'LAN' }
    function Get-NetAdapter { [pscustomobject]@{ MacAddress = '0A-1B-2C-3D-4E-5F' } }
    function Get-Volume { }
    foreach ($name in 'Write-Good', 'Write-Note', 'Write-Warn') { Set-Item "function:$name" { } }
    New-Item -ItemType Directory -Path $ProgramsFolder, (Join-Path $SecondPCFolder 'files') | Out-Null
    try {
        foreach ($name in 'MoonlightSetup-6.2.0.exe', 'moonlight-x64.pack', 'moonlight-x86.pack') { [IO.File]::WriteAllText((Join-Path $ProgramsFolder $name), 'x') }
        $settings = [pscustomobject]@{ VmPin = '1234'; UsbPassword = 'usb'; WindowsUser = 'second'; WindowsPassword = 'secret' }
        foreach ($round in 1, 2) { Save-SecondPCPackage $settings 'Second-PC' '10.0.0.5' }   # also when it is made again
        $made = (Join-Path $SecondPCFolder 'files\settings.txt'), (Join-Path $SecondPCFolder 'My Windows password.txt')
        Check 'Folder for the second PC: complete' ([IO.File]::ReadAllText($made[0]) -match 'USB_PASSWORD=usb' -and [IO.File]::ReadAllText($made[1]) -match 'secret')
        $others = @($made | ForEach-Object { (Get-Acl -LiteralPath $_).Access } | Where-Object { 'S-1-5-18', 'S-1-5-32-544', [Security.Principal.WindowsIdentity]::GetCurrent().User.Value -notcontains $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value })
        Check 'Folder for the second PC: other accounts cannot read the passwords' (-not $others.Count -and -not @($made | Where-Object { -not (Get-Acl -LiteralPath $_).AreAccessRulesProtected }).Count)
    } finally { Remove-Item -LiteralPath $place -Recurse -Force }
}

# ---------- Messages between the second PC and the second Windows ----------
& {
    . (Join-Path $scripts 'Show-Usb.ps1') -FunctionsOnly
    . (Join-Path $second 'usb.ps1') -FunctionsOnly
    $ask = [guid]::NewGuid().ToString('N')
    $drive = New-Object PSObject -Property @{ Letter = 'E'; Label = 'My stick'; Path = 'E:\' }
    $message = New-UsbMessage 'secret' @($drive) @('now 1920x1080x60') 'screen' $ask
    $read = Read-UsbMessage $message 'secret'
    Check 'Message: read completely' ($read.Ask -eq $ask -and $read.Drives[0].Letter -eq 'E' -and $read.Drives[0].Label -eq 'My stick' -and $read.Screen[0] -eq 'now 1920x1080x60')
    Check 'Message: a wrong password is refused' (-not (Read-UsbMessage $message 'other'))
    $changed = [byte[]]$message.Clone(); $changed[$changed.Length - 1] = $changed[$changed.Length - 1] -bxor 1
    Check 'Message: a changed one is refused' (-not (Read-UsbMessage $changed 'secret'))
    $answer = New-UsbAnswer 'secret' $ask "game|$GamePicture"
    Check 'Answer: accepted' ((Read-Answer $answer 'secret' $ask) -eq "game|$GamePicture")
    Check 'Answer: an old one is refused' (-not (Read-Answer $answer 'secret' ('0' * 32)))
    & {
        $found = $true
        function Test-SecondPCName { $found }
        $first = Get-SecondPCPath 'OLD-PC' '10.0.0.7'
        $found = $false
        Check 'Drives: the same path when the name is not found for a moment' ($first -eq '\\OLD-PC' -and (Get-SecondPCPath 'OLD-PC' '10.0.0.7') -eq $first)
        Check 'Drives: the address when the name does not lead there' ((Get-SecondPCPath 'OLD-PC' '10.0.0.8') -eq '\\10.0.0.8')
    }
    Check 'Answer: only fixed words' (-not (Read-Answer (New-UsbAnswer 'secret' $ask 'game|1600x900x60|20000; calc') 'secret' $ask))
}

# ---------- INSTALL on the second PC ----------
& {
    . (Join-Path $second 'install.ps1') -FunctionsOnly
    $stick = Join-Path $env:TEMP "2pcin1case-test-$PID-stick.txt"; $saved = Join-Path $env:TEMP "2pcin1case-test-$PID-saved.txt"
    try {
        [IO.File]::WriteAllLines($stick, [string[]]@('VM_IP=10.0.0.5', 'LIGHT_GAMES=auto'))
        Copy-Settings $stick $saved
        Check 'INSTALL: the first time everything comes from the stick' (([IO.File]::ReadAllLines($saved) -join ' ') -eq 'VM_IP=10.0.0.5 LIGHT_GAMES=auto')
        [IO.File]::WriteAllLines($saved, [string[]]@('VM_IP=10.0.0.4', 'LIGHT_GAMES = off'))
        Copy-Settings $stick $saved
        Check 'INSTALL: the choice for games on this PC stays' (([IO.File]::ReadAllLines($saved) -join ' ') -eq 'VM_IP=10.0.0.5 LIGHT_GAMES = off')
    } finally { [IO.File]::Delete($stick); [IO.File]::Delete($saved) }
}

# ---------- The picture on the second PC ----------
& {
    . (Join-Path $second 'play.ps1') -FunctionsOnly
    Check 'Picture: sharp on a 1920x1080 screen' ((Get-StreamArguments '10.0.0.5' @(1920, 1080, 60)) -match '--1080 --fps 60 --bitrate 40000')
    Check 'Picture: sharp on a 2560x1440 screen' ((Get-StreamArguments '10.0.0.5' @(2560, 1440, 60)) -match '--1440')
    Check 'Picture: lighter during a game' ((Get-StreamArguments '10.0.0.5' @(1920, 1080, 60) 'game|1600x900x60|20000') -match '--resolution 1600x900 --fps 60 --bitrate 20000')
    Check 'Picture: lighter only on old Windows' ((Test-LightGames 'auto' '6.1.7601') -and -not (Test-LightGames 'auto' '10.0.26200') -and (Test-LightGames 'on' '10.0.26200') -and -not (Test-LightGames 'off' '6.1.7601'))
    $best = Select-ScreenMode @(@(1920, 1080, 50), @(1920, 1080, 60), @(2560, 1440, 60)) @(1920, 1080)
    Check 'Screen: the best size of the monitor' (($best -join 'x') -eq '1920x1080x60')
    . (Join-Path $second 'install.ps1') -FunctionsOnly
    $advice = foreach ($result in $null, 3010, 1603) {
        & {
            function Test-Path { "$args" -notmatch 'ucrtbase' }
            function Start-AsAdmin { $result }
            function Say { }
            try { Install-Runtime ([Version]'6.1.7601') 'x64' } catch { $_.Exception.Message }
        }
    }
    Check 'Windows 7: restart when the update needs it' ($advice[0] -match '^Restart this PC' -and $advice[1] -match '^Restart this PC' -and $advice[2] -match 'result 1603')
}

# ---------- The Windows service can be built ----------
$output = Join-Path $env:TEMP "2pcin1case-test-$PID.exe"
& "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe" /nologo /target:exe /platform:x64 /reference:System.ServiceProcess.dll "/out:$output" (Join-Path $scripts 'Service.cs') | Out-Null
Check 'The service can be built' ($LASTEXITCODE -eq 0)
[IO.File]::Delete($output)

Write-Host "$script:good checks passed, $script:bad failed."
exit [int]($script:bad -gt 0)
