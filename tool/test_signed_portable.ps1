#requires -Version 7.2
# Run only against our own freshly built test artifact.
$ErrorActionPreference = 'Stop'
$build = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../build/windows')).Path
$source = Join-Path $build 'signed-test/WalletWally.exe'
$root = Join-Path $build "Проверка USB $([guid]::NewGuid())"
$exe = Join-Path $root 'WalletWally.exe'
$modified = Join-Path $root 'modified.exe'
[void][IO.Directory]::CreateDirectory($root)

function Test-WalletPackage([string]$path, [int]$expected) {
    $check = Start-Process -FilePath $path -ArgumentList '--verify-only' -WindowStyle Hidden -PassThru -Wait
    if ($check.ExitCode -ne $expected) {
        throw "Expected verification result $expected, got $($check.ExitCode)"
    }
}

try {
    Copy-Item -LiteralPath $source -Destination $exe
    $signature = Get-AuthenticodeSignature -LiteralPath $exe
    if ($signature.SignerCertificate.Subject -ne 'CN=WalletWally TEST ONLY') {
        throw 'Expected a disposable test signature.'
    }
    Test-WalletPackage $exe 0
    # Change one byte of an embedded translation in a separate test copy.
    $bytes = [IO.File]::ReadAllBytes($exe)
    $asset = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot '../assets/i18n/languages.json'))
    $encoding = [Text.Encoding]::Latin1
    $index = $encoding.GetString($bytes).IndexOf($encoding.GetString($asset), [StringComparison]::Ordinal)
    if ($index -lt 0) { throw 'Cannot find embedded translation.' }
    $bytes[$index] = $bytes[$index] -bxor 1
    [IO.File]::WriteAllBytes($modified, $bytes)
    Test-WalletPackage $modified 3
    Write-Output 'Modified package rejected at Authenticode verification.'
    $bytes = [IO.File]::ReadAllBytes($exe)
    $dll = [IO.File]::ReadAllBytes((Join-Path $build 'x64/portable-test/dartjni.dll'))
    $index = $encoding.GetString($bytes).IndexOf($encoding.GetString($dll), [StringComparison]::Ordinal)
    if ($index -lt 0) { throw 'Cannot find embedded signed dartjni.dll.' }
    $bytes[$index + 512] = $bytes[$index + 512] -bxor 1
    [IO.File]::WriteAllBytes($modified, $bytes)
    Test-WalletPackage $modified 3
    Write-Output 'Modified embedded DLL rejected.'
    if (Test-Path -LiteralPath (Join-Path $root 'userdata')) { throw 'Unexpected userdata.' }

    Set-Content -LiteralPath (Join-Path $root 'flutter_windows.dll') -Value 'not a library'
    $outer = Start-Process -FilePath $exe -WorkingDirectory $PSScriptRoot -WindowStyle Hidden -PassThru
    try {
        $settings = Join-Path $root 'userdata/settings.json'
        for ($i = 0; $i -lt 80 -and !$outer.HasExited; $i++) {
            Start-Sleep -Milliseconds 250
            if (Test-Path -LiteralPath $settings) { break }
        }
        if (!(Test-Path -LiteralPath $settings)) { throw 'Missing settings beside the outer EXE.' }
        $child = Get-Process -Name WalletWally* | Where-Object { $_.Parent.Id -eq $outer.Id }
        if (!$child -or $child.Count -ne 1) { throw 'Expected one Flutter process.' }
        $temp = Split-Path -Parent $child.Path
        if ((Split-Path -Parent $temp) -ne $env:LOCALAPPDATA -or (Split-Path -Leaf $temp) -notlike 'WalletWally-{*}') {
            throw 'Unexpected application directory.'
        }
        $engine = $child.Modules | Where-Object { $_.ModuleName -eq 'flutter_windows.dll' }
        if ($engine.FileName -ne (Join-Path $temp 'flutter_windows.dll')) { throw 'Unexpected engine path.' }
        $libraries = @(Get-ChildItem -LiteralPath $temp -Filter '*.dll' -File)
        if ($libraries.Count -ne 6) { throw 'Unexpected portable library count.' }
        foreach ($lib in $libraries) {
            $leaf = [Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($lib.FullName)
            try {
                if ($lib.Name -in @('msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll')) {
                    if ($leaf.Subject -notmatch 'O=Microsoft Corporation(,|$)' -or
                        (Get-AuthenticodeSignature -LiteralPath $lib.FullName).Status -ne 'Valid') {
                        throw "Invalid Microsoft signature for $($lib.Name)"
                    }
                } elseif ($leaf.GetCertHashString('SHA256') -ne $signature.SignerCertificate.GetCertHashString('SHA256')) {
                    throw "Mismatched publisher for $($lib.Name)"
                }
                $loaded = $child.Modules | Where-Object { $_.ModuleName -eq $lib.Name }
                if ($loaded -and $loaded.FileName -ne $lib.FullName) {
                    throw "Unexpected load path for $($lib.Name)"
                }
                try {
                    $h = [IO.File]::Open($lib.FullName, 'Open', 'Write', 'ReadWrite')
                    $h.Dispose()
                    throw "Missing write lock for $($lib.Name)"
                } catch [IO.IOException] {
                    if (($_.Exception.HResult -band 65535) -ne 32) { throw }
                }
                Write-Output "$($lib.Name) signed and locked ($($leaf.Subject))"
            } finally {
                $leaf.Dispose()
            }
        }
        if (Test-Path -LiteralPath (Join-Path $temp 'userdata')) { throw 'User data in temp.' }
        try {
            $handle = [IO.File]::OpenWrite((Join-Path $temp 'data/app.so'))
            $handle.Dispose()
            throw 'Expected app.so to be locked.'
        } catch [IO.IOException] {
            if (($_.Exception.HResult -band 65535) -ne 32) { throw }
        }
        Write-Output 'Portable launch, library path, settings and write lock verified.'
    } finally {
        if (!$outer.HasExited) {
            $children = Get-Process -Name WalletWally* | Where-Object { $_.Parent.Id -eq $outer.Id }
            foreach ($process in $children) {
                if (!$process.CloseMainWindow() -or !$process.WaitForExit(5000)) { $process.Kill() }
            }
            if (!$outer.WaitForExit(5000)) { $outer.Kill() }
        }
    }
    if (Test-Path -LiteralPath $temp) { throw 'Private directory was not removed.' }
    Write-Output 'Extraction directory removed.'
} finally {
    # Only the named files created by this run, never a user wallet.
    foreach ($name in @('userdata/settings.json', 'userdata/settings.json.lock', 'userdata/vault.kwvault.lock',
                        'flutter_windows.dll', 'WalletWally.exe', 'modified.exe')) {
        $path = Join-Path $root $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    $data = Join-Path $root 'userdata'
    if (Test-Path -LiteralPath $data) { [IO.Directory]::Delete($data) }
    [IO.Directory]::Delete($root)
}
