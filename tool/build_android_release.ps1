#requires -Version 7.2
param([switch]$PlayBundle)
$ErrorActionPreference = 'Stop'
$directory = Join-Path $env:LOCALAPPDATA 'Steppefort/WalletWally/signing'
$previousKey = $env:WALLETWALLY_KEYSTORE
$previousPassword = $env:WALLETWALLY_STORE_PASSWORD
$secret = $null
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    if (!$previousKey -and !$previousPassword) {
        $env:WALLETWALLY_KEYSTORE = Join-Path $directory 'walletwally.p12'
        $sealed = [IO.File]::ReadAllText((Join-Path $directory 'password.dpapi'))
        $secret = ConvertTo-SecureString -String $sealed
        $env:WALLETWALLY_STORE_PASSWORD = [Net.NetworkCredential]::new('', $secret).Password
    }
    if (!$env:WALLETWALLY_STORE_PASSWORD -or !$env:WALLETWALLY_KEYSTORE -or
        !(Test-Path -LiteralPath $env:WALLETWALLY_KEYSTORE -PathType Leaf)) {
        throw 'Missing WalletWally release signing credentials.'
    }
    $sdk = $env:ANDROID_HOME ?? $env:ANDROID_SDK_ROOT ?? "$env:LOCALAPPDATA/Android/Sdk"
    $signer = Get-ChildItem "$sdk/build-tools/*/apksigner.bat" |
        Where-Object { $_.Directory.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object { [version]$_.Directory.Name } -Descending |
        Select-Object -First 1 -ExpandProperty FullName
    if (!$signer) { throw 'Android SDK build tools are missing.' }
    flutter build apk --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Release build failed.' }
    $apk = (Resolve-Path 'build/app/outputs/flutter-apk/app-release.apk').Path
    $result = & $signer verify --verbose --print-certs $apk
    if ($LASTEXITCODE -ne 0) { throw 'APK signature verification failed.' }
    $expected = 'c4938c89c09ed106792fbb8794410eeeb41b68dab489e2db4750f4d54e252638'
    # SDK 36 prints "Signer #1", SDK 37 may prefix the signer with its scheme.
    $digests = @($result | ForEach-Object {
        if ($_ -match '^.*Signer[^:]*:\s*certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$' -or
            $_ -match '^Signer #1 certificate SHA-256 digest:\s*([a-f0-9]{64})\s*$') {
            $Matches[1]
        }
    } | Sort-Object -Unique)
    if ($digests.Count -ne 1 -or $digests[0] -ne $expected -or $result -notcontains 'Number of signers: 1') {
        throw 'Unexpected WalletWally signer.'
    }
    Write-Output "Verified WalletWally SHA-256 $expected"
    Write-Output $apk
    if ($PlayBundle) {
        flutter build appbundle --release --no-pub
        if ($LASTEXITCODE -ne 0) { throw 'Android App Bundle build failed.' }
        $bundle = (Resolve-Path 'build/app/outputs/bundle/release/app-release.aab').Path
        $verified = & jarsigner '-J-Duser.language=en' -verify $bundle
        if ($LASTEXITCODE -ne 0 -or $verified -notcontains 'jar verified.' -or
            ($verified -match 'unsigned entries')) { throw 'AAB signature verification failed.' }
        $chain = & keytool '-J-Duser.language=en' -printcert -jarfile $bundle
        $fingerprints = @($chain | ForEach-Object {
            if ($_ -match '^\s*SHA256:\s*([0-9A-F:]+)\s*$') { $Matches[1].Replace(':','') }
        })
        if ($LASTEXITCODE -ne 0 -or $fingerprints.Count -ne 1 -or $fingerprints[0] -ne $expected) {
            throw 'Unexpected Android App Bundle signer.'
        }
        Write-Output "Verified Play upload bundle $bundle"
    }
} finally {
    $env:WALLETWALLY_STORE_PASSWORD = $previousPassword
    $env:WALLETWALLY_KEYSTORE = $previousKey
    if ($secret) { $secret.Dispose() }
    Pop-Location
}
