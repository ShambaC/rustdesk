# Build and pack rustdesk_portable.exe like the Windows x64 CI job (.github/workflows/flutter-build.yml).
# Needs the environment from setup-dev-windows.ps1 and the bridge files in place.
$ErrorActionPreference = 'Continue'  # PS 5.1 turns native stderr into errors under Stop
Set-Location $PSScriptRoot
# mingw's clang must not be on PATH, or bindgen picks its headers.
$env:Path = "C:\flutter\bin;C:\LLVM15\bin;" + ((($env:Path -split ';') | Where-Object { $_ -notmatch 'mingw64' }) -join ';')
$env:LIBCLANG_PATH = 'C:\LLVM15\bin'; $env:CLANG_PATH = 'C:\LLVM15\bin\clang.exe'; $env:VCPKG_ROOT = 'C:\vcpkg'

# build.rs writes BUILD_DATE (Settings > About) only when it reruns; touch it so every pack is stamped.
(Get-Item build.rs).LastWriteTime = Get-Date
python build.py --portable --flutter --skip-portable-pack --hwcodec --vram
if ($LASTEXITCODE) { throw 'build failed' }
git checkout -- flutter/pubspec.lock  # flutter build rewrites it

$out = 'flutter\build\windows\x64\runner\Release'
$tmp = Join-Path $env:TEMP 'rd-pack'; Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue; New-Item -ItemType Directory $tmp | Out-Null
function Get-Checked($url, $sha) {
    $f = Join-Path $tmp (Split-Path $url -Leaf)
    Invoke-WebRequest $url -OutFile $f
    if ((Get-FileHash $f -Algorithm SHA256).Hash -ne $sha) { throw "${f}: SHA-256 mismatch" }
    $f
}

$z = Get-Checked https://github.com/rustdesk-org/rdev/releases/download/usbmmidd_v2/usbmmidd_v2.zip 629b51e9944762bae73948171c65d09a79595cf4c771a82ebc003fbba5b24f51
Expand-Archive $z $tmp -Force
Remove-Item "$tmp\usbmmidd_v2\Win32" -Recurse
Remove-Item "$tmp\usbmmidd_v2\deviceinstaller64.exe", "$tmp\usbmmidd_v2\deviceinstaller.exe", "$tmp\usbmmidd_v2\usbmmidd.bat"
Remove-Item "$out\usbmmidd_v2" -Recurse -Force -ErrorAction SilentlyContinue
Move-Item "$tmp\usbmmidd_v2" $out

$d = Get-Checked https://github.com/rustdesk/hbb_common/releases/download/driver/rustdesk_printer_driver_v4-1.4.zip c4cf4d3b48c4d9079b243edc43bb1db03b076282bc259c9f49883e9db20fa8b5
$a = Get-Checked https://github.com/rustdesk/hbb_common/releases/download/driver/printer_driver_adapter.zip e90e5d52c8807b4c6293c78a52479338715e0bf396b1b34802777b8c452e6781
Expand-Archive $d $tmp -Force; Expand-Archive $a $tmp -Force
New-Item -ItemType Directory "$out\drivers" -Force | Out-Null
Remove-Item "$out\drivers\RustDeskPrinterDriver" -Recurse -Force -ErrorAction SilentlyContinue
Move-Item "$tmp\rustdesk_printer_driver_v4-1.4" "$out\drivers\RustDeskPrinterDriver"
Copy-Item "$tmp\printer_driver_adapter.dll" $out -Force

$res = Get-ChildItem flutter\build -Recurse -Filter Runner.res | Select-Object -First 1
if ($res) { Copy-Item $res.FullName libs\portable\Runner.res -Force }

Push-Location libs\portable
uv run --no-project --with brotli python generate.py -f "../../$out" -o . -e "../../$out/rustdesk.exe"
$rc = $LASTEXITCODE
Remove-Item app_metadata.toml, Runner.res -ErrorAction SilentlyContinue
Pop-Location
if ($rc) { throw 'pack failed' }
Copy-Item target\release\rustdesk-portable-packer.exe rustdesk_portable.exe -Force
Get-Item rustdesk_portable.exe | Select-Object FullName, Length
