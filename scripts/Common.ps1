# Shared helpers for the automatic setup. Loaded by the other scripts; not run directly.
$ErrorActionPreference = 'Stop'

# The service uses a protected copy of these scripts in Program Files. There, service.json says where the main folder is.
$ServiceName    = '2PCin1Case'
$ServiceFolder  = "$env:ProgramFiles\2PCin1Case Service"
$TalkFolder     = "$env:ProgramData\2PCin1Case Service"          # questions from the service to the signed-in owner (only the service writes here)
$OwnerFolder    = Join-Path $TalkFolder 'owner'         # answers of the owner (the service only reads here)
$OwnerOffFile   = Join-Path $OwnerFolder 'off.txt'      # exists while the owner wants the second Windows to stay off
$OwnerOnFile    = Join-Path $OwnerFolder 'on.txt'       # a new date in it asks the service to turn the second Windows on
$ServiceInfo    = if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'service.json')) { Get-Content -LiteralPath (Join-Path $PSScriptRoot 'service.json') -Raw | ConvertFrom-Json }
$RunAsService   = $false                                 # set to $true by the keeper when the service started it
$Root           = if ($ServiceInfo) { $ServiceInfo.Root } else { Split-Path $PSScriptRoot }
$Auto           = Join-Path $Root 'scripts'
$DataFolder     = Join-Path $Root 'data'                 # settings, passwords and logs of this PC; never publish it
$SettingsFile   = Join-Path $DataFolder 'settings.json'
$PasswordsFile  = Join-Path $DataFolder 'Passwords.txt'
$ProgramsFolder = Join-Path $Root 'programs'             # the programs of others that 2PCin1Case uses, see THIRD-PARTY-NOTICES.md
$SandboxFolder  = Join-Path $DataFolder 'app'
$IsoFolder      = Join-Path $Root 'ISO'
$SecondPCFolder  = Join-Path $Root 'For the second PC'
$HostJson       = "$env:ProgramData\AppSandbox\host.json"
$VMName         = 'Second-PC'
$KeeperOffFile  = Join-Path $DataFolder 'keeper-off.txt'   # while this file exists, Keep-SecondWindows.ps1 stops itself
$KeeperLockFile = Join-Path $DataFolder 'keeper.lock'

