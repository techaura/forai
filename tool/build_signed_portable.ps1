#requires -Version 7.2
[CmdletBinding(DefaultParameterSetName='Publisher')]
param(
    [Parameter(Mandatory, ParameterSetName='Publisher')]
    [ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$Thumbprint,
    [Parameter(Mandatory, ParameterSetName='Publisher')]
    [ValidatePattern('^https?://')][string]$TimestampUrl,
    [Parameter(Mandatory, ParameterSetName='Test')][switch]$TestSignature,
    [switch]$Installer
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'portable_files.ps1')

function Invoke-WalletSigning([string]$path) {
    & $signTool sign /fd SHA256 @signOptions $path
    if ($LASTEXITCODE -ne 0) { throw "Signing failed for $path" }
    if (!$TestSignature) {
        & $signTool verify /pa /tw $path
        if ($LASTEXITCODE -ne 0) { throw "Windows verification failed for $path" }
    }
}

function ConvertTo-Digest([string]$hex) {
    return '{' + ($hex -replace '(..)', '0x$1,') + '}'
}

$testKey = $null
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    $signTool = Get-ChildItem -Path "${env:ProgramFiles(x86)}/Windows Kits/10/bin/*/x64/signtool.exe" |
        Sort-Object -Property { [version]$_.Directory.Parent.Name } -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (!$signTool) { throw 'Install Windows SDK SignTool.' }
    if (!$TestSignature) {
        $cert = Get-Item -LiteralPath "Cert:/CurrentUser/My/$Thumbprint"
        if (!$cert.HasPrivateKey) { throw 'Missing code signing private key.' }
        $signOptions = @('/sha1', $cert.Thumbprint, '/tr', $TimestampUrl, '/td', 'SHA256')
    }

    flutter build windows --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Windows release build failed.' }
    $build = (Resolve-Path -LiteralPath 'build/windows/x64').Path
    $payload = Get-WalletPayload $build
    $cache = Join-Path $build 'CMakeCache.txt'
    $cmake = (Select-String -LiteralPath $cache -Pattern '^CMAKE_COMMAND:INTERNAL=(.+)$').Matches[0].Groups[1].Value
    $generator = (Select-String -LiteralPath $cache -Pattern '^CMAKE_GENERATOR:INTERNAL=(.+)$').Matches[0].Groups[1].Value
    $kind = if ($TestSignature) { 'test' } else { 'release' }
    $work = Join-Path $build "portable-$kind"
    $out = Join-Path (Split-Path -Parent $build) "signed-$kind"
    [void][IO.Directory]::CreateDirectory($work)
    if ($TestSignature) {
        # Disposable publisher for this test build only. No certificate store changes.
        Write-Warning 'Test signature only. Windows will not trust this publisher.'
        $rsa = [Security.Cryptography.RSA]::Create(3072)
        $req = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
            'CN=WalletWally TEST ONLY', $rsa, 'SHA256', [Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $usage = [Security.Cryptography.OidCollection]::new()
        [void]$usage.Add([Security.Cryptography.Oid]::new('1.3.6.1.5.5.7.3.3'))
        $req.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509EnhancedKeyUsageExtension]::new($usage,$true))
        $cert = $req.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5), [DateTimeOffset]::UtcNow.AddMonths(3))
        $testKey = Join-Path $work "$([guid]::NewGuid()).pfx"
        $password = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
        [IO.File]::WriteAllBytes($testKey, $cert.Export('Pfx', $password))
        $signOptions = @('/f', $testKey, '/p', $password)
    }
    # Sign a copy. Never sign in place in Flutter's incremental build tree.
    $runner = Join-Path $work 'runner.exe'
    Copy-Item -LiteralPath $payload['WalletWally.exe'] -Destination $runner -Force
    Invoke-WalletSigning $runner
    $payload.Remove('WalletWally.exe')
    $payload['WalletWally.runtime.exe'] = $runner
    $pin = ConvertTo-Digest ($cert.GetCertHashString('SHA256'))
    $dllPins = @{}
    foreach ($name in @($payload.Keys)) {
        if ($name -notlike '*.dll') { continue }
        $source = $payload[$name]
        if ($name -in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
            # Keep the redistributable intact. Require its embedded signature,
            # even on a build host that also has a matching Windows catalog.
            & $signTool verify /pa $source
            if ($LASTEXITCODE -ne 0) { throw "Invalid runtime signature: $name" }
            $vendor = [Security.Cryptography.X509Certificates.X509Certificate]::CreateFromSignedFile($source)
            try {
                if ($vendor.Subject -notmatch '(^|,\s*)O=Microsoft Corporation(,|$)') {
                    throw "Unexpected runtime publisher: $name"
                }
                $dllPins[$name] = ConvertTo-Digest ($vendor.GetCertHashString('SHA256'))
            } finally {
                $vendor.Dispose()
            }
        } else {
            $copy = Join-Path $work $name
            Copy-Item -LiteralPath $source -Destination $copy -Force
            Invoke-WalletSigning $copy
            $payload[$name] = $copy
            $dllPins[$name] = $pin
        }
    }
    $manifest = @(
        "constexpr Digest kPublisher = $pin;"
        "constexpr bool kTestCertificate = $($TestSignature.IsPresent.ToString().ToLowerInvariant());"
        'constexpr Entry kEntries[] = {'
    )
    $resources = @('#pragma code_page(65001)')
    $id = 1000
    foreach ($name in $payload.Keys) {
        if ($name -notmatch '^[a-zA-Z0-9_-][a-zA-Z0-9_.-]*(/[a-zA-Z0-9_-][a-zA-Z0-9_.-]*)*$') {
            throw "Unexpected payload path: $name"
        }
        $file = $payload[$name].Replace('\', '/')
        $digest = ConvertTo-Digest (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        $signer = if ($dllPins.ContainsKey($name)) { ', ' + $dllPins[$name] } else { '' }
        $manifest += '  {' + $id + ', L"' + $name + '", ' + $digest + $signer + '},'
        $resources += "$id RCDATA `"$file`""
        $id++
    }
    $manifest += '};'
    Set-Content -LiteralPath (Join-Path $work 'payload.h') -Value $manifest -Encoding utf8
    Set-Content -LiteralPath (Join-Path $work 'payload.rc') -Value $resources -Encoding utf8
    $version = [Diagnostics.FileVersionInfo]::GetVersionInfo($runner)
    if ($version.FileVersion -notmatch '^(\d+)\.(\d+)\.(\d+)\+(\d+)$') { throw 'Invalid Flutter version.' }
    $appVersion = "$($Matches[1]).$($Matches[2]).$($Matches[3])"
    $fileVersion = "$appVersion.$($Matches[4])"
    $defines = @("-DWALLET_VERSION=$($version.FileVersion)", "-DWALLET_MAJOR=$($Matches[1])",
        "-DWALLET_MINOR=$($Matches[2])", "-DWALLET_PATCH=$($Matches[3])", "-DWALLET_BUILD=$($Matches[4])",
        "-DWALLET_INSTALLER=$($Installer.IsPresent)")
    & $cmake -S windows/portable -B $work -G $generator -A x64 @defines
    if ($LASTEXITCODE -ne 0) { throw 'Launcher configuration failed.' }
    & $cmake --build $work --config Release
    if ($LASTEXITCODE -ne 0) { throw 'Launcher build failed.' }
    $launcher = Join-Path $work 'Release/WalletWally.exe'
    Invoke-WalletSigning $launcher
    $check = Start-Process -FilePath $launcher -ArgumentList '--verify-only' -WindowStyle Hidden -PassThru -Wait
    if ($check.ExitCode -ne 0) { throw "Bundle verification failed ($($check.ExitCode))." }
    [void][IO.Directory]::CreateDirectory($out)
    $target = Join-Path $out 'WalletWally.exe'
    Copy-Item -LiteralPath $launcher -Destination $target -Force
    Write-Output "Publisher SHA-256 $($cert.GetCertHashString('SHA256'))"
    Write-Output $target
    if ($Installer) {
        $installed = Join-Path $work 'Release/WalletWallyInstalled.exe'
        Invoke-WalletSigning $installed
        $check = Start-Process -FilePath $installed -ArgumentList '--verify-only' -WindowStyle Hidden -PassThru -Wait
        if ($check.ExitCode -ne 0) { throw 'Installed launcher verification failed.' }
        $compiler = "${env:ProgramFiles(x86)}/Inno Setup 6/ISCC.exe"
        if (!(Test-Path -LiteralPath $compiler)) { $compiler = (Get-Command ISCC.exe).Source }
        $base = "WalletWally-Free-$appVersion-x64-Setup"
        if ($TestSignature) { $base += '-TEST' }
        # Share the publisher with the signed uninstaller. Avoid embedding key
        # locations or passwords in the .iss file or the ISCC command line.
        $signScript = (Resolve-Path 'tool/sign_installer.ps1').Path
        $signCommand = 'pwsh.exe -NoProfile -NonInteractive -File $q' + $signScript + '$q $f'
        $previous = $env:WALLETWALLY_SETUP_SIGNING
        try {
            $env:WALLETWALLY_SETUP_SIGNING = ConvertTo-Json -Compress -InputObject (@($signTool) + $signOptions)
            $setupOptions = @('/Q', "/Swallet=$signCommand", "/DAppVersion=$appVersion", "/DFileVersion=$fileVersion",
                "/DPortableExe=$launcher", "/DInstalledExe=$installed")
            & $compiler @setupOptions "/O$out" "/F$base" windows/installer/WalletWally.iss
            if ($LASTEXITCODE -ne 0) { throw 'Installer compilation or signing failed.' }
            if ($TestSignature) {
                & $compiler @setupOptions /DSmokeTest "/O$work" /FSetupSmoke windows/installer/WalletWally.iss
                if ($LASTEXITCODE -ne 0) { throw 'Isolated installer fixture build failed.' }
            }
        } finally {
            $env:WALLETWALLY_SETUP_SIGNING = $previous
        }
        $setup = Join-Path $out "$base.exe"
        $signature = Get-AuthenticodeSignature -LiteralPath $setup
        if ($signature.SignerCertificate.Thumbprint -ne $cert.Thumbprint) { throw 'Unexpected installer signer.' }
        if (!$TestSignature) {
            & $signTool verify /pa /tw $setup
            if ($LASTEXITCODE -ne 0) { throw 'Installer verification failed.' }
        }
        Write-Output $setup
    }
} finally {
    if ($testKey -and (Test-Path -LiteralPath $testKey)) {
        Remove-Item -LiteralPath $testKey
    }
    if ($TestSignature -and $rsa) { $rsa.Dispose() }
    Pop-Location
}
