# Installs and prepares the streaming program, and accepts the second PC by its pairing code.
# Runs inside the second Windows.
param(
    [ValidateSet('Install', 'Pair', 'Info')][string]$Action = 'Install',
    [string]$Settings = (Join-Path $PSScriptRoot 'stream.json'),
    [string]$Files = $PSScriptRoot,
    [int]$Minutes = 5
)
$ErrorActionPreference = 'Stop'

$product = @{ Folder = "$env:ProgramFiles\Sunshine"; Service = 'SunshineService'; Installer = 'Sunshine*.msi' }
$page = 'https://127.0.0.1:47990'

# Changes one line of the settings file, or adds it. Other lines stay as they are.
function Set-ConfigLine([string]$File, [string]$Name, [string]$Value) {
    $lines = @()
    if (Test-Path -LiteralPath $File) { $lines = @([IO.File]::ReadAllLines($File)) }
    $lines = @($lines | Where-Object { $_ -notmatch "^\s*$([regex]::Escape($Name))\s*=" })
    if ($Value -ne '') { $lines += "$Name = $Value" }
    [IO.File]::WriteAllLines($File, [string[]]$lines, (New-Object Text.UTF8Encoding $false))
}

# Talks to the local streaming page. Returns @{ Status; Data }.
function Invoke-Page([string]$Method, [string]$Path, $Body) {
    $folder = Join-Path $env:TEMP ('stream-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $folder | Out-Null
    try {
        $config = @('silent', 'insecure', 'max-time = 90', "request = `"$Method`"", "url = `"$page$Path`"",
                    "output = `"$(("$folder\answer") -replace '\\', '/')`"", 'write-out = "%{http_code}"')
        $config += "user = `"$($login.StreamUser):$($login.StreamPassword)`""
        if ($Body) {
            [IO.File]::WriteAllText("$folder\body", ($Body | ConvertTo-Json -Compress))
            $config += 'header = "Content-Type: application/json"', "data-binary = `"@$(("$folder\body") -replace '\\', '/')`""
        }
        [IO.File]::WriteAllLines("$folder\config", [string[]]$config)
        $status = & "$env:SystemRoot\System32\curl.exe" --config "$folder\config"
        $data = $null
        if (Test-Path "$folder\answer") { try { $data = Get-Content "$folder\answer" -Raw | ConvertFrom-Json } catch { } }
        @{ Status = [int]"0$status"; Data = $data }
    } finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
}

function Wait-Page([int]$Seconds = 90) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        $answer = Invoke-Page GET '/api/config'
        if ($answer.Status -eq 200) { return }
        Start-Sleep -Seconds 3
    } while ((Get-Date) -lt $deadline)
    throw "Sunshine did not answer correctly (code $($answer.Status))."
}

function Install-Program([string]$Pattern, [string[]]$Arguments) {
    $file = Get-ChildItem -LiteralPath $Files -Filter $Pattern -File | Select-Object -First 1
    if (-not $file) { throw "Installer not found: $Pattern" }
    if ($file.Extension -eq '.msi') { $run = Start-Process msiexec.exe -ArgumentList (@('/i', "`"$($file.FullName)`"") + $Arguments) -Wait -PassThru }
    else { $run = Start-Process -FilePath $file.FullName -ArgumentList $Arguments -Wait -PassThru }
    if (0, 1641, 3010 -notcontains $run.ExitCode) { throw "$($file.Name) failed with code $($run.ExitCode)." }
}

try {
    if ($Action -eq 'Info') {
        $ip = Get-NetIPConfiguration | Where-Object { $_.IPv4DefaultGateway } | Select-Object -First 1
        "IP=$($ip.IPv4Address.IPAddress)"
        "GPU=$((Get-CimInstance Win32_VideoController | ForEach-Object { $_.Name }) -join ', ')"
        exit 0
    }

    $login = Get-Content -LiteralPath $Settings -Raw | ConvertFrom-Json

    if ($Action -eq 'Install') {
        # A virtual PC should not sleep, so hide Sleep. Shut down stays: the main PC turns it on again when it is needed.
        Get-NetConnectionProfile | ForEach-Object { Set-NetConnectionProfile -InterfaceIndex $_.InterfaceIndex -NetworkCategory Private }
        & powercfg.exe /change standby-timeout-ac 0
        & powercfg.exe /change monitor-timeout-ac 0
        & powercfg.exe /hibernate off
        foreach ($name in 'HideSleep', 'HideHibernate') {
            $key = "HKLM:\SOFTWARE\Microsoft\PolicyManager\default\Start\$name"
            if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
            Set-ItemProperty -Path $key -Name value -Value 1 -Type DWord
        }
        # Setup access goes through the main PC only, so close it for the rest of the home network.
        Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { "$($_.Name) $($_.DisplayName)" -match 'OpenSSH|sshd' -and $_.Direction -eq 'Inbound' } |
            ForEach-Object { Disable-NetFirewallRule -Name $_.Name }

        if (-not (Get-Service $product.Service -ErrorAction SilentlyContinue)) {
            'Installing Sunshine...'
            Install-Program $product.Installer @('/qn', '/norestart')
        }
        if (-not (Get-Service ViGEmBus -ErrorAction SilentlyContinue)) {
            'Installing the game controller driver...'
            try { Install-Program 'ViGEmBus*.exe' @('/exenoui', '/qn', '/norestart') }
            catch { "NOTE: game controllers may not work: $($_.Exception.Message)" }
        }

        Stop-Service $product.Service -Force
        & (Join-Path $product.Folder 'sunshine.exe') --creds $login.StreamUser $login.StreamPassword | Out-Null
        $conf = Join-Path $product.Folder 'config\sunshine.conf'
        Set-ConfigLine $conf 'sunshine_name' $login.StreamName
        Set-ConfigLine $conf 'origin_web_ui_allowed' 'pc'
        Set-ConfigLine $conf 'gamepad_driver' 'vigembus'
        # Sharper text and games for about 2 ms more work per picture (measured on an RTX 3080). Only used with NVIDIA cards.
        Set-ConfigLine $conf 'nvenc_preset' '4'
        Set-ConfigLine $conf 'nvenc_twopass' 'full_res'
        Start-Service $product.Service
        Wait-Page
        'Sunshine is ready.'
        exit 0
    }

    # Pair: wait for the second PC. Only a PC that knows the 4-digit code is accepted.
    Wait-Page
    $deadline = (Get-Date).AddMinutes($Minutes)
    while ((Get-Date) -lt $deadline) {
        $waiting = Invoke-Page GET '/api/pin'
        foreach ($pairing in @($waiting.Data.pairings | Where-Object { $_ })) {
            $answer = Invoke-Page POST '/api/pin' @{ pairing_id = $pairing.id; pin = "$($login.Pin)"; name = 'Second PC' }
            if ($answer.Data.status -eq $true) { 'PAIRED'; exit 0 }
        }
        Start-Sleep -Seconds 2
    }
    exit 2
} catch {
    "FAILED: $($_.Exception.Message)"
    exit 1
}
