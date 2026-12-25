#requires -Version 7.2
# Smoke test for the disposable test build. Never run against a live install.
$ErrorActionPreference = 'Stop'
$translations = Get-Content -Raw (Join-Path $PSScriptRoot '../assets/i18n/languages.json') | ConvertFrom-Json
$scriptText = Get-Content (Join-Path $PSScriptRoot '../windows/installer/WalletWally.iss')
if ($scriptText -notcontains 'ShowLanguageDialog=yes') { throw 'Missing first-screen language choice.' }
foreach ($key in $translations.languages.psobject.Properties.Name) {
    $lang = if ($key -eq 'esp') { 'es' } else { $key }
    if (!($scriptText -like ('Name: "' + $lang + '"; MessagesFile:*'))) { throw "Missing installer language $key" }
    foreach ($message in 'ModeTitle','ModePrompt','ModeInfo','Standard','Portable','RiskTitle','RiskText','Conflict','KeepVault','CannotReview') {
        if (!($scriptText -like "$lang.$message=?*")) { throw "Missing installer string $lang.$message" }
    }
}
Write-Output 'All application languages have installation and portable warning messages.'
$build = (Resolve-Path (Join-Path $PSScriptRoot '../build/windows')).Path
$version = (Get-Item "$build/signed-test/WalletWally.exe").VersionInfo.FileVersion.Split('+')[0]
$setup = Join-Path $build 'x64/portable-test/SetupSmoke.exe'
$signature = Get-AuthenticodeSignature -LiteralPath $setup
if ($signature.SignerCertificate.Subject -ne 'CN=WalletWally TEST ONLY') { throw 'Expected a test installer.' }
$candidate = Join-Path $build "signed-test/WalletWally-Free-$version-x64-Setup-TEST.exe"
if ((Get-AuthenticodeSignature $candidate).SignerCertificate.Thumbprint -ne $signature.SignerCertificate.Thumbprint) {
    throw 'Test installer and fixture are from different builds.'
}
$registration = 'HKCU:/Software/Microsoft/Windows/CurrentVersion/Uninstall/Steppefort.WalletWally.SetupSmoke.x64_is1'
$shortcut = Join-Path ([Environment]::GetFolderPath('Programs')) 'WalletWally Setup Smoke.lnk'
if ((Test-Path $registration) -or (Test-Path $shortcut)) { throw 'Another installer test is present.' }
$root = Join-Path $build "Setup smoke $([guid]::NewGuid())"
$usb = Join-Path $root 'Носій USB'
$app = Join-Path $root 'Local install'
$uninstall = Join-Path $app 'unins000.exe'
$silent = '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-'

function Invoke-WalletSetupTest([string]$file, [string]$options, [switch]$ExpectFailure) {
    $job = Start-Process -FilePath $file -ArgumentList $options -WindowStyle Hidden -PassThru
    if (!$job.WaitForExit(60000)) { throw "Timeout for $file" }
    if (($job.ExitCode -eq 0) -eq $ExpectFailure.IsPresent) {
        throw "Unexpected exit code $($job.ExitCode) for $file $options"
    }
}

function Test-WalletLauncher([string]$path, [string]$source) {
    if ((Get-FileHash -LiteralPath $path).Hash -ne (Get-FileHash -LiteralPath $source).Hash) {
        throw "Incorrect launcher at $path"
    }
    Invoke-WalletSetupTest $path '--verify-only'
}

[void][IO.Directory]::CreateDirectory($root)
$portable = "$silent /MODE=portable /DIR=`"$usb`""
$normal = "$silent /DIR=`"$app`""
try {
    Invoke-WalletSetupTest $setup $portable -ExpectFailure
    if (Test-Path "$usb/WalletWally.exe") { throw 'Missing risk acknowledgement.' }
    Invoke-WalletSetupTest $setup "$portable /LANG=ua /ACCEPTRISK=1"
    Test-WalletLauncher "$usb/WalletWally.exe" "$build/signed-test/WalletWally.exe"
    if ((Test-Path $registration) -or (Test-Path $shortcut) -or
        @(Get-ChildItem -LiteralPath $usb -Force).Count -ne 1) { throw 'Unexpected portable registration or files.' }
    [void][IO.Directory]::CreateDirectory("$usb/userdata")
    $sentinel = "$usb/userdata/vault.kwvault"
    [IO.File]::WriteAllText($sentinel, 'synthetic')
    Invoke-WalletSetupTest $setup "$portable /LANG=de /ACCEPTRISK=1"
    Invoke-WalletSetupTest $setup "$silent /LANG=fr /DIR=`"$usb`"" -ExpectFailure
    if ([IO.File]::ReadAllText($sentinel) -ne 'synthetic') { throw 'Portable data changed.' }
    Write-Output 'Portable consent, launcher, isolation and update verified.'
    Invoke-WalletSetupTest $setup $normal
    Test-WalletLauncher "$app/WalletWally.exe" "$build/x64/portable-test/Release/WalletWallyInstalled.exe"
    if (!(Test-Path $registration) -or !(Test-Path $shortcut) -or
        (Get-AuthenticodeSignature $uninstall).SignerCertificate.Thumbprint -ne $signature.SignerCertificate.Thumbprint) {
        throw 'Missing registration, shortcut or signed uninstaller.'
    }
    Invoke-WalletSetupTest $setup "$normal /LANG=es"
    Invoke-WalletSetupTest $setup "$normal /LANG=it /MODE=portable /ACCEPTRISK=1" -ExpectFailure
    [void][IO.Directory]::CreateDirectory("$app/fixtures/WalletWally")
    $local = "$app/fixtures/WalletWally/vault.kwvault"
    [IO.File]::WriteAllText($local, 'keep on silent uninstall')
    Write-Output 'Normal install, update and mode conflict verified.'
} finally {
    if ((Test-Path -LiteralPath $uninstall) -and
        (Get-AuthenticodeSignature $uninstall).SignerCertificate.Thumbprint -eq $signature.SignerCertificate.Thumbprint) {
        Invoke-WalletSetupTest $uninstall $silent
        # Inno's final cleanup runs in a separate process after unins000 exits.
        for ($i = 0; $i -lt 100 -and (Test-Path -LiteralPath $uninstall); $i++) {
            Start-Sleep -Milliseconds 100
        }
    }
    if ((Test-Path $registration) -or (Test-Path $shortcut) -or (Test-Path "$app/WalletWally.exe")) {
        throw "Inspect test installation in $root"
    }
    if ($local) {
        if ([IO.File]::ReadAllText($local) -ne 'keep on silent uninstall') { throw 'Silent uninstall changed the vault.' }
        Write-Output 'Silent uninstall preserved the synthetic vault.'
        Remove-Item -LiteralPath $local
        [IO.Directory]::Delete("$app/fixtures/WalletWally")
        [IO.Directory]::Delete("$app/fixtures")
        [IO.Directory]::Delete($app)
    }
    foreach ($name in @('userdata/vault.kwvault', 'WalletWally.exe')) {
        $path = Join-Path $usb $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    foreach ($dir in @("$usb/userdata", $usb, $root)) {
        if (Test-Path -LiteralPath $dir) { [IO.Directory]::Delete($dir) }
    }
}
Write-Output 'Uninstall and cleanup verified.'
