# RustDesk Windows dev env, pinned to the versions in .github/workflows/flutter-build.yml.
$ErrorActionPreference = 'Continue'  # PS 5.1 turns native stderr into errors under Stop
$repo = 'F:\Projects\rustdesk'
$vcpkgCommit = '9e593bb18ea69cc5095e012465dcd675a822ed0d'
$flutterVer = '3.24.5'
$llvmVer = '15.0.6'

function Step($m) { Write-Host "=== $m $(Get-Date -Format HH:mm:ss)" }

# LLVM (libclang for bindgen)
if (-not (Test-Path C:\LLVM15\bin\libclang.dll)) {
    Step 'LLVM'
    $exe = "$env:TEMP\LLVM-$llvmVer-win64.exe"
    Invoke-WebRequest "https://github.com/llvm/llvm-project/releases/download/llvmorg-$llvmVer/LLVM-$llvmVer-win64.exe" -OutFile $exe
    Start-Process $exe -ArgumentList '/S', '/D=C:\LLVM15' -Wait
    if (-not (Test-Path C:\LLVM15\bin\libclang.dll)) { throw 'LLVM install failed' }
}
[Environment]::SetEnvironmentVariable('LIBCLANG_PATH', 'C:\LLVM15\bin', 'User')

# Flutter
if (-not (Test-Path C:\flutter\.rd-patched)) {
    Step 'Flutter clone'
    if (-not (Test-Path C:\flutter\bin\flutter.bat)) { git clone --depth 1 -b $flutterVer https://github.com/flutter/flutter.git C:\flutter }
    git -C C:\flutter apply "$repo\.github\patches\flutter_3.24.4_dropdown_menu_enableFilter.diff"; if ($LASTEXITCODE) { throw "flutter patch failed" }; New-Item C:\flutter\.rd-patched | Out-Null
}
$env:Path = "C:\flutter\bin;$env:Path"
# Flutter 3.24.5 maps Visual Studio 2026 (18) to the 2019 CMake generator and fails; add the mapping.
$vs = 'C:\flutter\packages\flutter_tools\lib\src\windows\visual_studio.dart'
if (-not (Select-String -Path $vs -Pattern 'Visual Studio 18 2026' -Quiet)) {
    (Get-Content $vs -Raw).Replace("      17 => 'Visual Studio 17 2022',", "      18 => 'Visual Studio 18 2026',`n      17 => 'Visual Studio 17 2022',") | Set-Content $vs -NoNewline
    Remove-Item C:\flutter\bin\cache\flutter_tools.stamp, C:\flutter\bin\cache\flutter_tools.snapshot -ErrorAction SilentlyContinue
}
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath -notlike '*C:\flutter\bin*') { [Environment]::SetEnvironmentVariable('Path', "C:\flutter\bin;$userPath", 'User') }
Step 'Flutter precache'
flutter config --no-analytics | Out-Null
flutter precache --windows
# rustdesk custom engine (flutter/flutter#155685), same hash check as CI
$zip = "$env:TEMP\windows-x64-release.zip"
Invoke-WebRequest https://github.com/rustdesk/engine/releases/download/main/windows-x64-release.zip -OutFile $zip
if ((Get-FileHash $zip -Algorithm SHA256).Hash -ne 'ec8cabf36ee4ff24c8d98de25b00e70781eb03876265aee84d0fe554a110036e') { throw 'engine zip SHA-256 mismatch' }
$tmp = "$env:TEMP\rd-engine"; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
Expand-Archive $zip $tmp
Copy-Item "$tmp\*" C:\flutter\bin\cache\artifacts\engine\windows-x64-release\ -Recurse -Force
Push-Location "$repo\flutter"; flutter pub get --enforce-lockfile; Pop-Location

# vcpkg (manifest install from repo root, like CI)
if (-not (Test-Path C:\vcpkg\vcpkg.exe)) {
    Step 'vcpkg clone'
    git clone https://github.com/microsoft/vcpkg.git C:\vcpkg
    git -C C:\vcpkg checkout $vcpkgCommit
    & C:\vcpkg\bootstrap-vcpkg.bat -disableMetrics
}
[Environment]::SetEnvironmentVariable('VCPKG_ROOT', 'C:\vcpkg', 'User')
$env:VCPKG_ROOT = 'C:\vcpkg'
$env:VCPKG_DEFAULT_HOST_TRIPLET = 'x64-windows-static'
Step 'vcpkg install (long: ffmpeg, aom, libvpx...)'
Push-Location $repo
& C:\vcpkg\vcpkg.exe install --triplet x64-windows-static --x-install-root=C:\vcpkg\installed
if ($LASTEXITCODE) { throw "vcpkg install failed: $LASTEXITCODE" }
Pop-Location
Step 'DONE'
# Bridge files are gitignored and must not be regenerated locally (AGENTS.md); take them from an
# upstream CI run whose src/flutter_ffi.rs matches, e.g.:
#   gh run download <run-id> -R rustdesk/rustdesk -n bridge-artifact -D bridge; copy into src/ and flutter/
# Build (mingw's clang must not be on PATH, or bindgen picks its headers):
#   $env:Path = "C:\flutter\bin;C:\LLVM15\bin;" + ((($env:Path -split ';') | ? { $_ -notmatch 'mingw64' }) -join ';')
#   $env:LIBCLANG_PATH='C:\LLVM15\bin'; $env:CLANG_PATH='C:\LLVM15\bin\clang.exe'; $env:VCPKG_ROOT='C:\vcpkg'
#   python build.py --portable --flutter --skip-portable-pack --hwcodec --vram
# Single-file exe: cd libs/portable; uv run --no-project --with brotli python generate.py -f ../../flutter/build/windows/x64/runner/Release -o . -e ../../flutter/build/windows/x64/runner/Release/rustdesk.exe
