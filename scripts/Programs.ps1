# The programs of others that 2PCin1Case puts together (see THIRD-PARTY-NOTICES.md). Loaded by Setup.ps1 and Pair-SecondPC.ps1.
# The release ZIP already contains them. After "git clone" they are taken from the release ZIP of this project.
# Every file must have exactly the SHA-256 in programs.json, else it is not used.
$ProgramList = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'programs.json') -Raw | ConvertFrom-Json

function Test-Program([string]$Path, [string]$Hash) {
    (Test-Path -LiteralPath $Path) -and (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $Hash
}

function Save-Download([string]$Url, [string]$Path) {
    & "$env:SystemRoot\System32\curl.exe" --fail --location --retry 3 --silent --show-error --output $Path $Url
    if ($LASTEXITCODE -ne 0) { throw "The download did not work: $Url" }
}

# Takes the named files out of the "programs" folder of a release ZIP. Everything else in it is ignored.
function Expand-Programs([string]$Zip, [string[]]$Names, [string]$Folder) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [IO.Compression.ZipFile]::OpenRead($Zip)
    try {
        foreach ($name in $Names) {
            $entry = @($archive.Entries | Where-Object { $_.Name -eq $name -and $_.FullName -match '(^|[\\/])programs[\\/][^\\/]+$' })[0]
            if ($entry) { [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, (Join-Path $Folder $name), $true) }
        }
    } finally { $archive.Dispose() }
}

function Install-Programs {
    New-Item -ItemType Directory -Force -Path $ProgramsFolder, $DataFolder | Out-Null
    $missing = @($ProgramList.files | Where-Object { -not (Test-Program (Join-Path $ProgramsFolder $_.name) $_.sha256) })
    if ($missing.Count) {
        Write-Note "Downloading $($missing.Count) programs from the 2PCin1Case release (about $($ProgramList.archiveMB) MB)..."
        $zip = Join-Path $DataFolder 'programs-download.zip'
        try {
            Save-Download $ProgramList.archive $zip
            Expand-Programs $zip @($missing | ForEach-Object { $_.name }) $ProgramsFolder
        } finally { [IO.File]::Delete($zip) }
        foreach ($file in $missing) { if (-not (Test-Program (Join-Path $ProgramsFolder $file.name) $file.sha256)) { throw "This file is missing or was changed, so it is not used: programs\$($file.name)" } }
    }

    # Only for a second PC with Windows 7. It comes from Microsoft and may not be passed on, so it is not in the release.
    foreach ($file in $ProgramList.microsoft) {
        $path = Join-Path $ProgramsFolder $file.name
        if (Test-Program $path $file.sha256) { continue }
        try {
            Save-Download $file.url $path
            if (-not (Test-Program $path $file.sha256)) { throw 'the file is not the expected one' }
        } catch {
            [IO.File]::Delete($path)
            Write-Warn "The Microsoft update for a second PC with Windows 7 is missing ($($_.Exception.Message)). With Windows 10 or 11 it is not needed."
        }
    }

    # App Sandbox runs from its own folder. It normally downloads OpenSSH by itself; with the file next to it, it does not need to.
    $app = Join-Path $SandboxFolder 'AppSandbox'
    if (-not (Test-Path -LiteralPath (Join-Path $app 'AppSandbox.exe'))) {
        # Unpacked in a folder of its own. AppSandbox.exe comes last, so when it is there, everything is there.
        $new = "$app-new"
        if (Test-Path -LiteralPath $new) { Remove-Item -LiteralPath $new -Recurse -Force }
        Expand-Archive -LiteralPath (Join-Path $ProgramsFolder $ProgramList.sandbox) -DestinationPath $new -Force
        New-Item -ItemType Directory -Force -Path $app | Out-Null
        Get-ChildItem -LiteralPath $new -Force | Where-Object { $_.Name -ne 'AppSandbox.exe' } | Copy-Item -Destination $app -Recurse -Force
        Move-Item -LiteralPath (Join-Path $new 'AppSandbox.exe') -Destination $app
        Remove-Item -LiteralPath $new -Recurse -Force
    }
    if (-not (Test-Path -LiteralPath (Join-Path $app $ProgramList.openssh))) { Copy-Item -LiteralPath (Join-Path $ProgramsFolder $ProgramList.openssh) -Destination $app }
    Get-ChildItem -LiteralPath $app -Recurse -File | Unblock-File   # Windows marks files from a downloaded ZIP and would ask for each program
}