# The service folders are made new and deleted as a whole, so the project itself must never be inside them.
function Test-SafeRoot([string]$Path) {
    foreach ($folder in $ServiceFolder, $TalkFolder) { if ("$($Path.TrimEnd('\'))\".StartsWith("$folder\", [StringComparison]::OrdinalIgnoreCase)) { return $false } }
    $true
}
if (-not $ServiceInfo -and -not (Test-SafeRoot $Root)) { throw 'Move the 2PCin1Case folder to another place, for example C:\2PCin1Case, and start it from there.' }

# ---------- Messages ----------
function Write-Step([string]$Text) { Write-Host "`n== $Text" -ForegroundColor Cyan }
function Write-Good([string]$Text) { Write-Host "   OK: $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "   $Text" -ForegroundColor Gray }
function Write-Warn([string]$Text) { Write-Host "   NOTE: $Text" -ForegroundColor Yellow }

function Assert-Admin {
    $me = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Please start this with its .cmd file, so Windows can ask for permission.'
    }
}

# ---------- Saved settings (passwords and pairing codes) ----------
function New-RandomText([string]$Alphabet, [int]$Length) {
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $bytes = New-Object byte[] ($Length * 4)
    $rng.GetBytes($bytes)
    $rng.Dispose()
    -join (0..($Length - 1) | ForEach-Object { $Alphabet[[int]([BitConverter]::ToUInt32($bytes, $_ * 4) % $Alphabet.Length)] })
}
# Easy to type: one capital letter, small letters and digits without look-alikes, one digit at the end.
function New-Password {
    (New-RandomText 'ABCDEFGHJKMNPQRSTUVWXYZ' 1) + (New-RandomText 'abcdefghjkmnpqrstuvwxyz23456789' 9) + (New-RandomText '23456789' 1)
}
function New-Pin { New-RandomText '0123456789' 4 }

# Only Administrators, Windows itself and the current user can open the file.
function Protect-File([string]$Path) {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls.exe $Path /inheritance:r /grant:r "*S-1-5-18:F" "*S-1-5-32-544:F" "*${sid}:F" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Could not protect $Path" }
}

function Save-Settings($Settings) {
    New-Item -ItemType Directory -Force -Path $DataFolder | Out-Null
    if (-not (Test-Path -LiteralPath $SettingsFile)) { New-Item -ItemType File -Path $SettingsFile | Out-Null; Protect-File $SettingsFile }
    [IO.File]::WriteAllText($SettingsFile, ($Settings | ConvertTo-Json), (New-Object Text.UTF8Encoding $false))
}

function Get-Settings([switch]$CreateIfMissing) {
    if ((Test-Path -LiteralPath $SettingsFile) -and (Get-Item -LiteralPath $SettingsFile).Length -gt 0) {
        return Get-Content -LiteralPath $SettingsFile -Raw | ConvertFrom-Json
    }
    if (-not $CreateIfMissing) { throw 'Run "1 - SET UP this PC.cmd" first.' }
    $new = [pscustomobject]@{
        WindowsUser = 'second'; WindowsPassword = New-Password
        StreamUser  = 'second'; StreamPassword  = New-Password
        VmPin = New-Pin
        Drive = ''; DiskGB = 0; VmIp = ''
    }
    Save-Settings $new
    $new
}

# The password that only the second Windows and the second PC know. It signs their messages and opens the USB drives.
function Get-UsbPassword($Settings) {
    if (-not $Settings.UsbPassword) {
        $Settings | Add-Member -NotePropertyName UsbPassword -NotePropertyValue ((New-Password) + (New-RandomText 'ABCDEFGHJKMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789' 16)) -Force
        Save-Settings $Settings
    }
    $Settings.UsbPassword
}

function Save-PasswordsFile($Settings) {
    if (-not (Test-Path -LiteralPath $PasswordsFile)) { New-Item -ItemType File -Path $PasswordsFile | Out-Null; Protect-File $PasswordsFile }
    $text = @(
        'Keep this file private.', '',
        "Second Windows user:      $($Settings.WindowsUser)",
        "Second Windows password:  $($Settings.WindowsPassword)", '',
        "Streaming page user:         $($Settings.StreamUser)",
        "Streaming page password:     $($Settings.StreamPassword)",
        '(Only for https://localhost:47990 inside the second Windows.)'
    )
    [IO.File]::WriteAllLines($PasswordsFile, [string[]]$text, (New-Object Text.UTF8Encoding $false))
}

# ---------- App Sandbox ----------
function Invoke-Sandbox([string]$Method, [string]$Path, $Body) {
    $info = Get-Content -LiteralPath $HostJson -Raw | ConvertFrom-Json
    $request = @{
        Uri = $info.endpoint.TrimEnd('/') + $Path; Method = $Method; TimeoutSec = 60
        Headers = @{ Authorization = "Bearer $($info.token)" }
    }
    if ($Body) {
        $request.ContentType = 'application/json'
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Compress))
    }
    try { Invoke-RestMethod @request }
    catch [Net.WebException] {
        $response = $_.Exception.Response
        if (-not $response) { throw }
        $details = if ($_.ErrorDetails) { $_.ErrorDetails.Message } else { $_.Exception.Message }
        $problem = New-Object Exception "App Sandbox answered $([int]$response.StatusCode): $details"
        $problem.Data['Status'] = [int]$response.StatusCode
        throw $problem
    }
}

# Returns nothing when the VM does not exist.
function Get-SandboxVM([string]$Name = $VMName) {
    try { Invoke-Sandbox GET ('/v1/vms/' + [uri]::EscapeDataString($Name)) }
    catch { if ($_.Exception.Data['Status'] -eq 404) { return $null }; throw }
}

