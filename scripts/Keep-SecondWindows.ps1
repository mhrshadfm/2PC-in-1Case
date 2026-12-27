# Turns the second Windows on when it is needed and shares the memory (RAM) between the two sides.
# Normally started by the Windows service "2PCin1Case" (-Service), also when nobody is signed in. Then:
# - The second Windows stays off until the second PC asks for it (the same signal that turns this PC on) or you press "Second Windows ON".
# - The second user pressed Shut down, or the second PC was not connected for 30 minutes: it is off and stays off until the second PC asks again.
# - App Sandbox crashed: the second Windows is turned on again.
# - You pressed "Second Windows OFF": it stays off, even when the second PC asks, until you start it or this PC restarts.
# - Only when you allowed it during "2 - Always ready ON": while nobody is signed in on this PC, Shut down in the second Windows
#   also turns off this PC, and so do 2 hours without a connection.
# Without the service it is started at sign-in by the older task "Start Second-PC", and the second Windows is always kept on.
# In both ways it is repaired when it started without a network.
param([switch]$Service, [switch]$BeforeShutdown, [switch]$FunctionsOnly)
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'Memory.ps1')
$RunAsService = [bool]($Service -or $BeforeShutdown)

$SandboxLog = Join-Path $SandboxFolder 'AppSandbox\appsandbox.log'
$KeeperLog  = Join-Path $(if ($RunAsService) { $ServiceFolder } else { $DataFolder }) 'logs\keeper.txt'
if ($RunAsService) {   # the key for the second Windows is copied here for a moment; nobody else can write in this folder
    $env:TEMP = Join-Path $ServiceFolder 'temp'
    New-Item -ItemType Directory -Force -Path $env:TEMP | Out-Null
}
$AloneMinutes = 120        # nobody is signed in and the second PC is not connected: turn this PC off
$GuestAloneMinutes = 30    # the second PC is not connected: turn the second Windows off
$WakePort = 9
$MayTurnOff = [bool]($ServiceInfo -and $ServiceInfo.TurnOffPC)   # your answer during "2 - Always ready ON"
$script:listener = $null       # hears the signal of the second PC; without it the second Windows is always kept on
$script:wanted = $false        # true while the second Windows should be on
$script:signalLogged = $false
$script:aloneSince = $null     # since when the second PC is not connected
$script:ownerOnSeen = (Get-Date).AddMinutes(-2)   # the last handled "Second Windows ON"
$script:unfinished = $false    # true while a start or repair by this program has not succeeded yet
$script:seenOnline = $false
$script:lastUse = Get-Date     # last time the second PC was connected
$script:memory = @{ Size = 0; Want = ''; Times = 0; NoAskUntil = [datetime]::MinValue; NoShrinkUntil = [datetime]::MinValue; Broken = 0 }

function Write-KeeperLog([string]$Text) {
    try {
        New-Item -ItemType Directory -Force -Path (Split-Path $KeeperLog) | Out-Null
        if ((Test-Path -LiteralPath $KeeperLog) -and (Get-Item -LiteralPath $KeeperLog).Length -gt 200KB) { Move-Item -LiteralPath $KeeperLog -Destination "$KeeperLog.old" -Force }
        Add-Content -LiteralPath $KeeperLog -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $Text) -Encoding UTF8
    } catch { }
}

# ---------- Is the owner of this PC here? ----------
function Test-SignedIn { [bool](Get-Process -Name explorer -ErrorAction SilentlyContinue) }

# 'here', 'idle' or 'away'. Ask-Owner.ps1 writes owner.json every 10 seconds while the owner is signed in.
function Get-OwnerState {
    if (-not (Test-SignedIn)) { return 'away' }
    try {
        $file = Get-Item -LiteralPath (Join-Path $OwnerFolder 'owner.json') -ErrorAction Stop
        if (((Get-Date) - $file.LastWriteTime).TotalSeconds -gt 60) { return 'idle' }
        $state = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
        if ($state.Locked -or $state.IdleMinutes -ge 10) { 'idle' } else { 'here' }
    } catch { 'idle' }
}

# ---------- On and off ----------
# The end of the App Sandbox log. App Sandbox keeps the file open, so it is read in shared mode.
function Read-LogEnd([string]$Path, [int]$Bytes = 262144) {
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $file = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite, Delete')
    try {
        if ($file.Length -gt $Bytes) { [void]$file.Seek(-$Bytes, 'End') }
        (New-Object IO.StreamReader $file).ReadToEnd()
    } finally { $file.Close() }
}

# True when the last thing in the App Sandbox log is that the VM was turned off from this PC, not from inside it.
function Test-TurnedOffHere([string]$Log) {
    $started = $Log.LastIndexOf("Starting VM `"$VMName`"")
    $off = [math]::Max($Log.LastIndexOf("Sending shutdown signal to `"$VMName`""), $Log.LastIndexOf("Force stopping VM `"$VMName`""))
    $off -gt $started
}

