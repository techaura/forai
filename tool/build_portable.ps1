# Run from any directory. The archive is built from release artifacts only.
$ErrorActionPreference = 'Stop'
$temporary = $null
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'Windows release build failed.' }

    $build = (Resolve-Path -LiteralPath 'build/windows/x64').Path
    . (Join-Path $PSScriptRoot 'portable_files.ps1')
    $payload = Get-WalletPayload $build

    $destination = Join-Path (Split-Path -Parent $build) 'WalletWally-Portable-x64.zip'
    $temporary = "$destination.$([guid]::NewGuid()).tmp"
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $archive = [System.IO.Compression.ZipFile]::Open($temporary, 'Create')
    try {
        foreach ($name in $payload.Keys) {
            [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $payload[$name], "WalletWally/$name")
        }
        [void]$archive.CreateEntry('WalletWally/portable.flag')
        [void]$archive.CreateEntry('WalletWally/userdata/')
    } finally {
        $archive.Dispose()
    }
    Move-Item -LiteralPath $temporary -Destination $destination -Force
    Write-Output $destination
} finally {
    if ($temporary -and (Test-Path -LiteralPath $temporary)) {
        Remove-Item -LiteralPath $temporary
    }
    Pop-Location
}
