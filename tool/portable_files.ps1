function Get-WalletPayload([string]$build) {
    $release = Join-Path $build 'runner/Release'
    $instance = Select-String -LiteralPath (Join-Path $build 'CMakeCache.txt') -Pattern '^CMAKE_GENERATOR_INSTANCE:INTERNAL=(.+)$'
    if (!$instance) { throw 'Cannot locate the Visual Studio installation used by CMake.' }
    $redist = Join-Path $instance.Matches[0].Groups[1].Value 'VC/Redist/MSVC'
    $crt = Get-ChildItem -Path "$redist/*/x64/Microsoft.VC*.CRT" -Directory |
        Where-Object { $_.Parent.Parent.Name -match '^\d+\.\d+\.\d+$' } |
        Sort-Object -Property { [version]$_.Parent.Parent.Name } -Descending |
        Select-Object -First 1
    if (!$crt) { throw 'Install the Visual Studio x64 C++ redistributable files.' }
    $payload = [ordered]@{}
    # Never include userdata or an older executable left in the build tree.
    $files = @('WalletWally.exe', 'flutter_windows.dll', 'dartjni.dll',
               'flutter_secure_storage_windows_plugin.dll', 'native_assets.json',
               'data/app.so', 'data/icudtl.dat')
    foreach ($name in $files) {
        $source = Join-Path $release $name
        $payload[$name] = $source
    }
    foreach ($name in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
        $source = Join-Path $crt.FullName $name
        $payload[$name] = $source
    }
    foreach ($file in Get-ChildItem -LiteralPath (Join-Path $release 'data/flutter_assets') -Recurse -File -Force) {
        $relative = $file.FullName.Substring($release.Length + 1).Replace('\', '/')
        $payload[$relative] = $file.FullName
    }
    return $payload
}