# The owner wants it to stay off. A note from before the last restart of this PC does not count.
function Test-OwnerOff {
    if (Test-Path -LiteralPath $OwnerOffFile) {
        $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        if ((Get-Item -LiteralPath $OwnerOffFile).LastWriteTime -gt $boot) { return $true }
    }
    # App Sandbox without a window has no buttons, so its log matters only without the service.
    if ($RunAsService) { return $false }
    Test-TurnedOffHere (Read-LogEnd $SandboxLog)
}

# One check. With -Always it is also turned on when it was turned off from this PC (used once at sign-in without the service).
function Invoke-KeeperCheck([switch]$Always) {
    $running = [bool](Get-Process -Name AppSandbox -ErrorAction SilentlyContinue)
    if ($running) {
        $vm = Get-SandboxVM
        if ($vm -and $vm.running -and $vm.networkMode -ne 0) { if ($vm.state -eq 'online') { $script:seenOnline = $true }; return }
        if ($vm -and 'stopped', 'online' -notcontains $vm.state) { return }   # busy: building, installing, starting or stopping
    }
    $noNetwork = $running -and $vm -and $vm.running
    if (-not $Always -and -not $noNetwork -and -not $script:unfinished -and (Test-OwnerOff)) { return }

    # The second user pressed Shut down while nobody is signed in here: that user is finished, so turn this PC off too.
    if ($RunAsService -and $running -and -not $noNetwork -and -not $script:unfinished -and $script:seenOnline -and $MayTurnOff -and -not (Test-SignedIn)) {
        Stop-ThisPC 'The second Windows was shut down and nobody is signed in here.'
        return
    }

    if ($noNetwork) { Write-KeeperLog 'The second Windows has no network. Repairing...' }
    elseif ($running) { Write-KeeperLog 'The second Windows is off. Turning it on...' }
    else { Write-KeeperLog 'App Sandbox is closed. Opening it and turning the second Windows on...' }
    $script:unfinished = $true
    Start-SandboxApp
    if ($noNetwork) { if (-not (Stop-SandboxVM)) { throw 'It did not turn off.' } }
    Start-SecondWindows
    $script:unfinished = $false
    $script:seenOnline = $true
    $script:lastUse = Get-Date
    $script:memory.Size = 0
    Write-KeeperLog 'The second Windows is on.'
}

# ---------- Only when it is needed ----------
function Open-WakeListener([Net.IPAddress]$Address = [Net.IPAddress]::Any) {
    try { $script:listener = New-Object Net.Sockets.UdpClient (New-Object Net.IPEndPoint $Address, $WakePort) }
    catch { Write-KeeperLog "The signal of the second PC cannot be heard, so the second Windows is always kept on: $($_.Exception.Message)" }
}

# The signal is 6 times FF and then 16 times the address of a network card of this PC.
function Test-WakePacket([byte[]]$Bytes, [string[]]$Cards) {
    if ($Bytes.Length -lt 102 -or [BitConverter]::ToString($Bytes, 0, 6) -ne 'FF-FF-FF-FF-FF-FF') { return $false }
    $card = [BitConverter]::ToString($Bytes, 6, 6)
    if ($Cards -notcontains $card) { return $false }
    [BitConverter]::ToString($Bytes, 6, 96) -eq ((@($card) * 16) -join '-')
}

# True when the second PC asked for the second Windows since the last call.
function Read-WakeSignal {
    $found = $false
    for ($i = 0; $i -lt 500 -and $script:listener -and $script:listener.Available -gt 0; $i++) {
        try {
            $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
            $bytes = $script:listener.Receive([ref]$from)
            if (-not $found) { $found = Test-WakePacket $bytes @(Get-NetAdapter -Physical | ForEach-Object { $_.MacAddress }) }
        } catch { break }
    }
    $found
}

# True once after "Second Windows ON".
function Test-OwnerOn {
    $file = Get-Item -LiteralPath $OwnerOnFile -ErrorAction SilentlyContinue
    if (-not $file -or $file.LastWriteTime -le $script:ownerOnSeen) { return $false }
    $script:ownerOnSeen = $file.LastWriteTime
    $true
}