# True when "2 - Always ready ON.cmd" was used. A service that is only waiting to be removed does not count.
function Test-ServiceInstalled { (Test-Path -LiteralPath (Join-Path $ServiceFolder 'SecondPCService.exe')) -and [bool](Get-Service -Name $ServiceName -ErrorAction SilentlyContinue) }

function Start-SandboxApp([int]$Seconds = 120) {
    if (-not (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue)) {
        if (-not $RunAsService -and (Test-ServiceInstalled)) {
            if ("$((Get-Service -Name $ServiceName).Status)" -ne 'Running') { Start-Service -Name $ServiceName }   # the service opens App Sandbox itself
        } else {
            $exe = Join-Path $(if ($RunAsService) { $ServiceFolder } else { $SandboxFolder }) 'AppSandbox\AppSandbox.exe'
            if (-not (Test-Path -LiteralPath $exe)) { throw "App Sandbox was not found: $exe" }
            if ($RunAsService) { Start-Process -FilePath $exe -ArgumentList '--headless' -WorkingDirectory (Split-Path $exe) -WindowStyle Hidden }
            else { Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe) -WindowStyle Minimized }
        }
    }
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ($true) {
        try {
            Invoke-Sandbox GET '/v1/version' | Out-Null
            # The service makes this file; the owner keeps the right to read it, like before the service existed.
            if ($RunAsService -and $ServiceInfo.OwnerSid) { & icacls.exe $HostJson /grant "*$($ServiceInfo.OwnerSid):R" | Out-Null }
            return
        }
        catch { if ((Get-Date) -ge $deadline) { throw "App Sandbox did not answer: $($_.Exception.Message)" } }
        Start-Sleep -Seconds 3
    }
}

# Shuts the VM down normally. Returns $true when it is off.
# -ByOwner: the service then leaves it off until the owner starts it again or this PC restarts.
function Stop-SandboxVM([int]$Minutes = 4, [switch]$ByOwner) {
    if ($ByOwner -and (Test-Path -LiteralPath $OwnerFolder)) { Set-Content -LiteralPath $OwnerOffFile -Value (Get-Date -Format s) }
    $vm = Get-SandboxVM
    if (-not $vm -or -not $vm.running) { return $true }
    Invoke-Sandbox POST "/v1/vms/$VMName/shutdown" | Out-Null
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 5
        $vm = Get-SandboxVM
        if (-not $vm -or -not $vm.running) { return $true }
    }
    $false
}

function Get-LanAdapter {
    $adapter = Get-NetAdapter -Physical | Where-Object { $_.Status -eq 'Up' -and $_.MediaType -eq '802.3' } | Select-Object -First 1
    if (-not $adapter) { throw 'The LAN cable is not connected to this PC.' }
    $adapter.Name
}

# After the VM turns off, App Sandbox needs some seconds to give the network card back to this PC.
# Starting the VM too early makes it lose its network, so wait until this PC has its own address again.
function Wait-LanAdapter([int]$Seconds = 25) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        $name = try { Get-LanAdapter } catch { '' }
        if ($name -and (Get-NetIPAddress -InterfaceAlias $name -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { "$($_.AddressState)" -eq 'Preferred' -and $_.IPAddress -notlike '169.254.*' })) { Start-Sleep -Seconds 3; return }
        Start-Sleep -Seconds 1
    }
}

