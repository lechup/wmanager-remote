# wmanager remote: builds the Windows program from the checked-out commit (trial 1, the fork's build), on a Windows
# runner with Visual Studio 2022 (Flutter builds Windows programs only on Windows). The steps are RustDesk 1.5.3's
# (its removed flutter-build.yml, build-for-windows-flutter x64, and third-party-RustDeskTempTopMostWindow.yml),
# everything pinned: Rust 1.75.0, Flutter 3.24.5 and RustDesk's own Flutter engine by checksum, vcpkg by commit,
# WindowInjection.dll (privacy mode) built from its commit. Left out: RustDesk's prebuilt virtual display and printer
# drivers (binaries of RustDesk's, for features to decide on).
# Usage: wmanager\build\build-windows.ps1 <out-folder>   (LLVM 15 installed, LIBCLANG_PATH set; git, python, rustup)
param([Parameter(Mandatory)][string]$Out)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = (Resolve-Path "$PSScriptRoot\..\..").Path
$tools = 'C:\wm-tools'
New-Item -ItemType Directory -Force -Path $tools, $Out | Out-Null
$Out = (Resolve-Path $Out).Path

function Invoke-Native([string]$What, [scriptblock]$Run) {
    & $Run
    if ($LASTEXITCODE -ne 0) { throw "$What failed ($LASTEXITCODE)" }
}
function Get-Checked([string]$Url, [string]$File, [string]$Sha256) {
    Invoke-WebRequest -Uri $Url -OutFile $File
    $got = (Get-FileHash -Algorithm SHA256 $File).Hash
    if ($got -ne $Sha256.ToUpper()) { throw "$Url`: SHA-256 $got, expected $Sha256" }
}

# File times and the commit, as on Linux
Set-Location $root
$env:SOURCE_DATE_EPOCH = (git log -1 --format=%ct)
$env:CARGO_INCREMENTAL = '0'
# No time in the programs: MSVC's compiler and linker read CL and LINK, so this reaches Rust's linking, Flutter's
# runner and plugins (CMake) and WindowInjection.dll (MSBuild); /Brepro puts a hash where a PE file has a time
$env:CL = '/Brepro'
$env:LINK = '/Brepro'
# The build date from SOURCE_DATE_EPOCH, not the clock (hbb_common is RustDesk's submodule: patched here)
Invoke-Native 'build date patch' { git -C "$root\libs\hbb_common" apply "$root\wmanager\build\hbb_common-build-date.patch" }

# Rust 1.75.0
Invoke-Native 'rustup' { rustup toolchain install 1.75.0 --profile minimal --component rustfmt }
Invoke-Native 'rustup default' { rustup default 1.75.0 }

# Flutter 3.24.5 and RustDesk's patch to its dropdown menu. Trial 8: Flutter's own engine, as `flutter precache`
# fetches it, not RustDesk's (rustdesk/engine, flutter-3.24.4-fix-desktop-multi-window-plugin-crash: one line of
# flutter_windows_engine.cc for flutter/flutter#155685, a crash when a window of desktop_multi_window is closed)
Get-Checked 'https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.24.5-stable.zip' `
    "$tools\flutter.zip" 'b8a7485acd3c6fb23a76b7ac09f89e8d93d62fbff7147c6f5f8c5686d949eeac'
Invoke-Native 'flutter unpack' { tar -xf "$tools\flutter.zip" -C $tools }
$flutter = "$tools\flutter"
$env:Path = "$flutter\bin;$env:Path"
Invoke-Native 'git safe.directory' { git config --global --add safe.directory '*' }
Invoke-Native 'flutter patch' { git -C $flutter apply "$root\.github\patches\flutter_3.24.4_dropdown_menu_enableFilter.diff" }
Invoke-Native 'flutter config' { flutter config --no-analytics --no-cli-animations }
Invoke-Native 'flutter precache' { flutter precache --windows --no-android --no-ios --no-web }
# The engine the program carries, to tell the two apart on the test machine
Get-FileHash -Algorithm SHA256 "$flutter\bin\cache\artifacts\engine\windows-x64-release\flutter_windows.dll" |
    ForEach-Object { "flutter_windows.dll (Flutter's own engine): $($_.Hash.ToLower())" } | Tee-Object "$Out\engine.txt"

# vcpkg at RustDesk's commit, its libraries static
$env:VCPKG_ROOT = "$tools\vcpkg"
$env:VCPKG_DISABLE_METRICS = '1'
$env:VCPKG_DEFAULT_HOST_TRIPLET = 'x64-windows-static'
Invoke-Native 'vcpkg clone' { git clone -q https://github.com/microsoft/vcpkg.git $env:VCPKG_ROOT }
Invoke-Native 'vcpkg checkout' { git -C $env:VCPKG_ROOT checkout -q 9e593bb18ea69cc5095e012465dcd675a822ed0d }
Invoke-Native 'vcpkg bootstrap' { & "$env:VCPKG_ROOT\bootstrap-vcpkg.bat" -disableMetrics }
Invoke-Native 'vcpkg install' {
    & "$env:VCPKG_ROOT\vcpkg.exe" install --triplet x64-windows-static --x-install-root="$env:VCPKG_ROOT\installed"
}

# The bridge between Rust and Flutter (bridge.yml)
Invoke-Native 'cargo-expand' { cargo install --locked cargo-expand --version 1.0.95 }
Invoke-Native 'bridge codegen' { cargo install --locked flutter_rust_bridge_codegen --version 1.80.1 --features uuid }
Push-Location flutter; Invoke-Native 'flutter pub get' { flutter pub get }; Pop-Location
Invoke-Native 'bridge' {
    flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs --dart-output ./flutter/lib/generated_bridge.dart `
        --c-output ./flutter/macos/Runner/bridge_generated.h
}