function Invoke-DemandCheck {
    $crashed = $false
    if (-not (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue)) {
        $crashed = $script:wanted
        if ($crashed) { Write-KeeperLog 'App Sandbox closed by itself while the second Windows was on.' }
        Start-SandboxApp
    }
    $vm = Get-SandboxVM
    if (-not $vm) { return }
    if ($vm.running -and $vm.state -eq 'online') {
        $script:wanted = $true
        $script:unfinished = $false
        $script:ownerOnSeen = Get-Date
        if ((Read-WakeSignal) -and -not $script:signalLogged) { $script:signalLogged = $true; Write-KeeperLog 'The second PC asked for the second Windows. It is already on.' }
        if ($vm.networkMode -ne 0) { return }
        Write-KeeperLog 'The second Windows has no network. Repairing...'
        $script:unfinished = $true
        if (-not (Stop-SandboxVM)) { throw 'It did not turn off.' }
    } elseif ($vm.state -ne 'stopped') { return }   # busy: starting, stopping, building or installing

    $asked = Read-WakeSignal
    if ($script:wanted -and -not $crashed -and -not $script:unfinished) {
        # It was on and is off now: the second user pressed Shut down, or you turned it off. A signal from before that does not count.
        $script:wanted = $false
        $script:aloneSince = $null
        Write-KeeperLog 'The second Windows was turned off. It stays off until the second PC asks for it.'
        if (-not (Test-OwnerOff) -and -not (Test-SignedIn)) { Stop-ThisPC 'The second Windows was shut down and nobody is signed in here.' }
        return
    }
    if (Test-OwnerOff) { $script:unfinished = $false; $script:wanted = $false; return }
    $reason = if ($script:unfinished) { 'Trying again' } elseif ($crashed) { 'It was on before' } elseif (Test-OwnerOn) { 'You asked for it' } elseif ($asked) { 'The second PC asked for it' }
    if (-not $reason) { return }

    Write-KeeperLog "$reason. Turning the second Windows on..."
    $script:unfinished = $true
    Start-SecondWindows
    $script:unfinished = $false
    $script:wanted = $true
    $script:signalLogged = $false
    $script:aloneSince = $null
    $script:lastUse = Get-Date
    $script:memory.Size = 0
    [void](Read-WakeSignal)
    Write-KeeperLog 'The second Windows is on.'
}

# The second PC was not connected for a while: give everything back to this PC.
function Stop-UnusedWindows {
    Write-KeeperLog "The second PC was not connected for $GuestAloneMinutes minutes. Turning the second Windows off..."
    $script:aloneSince = $null
    if (Stop-SandboxVM -Minutes 10) {
        $script:wanted = $false
        [void](Read-WakeSignal)
        Write-KeeperLog 'The second Windows is off. All memory belongs to this PC.'
    } else { Write-KeeperLog 'It did not turn off. Maybe a program inside is waiting for an answer.' }
}

# Waits for the next check. A signal of the second PC or the second Windows ends the wait at once.
function Wait-NextCheck([int]$Seconds) {
    for ($i = 0; $i -lt $Seconds; $i++) {
        Start-Sleep -Seconds 1
        if ($script:listener -and -not $script:unfinished -and $script:listener.Available -gt 0) { return }
    }
}

# Turns this PC off after one minute, unless somebody signs in or the second PC asks for the second Windows again.
function Stop-ThisPC([string]$Reason) {
    if (-not $MayTurnOff) { return }
    Write-KeeperLog "$Reason Turning this PC off in 1 minute..."
    foreach ($i in 1..12) {
        Start-Sleep -Seconds 5
        if (Test-SignedIn) { Write-KeeperLog 'Somebody signed in, so this PC stays on.'; return }
        if ($script:listener -and $script:listener.Available -gt 0) { Write-KeeperLog 'The second PC sent a signal, so this PC stays on.'; return }
    }
    & "$env:SystemRoot\System32\shutdown.exe" /s /t 0
    Start-Sleep -Seconds 300
}

# ---------- Memory ----------
# Shows a question to the owner with Ask-Owner.ps1 and waits. No answer within 2 minutes means no.
function Request-Permission([int]$From, [int]$To, [double]$HostFree) {
    $id = [guid]::NewGuid().ToString('N')
    $answerFile = Join-Path $OwnerFolder 'answer.json'
    @{ Id = $id; From = $From; To = $To; HostFree = [math]::Round($HostFree, 1) } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $TalkFolder 'question.json') -Encoding UTF8
    $deadline = (Get-Date).AddSeconds(130)
    try {
        while ((Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 2
            if (Test-Path -LiteralPath $answerFile) {
                try { $answer = Get-Content -LiteralPath $answerFile -Raw | ConvertFrom-Json } catch { continue }
                if ($answer.Id -eq $id) { return "$($answer.Answer)" }
            }
        }
        'none'
    } finally { Remove-Item -LiteralPath (Join-Path $TalkFolder 'question.json') -Force -ErrorAction SilentlyContinue }
}