# Turns the VM on and makes sure that it has a network.
# After a crash App Sandbox can start it without a network and then saves that (networkMode 0), so it is repaired here.
function Start-SecondWindows([int]$Minutes = 5) {
    if (-not $RunAsService -and (Test-ServiceInstalled)) {
        # The service turns it on and repairs it. Only tell it that the owner wants it on, and wait.
        Remove-Item -LiteralPath $OwnerOffFile -Force -ErrorAction SilentlyContinue
        Set-Content -LiteralPath $OwnerOnFile -Value (Get-Date -Format s)
        $deadline = (Get-Date).AddMinutes($Minutes + 5)
        while ((Get-Date) -lt $deadline) {
            $vm = try { Get-SandboxVM } catch { $null }
            if ($vm -and $vm.state -eq 'online' -and $vm.networkMode -ne 0) { return }
            Start-Sleep -Seconds 5
        }
        throw "The second Windows did not start. See $ServiceFolder\logs\keeper.txt"
    }
    foreach ($try in 1..3) {
        $vm = Get-SandboxVM
        if (-not $vm) { throw 'The second Windows does not exist in App Sandbox.' }
        if ($vm.state -eq 'stopped') {
            Wait-LanAdapter
            if ($vm.networkMode -ne 2) { Invoke-Sandbox PUT "/v1/vms/$VMName" @{ networkMode = 2; netAdapter = (Get-LanAdapter) } | Out-Null }
            Invoke-Sandbox POST "/v1/vms/$VMName/start" @{ openDisplay = $false } | Out-Null
        }
        $begin = Get-Date
        do {
            Start-Sleep -Seconds 5
            $vm = Get-SandboxVM
            $passed = ((Get-Date) - $begin).TotalSeconds
            if ($vm.state -eq 'stopped' -and $passed -ge 40) { throw 'App Sandbox could not start the second Windows. Close some programs to free memory.' }
        } until ($vm.state -eq 'online' -or $passed -ge $Minutes * 60)
        if ($vm.networkMode -ne 0) { return }
        if (-not (Stop-SandboxVM)) { throw 'The second Windows has no network and did not turn off.' }
    }
    throw 'The second Windows still has no network after 3 tries.'
}

# ---------- Commands inside the second Windows (SSH, only through this PC) ----------
function Get-GuestKey {
    $source = "$env:ProgramData\AppSandbox\ssh\id_appsandbox"
    if (-not (Test-Path -LiteralPath $source)) { throw "The App Sandbox key was not found: $source" }
    $folder = Join-Path $env:TEMP '2pcin1case-setup'
    New-Item -ItemType Directory -Force -Path $folder | Out-Null
    $copy = Join-Path $folder 'key'
    if (Test-Path -LiteralPath $copy) { Remove-Item -LiteralPath $copy -Force }
    Copy-Item -LiteralPath $source -Destination $copy
    Protect-File $copy
    $copy
}

function Get-GuestLink {
    $ssh = Invoke-Sandbox GET "/v1/vms/$VMName/sshInfo"
    [pscustomobject]@{
        Port = [int]$ssh.port; State = [int]$ssh.sshState; Target = "$($ssh.user)@127.0.0.1"
    }
}

$SshOptions = @('-o', 'BatchMode=yes', '-o', 'StrictHostKeyChecking=no', '-o', 'UserKnownHostsFile=NUL',
                '-o', 'LogLevel=ERROR', '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=20')

# Runs a command in the second Windows. The exit code is in $LASTEXITCODE.
function Invoke-Guest([string]$Command) {
    $link = Get-GuestLink
    $key  = Get-GuestKey
    try { & "$env:SystemRoot\System32\OpenSSH\ssh.exe" -n @SshOptions -i $key -p $link.Port $link.Target $Command }
    finally { Remove-Item -LiteralPath $key -Force -ErrorAction SilentlyContinue }
}

function Copy-ToGuest([string]$Folder) {
    $link = Get-GuestLink
    $key  = Get-GuestKey
    Push-Location -LiteralPath $Folder
    try {
        $names = @(Get-ChildItem -File | ForEach-Object { $_.Name })
        & "$env:SystemRoot\System32\OpenSSH\scp.exe" @SshOptions -i $key -P $link.Port @names "$($link.Target):C:/2PCin1Case-Setup/"
        if ($LASTEXITCODE -ne 0) { throw 'Copying files into the second Windows failed.' }
    } finally {
        Pop-Location
        Remove-Item -LiteralPath $key -Force -ErrorAction SilentlyContinue
    }
}