# mozjpeg-sys (camera support) takes its assembly files in the directory order, which depends on the file system:
# patched to take them sorted
Invoke-Native 'cargo fetch' { cargo fetch --locked }
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { "$env:USERPROFILE\.cargo" }
$mozjpeg = Get-ChildItem -Directory "$cargoHome\registry\src\*\mozjpeg-sys-2.2.2" | Select-Object -First 1
Push-Location $mozjpeg.FullName
# The checkout's patch has CRLF line ends (Git for Windows), the crate's sources LF
$lf = "$tools\mozjpeg-sys-sorted.patch"
[IO.File]::WriteAllText($lf, ([IO.File]::ReadAllText("$root\wmanager\build\mozjpeg-sys-sorted.patch") -replace "`r`n", "`n"))
Invoke-Native 'mozjpeg-sys patch' { git apply $lf }
Pop-Location

# The program (build-for-windows-flutter, x64)
Invoke-Native 'build.py' { python .\build.py --portable --flutter --skip-portable-pack --hwcodec --vram }
$program = "$Out\rustdesk"
if (Test-Path $program) { Remove-Item -Recurse -Force $program }
Copy-Item -Recurse "$root\flutter\build\windows\x64\runner\Release" $program

# WindowInjection.dll, privacy mode's top-most window (third-party-RustDeskTempTopMostWindow.yml)
Invoke-Native 'TopMostWindow clone' {
    git clone -q https://github.com/rustdesk-org/RustDeskTempTopMostWindow "$tools\TopMostWindow"
}
Invoke-Native 'TopMostWindow checkout' { git -C "$tools\TopMostWindow" checkout -q ecd8d6a139eee76845ea66423fb739af450fda90 }
$msbuild = & "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -requires Microsoft.Component.MSBuild `
    -find 'MSBuild\**\Bin\MSBuild.exe' | Select-Object -First 1
Invoke-Native 'msbuild' {
    & $msbuild "$tools\TopMostWindow\WindowInjection\WindowInjection.vcxproj" -p:Configuration=Release -p:Platform=x64 `
        -p:TargetVersion=Windows10 -nologo -v:minimal
}
Copy-Item "$tools\TopMostWindow\WindowInjection\x64\Release\WindowInjection.dll" $program

# What came out: each file's SHA-256, and the size
$lines = Get-ChildItem $program -Recurse -File | Sort-Object FullName | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower(), $_.FullName.Substring($Out.Length + 1).Replace('\', '/')
}
[IO.File]::WriteAllLines("$Out\files.sha256", [string[]]$lines)
$size = (Get-ChildItem $program -Recurse -File | Measure-Object -Sum Length).Sum
"files $(@($lines).Count), $([math]::Round($size / 1MB, 1)) MB" | Tee-Object "$Out\size.txt"
& "$program\rustdesk.exe" --version | Tee-Object "$Out\version.txt"