function Set-MemoryAndCheck([int]$To, [string]$Why) {
    $from = $script:memory.Size
    Set-GuestMemory $To
    Start-Sleep -Seconds 5
    $script:memory.Size = Get-GuestMemorySize
    Write-KeeperLog "Memory of the second Windows: $from GB -> $($script:memory.Size) GB ($Why)."
}

function Invoke-MemoryCheck {
    $m = $script:memory
    $vm = Get-SandboxVM
    if (-not $vm -or $vm.state -eq 'stopped') { $script:aloneSince = $null; return }
    # Is the second PC connected? While that is not known it counts as connected, so nothing is ever turned off while it is used.
    $status = $null
    if ($vm.state -eq 'online' -and $vm.sshState -eq 4) { try { $status = Get-GuestStatus } catch { } }
    if (-not $status -or $status.Connected) { $script:lastUse = Get-Date; $script:aloneSince = $null }
    elseif (-not $script:aloneSince) { $script:aloneSince = Get-Date }
    elseif ($script:listener -and ((Get-Date) - $script:aloneSince).TotalMinutes -ge $GuestAloneMinutes) { Stop-UnusedWindows; return }
    if (-not $status) { return }
    if ($m.Broken -ge 3) { return }   # changing memory does not work on this PC; do not keep trying
    if (-not $m.Size) { $m.Size = Get-GuestMemorySize }

    $os = Get-CimInstance Win32_OperatingSystem
    $hostFree = $os.FreePhysicalMemory / 1MB
    $plan = Select-MemoryAction $m.Size $status.Free $hostFree ($os.TotalVisibleMemorySize / 1MB + 0.5) (Get-OwnerState)
    # Act only when two checks in a row say the same.
    if ($plan.Action -eq $m.Want) { $m.Times++ } else { $m.Want = $plan.Action; $m.Times = 1 }
    if ($plan.Action -eq 'none' -or $m.Times -lt 2) { return }
    $now = Get-Date
    try {
        if ($plan.Action -eq 'shrink') {
            if ($now -lt $m.NoShrinkUntil -and $hostFree -ge 1.5) { return }
            Set-MemoryAndCheck $plan.To 'this PC needed memory'
            $m.NoAskUntil = $now.AddMinutes(10)
        } elseif ($plan.Action -eq 'grow') {
            Set-MemoryAndCheck $plan.To 'it needed memory and you were not using this PC'
            $m.NoShrinkUntil = $now.AddMinutes(10)
        } elseif ($now -ge $m.NoAskUntil) {
            $answer = Request-Permission $m.Size $plan.To $hostFree
            Write-KeeperLog "Asked to give the second Windows $($plan.To) GB: $answer"
            if ($answer -eq 'yes') { Set-MemoryAndCheck $plan.To 'you allowed it'; $m.NoShrinkUntil = (Get-Date).AddMinutes(10) }
            else { $m.NoAskUntil = (Get-Date).AddMinutes(60) }
        }
        $m.Broken = 0
    } catch { $m.Broken++; throw } finally { $m.Times = 0 }
}

if ($FunctionsOnly) { return }

# This PC is turning off or restarting: shut the second Windows down normally first.
if ($BeforeShutdown) {
    if (Get-Process -Name AppSandbox -ErrorAction SilentlyContinue) {
        $off = Stop-SandboxVM -Minutes 3
        Write-KeeperLog "This PC is turning off. The second Windows turned off normally: $off"
        try { Invoke-Sandbox POST '/v1/shutdown' | Out-Null } catch { }
    }
    return
}

# Only one copy can run. The file is freed by Windows when this program ends.
try { $lock = [IO.File]::Open($KeeperLockFile, 'OpenOrCreate', 'Write', 'None') } catch { return }
try {
    Write-KeeperLog "Keeper started$(if ($Service) { ' by the service' })."
    if ($Service) { Open-WakeListener }
    $always = -not $Service
    $pause = 10
    $round = 0
    while (-not (Test-Path -LiteralPath $KeeperOffFile)) {
        try {
            if ($script:listener) { Invoke-DemandCheck } else { Invoke-KeeperCheck -Always:$always }
            $always = $false
            $pause = 10
            if ($Service -and (++$round % 3) -eq 0) {
                Invoke-MemoryCheck
                if (-not (Test-SignedIn) -and ((Get-Date) - $script:lastUse).TotalMinutes -ge $AloneMinutes) {
                    Stop-ThisPC "Nobody is signed in and the second PC was not connected for $AloneMinutes minutes."
                    $script:lastUse = Get-Date
                }
            }
        } catch {
            Write-KeeperLog "Problem: $($_.Exception.Message)"
            $pause = [math]::Min($pause * 2, 300)   # wait longer after every failed try
        }
        Wait-NextCheck $pause
    }
    Write-KeeperLog 'Keeper stopped.'
} finally { $lock.Close(); if ($script:listener) { $script:listener.Close() } }
