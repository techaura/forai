#requires -Version 7.2
# Inno Setup invokes this hook for both Setup and its embedded uninstaller.
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$config = ConvertFrom-Json -InputObject $env:WALLETWALLY_SETUP_SIGNING
$tool = $config[0]
$options = $config[1..($config.Length - 1)]
& $tool sign /fd SHA256 @options $Path
if ($LASTEXITCODE -ne 0) { throw 'Setup signing failed.' }
if ($options -contains '/sha1') {
    & $tool verify /pa /tw $Path
    if ($LASTEXITCODE -ne 0) { throw 'Setup verification failed.' }
}
