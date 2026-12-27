# Lets the second Windows show the USB drives that are plugged into the second PC.
# On this PC (no parameters): puts Show-Usb.ps1 into the second Windows, which must be on. Nothing restarts.
# -InGuest is the part that runs inside the second Windows. -Remove takes it away there.
param([switch]$InGuest, [switch]$Remove)
$ErrorActionPreference = 'Stop'

if ($InGuest) {
    $task = '2PCin1Case USB drives'
    $rule = 'MyWindowsUSB'
    $folder = "$env:ProgramFiles\MyWindowsUSB"
    $data = "$env:ProgramData\MyWindowsUSB"
    $powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    try {
        Stop-ScheduledTask -TaskName $task -ErrorAction SilentlyContinue
        Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'MyWindowsUSB\\Show-Usb\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Get-CimInstance Win32_Process -Filter "Name='cmd.exe'" | Where-Object { $_.CommandLine -match 'MyWindowsUSB\\Usb-Loop\.cmd' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
        Remove-NetFirewallRule -Name $rule -ErrorAction SilentlyContinue
        if ($Remove) { [IO.File]::Delete("$folder\usb.json"); [IO.File]::Delete("$folder\Show-Usb.ps1"); [IO.File]::Delete("$folder\Usb-Loop.cmd"); 'Removed.'; exit 0 }

        New-Item -ItemType Directory -Path $folder, $data -Force | Out-Null
        & icacls.exe $data /grant '*S-1-5-32-545:(OI)(CI)M' | Out-Null   # its log is written without administrator rights
        Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Show-Usb.ps1'), (Join-Path $PSScriptRoot 'Usb-Loop.cmd') -Destination $folder -Force
        [IO.File]::Copy((Join-Path $PSScriptRoot 'usb.json'), "$folder\usb.json", $true)
        [IO.File]::Delete((Join-Path $PSScriptRoot 'usb.json'))
        $user = (Get-CimInstance Win32_ComputerSystem).UserName
        if (-not $user) { $user = "$env:COMPUTERNAME\second" }
        & icacls.exe "$folder\usb.json" /inheritance:r /grant:r '*S-1-5-18:F' '*S-1-5-32-544:F' "${user}:R" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'The password file could not be protected.' }

        # The second PC may send its message, only from the home network and only to the program that waits for it.
        New-NetFirewallRule -Name $rule -DisplayName '2PCin1Case: USB drives of the second PC' -Direction Inbound -Action Allow -Protocol UDP -LocalPort 47995 -RemoteAddress LocalSubnet -Profile Any -Program $powershell | Out-Null
        $action = New-ScheduledTaskAction -Execute 'conhost.exe' -Argument "--headless $env:SystemRoot\System32\cmd.exe /d /c `"$folder\Usb-Loop.cmd`""
        $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive   # without administrator rights, so that Explorer sees the drives
        $settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -RestartCount 99 -RestartInterval (New-TimeSpan -Minutes 1)
        Register-ScheduledTask -TaskName $task -Action $action -Principal $principal -Settings $settings -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) -Force | Out-Null
        Start-ScheduledTask -TaskName $task
        for ($i = 0; $i -lt 20 -and -not (Get-NetUDPEndpoint -LocalPort 47995 -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 1 }
        if (-not (Get-NetUDPEndpoint -LocalPort 47995 -ErrorAction SilentlyContinue)) { throw 'The background program did not start.' }
        'READY'
        exit 0
    } catch { "FAILED: $($_.Exception.Message)"; exit 1 }
}

. (Join-Path $PSScriptRoot 'Common.ps1')
$settings = Get-Settings
$password = Get-UsbPassword $settings
$stage = Join-Path $env:TEMP ('2pcin1case-usb-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Show-Usb.ps1'), (Join-Path $PSScriptRoot 'Usb-Loop.cmd'), (Join-Path $PSScriptRoot 'Setup-Usb.ps1') -Destination $stage
    $file = Join-Path $stage 'usb.json'
    New-Item -ItemType File -Path $file | Out-Null
    Protect-File $file
    [IO.File]::WriteAllText($file, (@{ Password = $password } | ConvertTo-Json))
    Invoke-Guest 'if not exist C:\2PCin1Case-Setup mkdir C:\2PCin1Case-Setup' | Out-Null
    Copy-ToGuest $stage
} finally { foreach ($item in [IO.Directory]::GetFiles($stage)) { [IO.File]::Delete($item) }; [IO.Directory]::Delete($stage) }
$option = if ($Remove) { ' -Remove' } else { '' }
$answer = @(Invoke-Guest "powershell -NoProfile -ExecutionPolicy Bypass -File C:\2PCin1Case-Setup\Setup-Usb.ps1 -InGuest$option")
if ("$answer" -notmatch 'READY|Removed') { throw "The USB part could not be put into the second Windows: $answer" }
if ($Remove) { Write-Good 'The second Windows does not show the USB drives of the second PC any more.' } else { Write-Good 'The second Windows shows the USB drives of the second PC, as soon as INSTALL.cmd was run there.' }