function Wait-Guest([int]$Minutes = 20) {
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        $vm = Get-SandboxVM
        if ($vm -and $vm.state -eq 'online') {
            $state = (Get-GuestLink).State
            if ($state -eq 3) { throw 'Remote setup access could not be installed in the second Windows.' }
            if ($state -eq 4) {
                $answer = Invoke-Guest 'echo ready'
                if ($LASTEXITCODE -eq 0 -and "$answer" -match 'ready') { return }
            }
        }
        Start-Sleep -Seconds 8
    }
    throw "The second Windows did not become ready in $Minutes minutes."
}

# ---------- Folder for the second PC ----------
function Save-SecondPCPackage($Settings, [string]$StreamName, [string]$Ip) {
    $myIp = (Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway -and $_.NetAdapter.Status -eq 'Up' } | Select-Object -First 1).IPv4Address.IPAddress
    $lines = @(
        "VM_NAME=$StreamName", "VM_IP=$Ip", "VM_PIN=$($Settings.VmPin)",
        "HOST_NAME=$env:COMPUTERNAME", "HOST_IP=$myIp",
        "HOST_MAC=$((Get-NetAdapter -Name (Get-LanAdapter)).MacAddress)",   # lets the second PC turn this PC on
        "USB_PASSWORD=$(Get-UsbPassword $Settings)",                       # lets the second Windows show the USB drives of the second PC
        'LIGHT_GAMES=auto',                                                # a lighter picture during games and internet programs: auto (only before Windows 10), on or off
        'LID_FIX=auto'                                                     # turns off programs that make the monitor dark when the lid is closed: auto, on or off
    )
    $files = Join-Path $SecondPCFolder 'files'
    # These two are protected before a password is in them.
    foreach ($file in (Join-Path $files 'settings.txt'), (Join-Path $SecondPCFolder 'My Windows password.txt')) { [IO.File]::WriteAllText($file, ''); Protect-File $file }
    foreach ($name in 'MoonlightSetup-6.2.0.exe', 'moonlight-x64.pack', 'moonlight-x86.pack') { Copy-Item -LiteralPath (Join-Path $ProgramsFolder $name) -Destination $files -Force }
    foreach ($update in Get-ChildItem -LiteralPath $ProgramsFolder -Filter 'Windows6.1-KB2999226-*.msu' -ErrorAction SilentlyContinue) { Copy-Item -LiteralPath $update.FullName -Destination $files -Force }
    [IO.File]::WriteAllLines((Join-Path $files 'settings.txt'), [string[]]$lines)
    [IO.File]::WriteAllLines((Join-Path $SecondPCFolder 'My Windows password.txt'), [string[]]@("User:      $($Settings.WindowsUser)", "Password:  $($Settings.WindowsPassword)"))
    Write-Good "The folder for the second PC is ready: $SecondPCFolder"

    Write-Note 'It contains passwords, so it is only copied to a USB stick when you say so.'
    $sticks = @(Get-Volume | Where-Object { $_.DriveType -eq 'Removable' -and $_.DriveLetter -and $_.SizeRemaining -gt 300MB })
    if ($sticks.Count -eq 1 -and (Read-Host "   Copy it to the USB stick $($sticks[0].DriveLetter): ($($sticks[0].FileSystemLabel)) now? Y or N") -match '^[yY]') {
        $target = "$($sticks[0].DriveLetter):\For the second PC"
        New-Item -ItemType Directory -Force -Path $target | Out-Null
        foreach ($item in Get-ChildItem -LiteralPath $SecondPCFolder) { Copy-Item -LiteralPath $item.FullName -Destination $target -Recurse -Force }
        Write-Good "Copied to $target"
    } else {
        Write-Warn "Copy the folder 'For the second PC' to a USB stick and run INSTALL.cmd from it on the second PC."
    }
}
