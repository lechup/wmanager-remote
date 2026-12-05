# wmanager remote, trial 7: RustDesk's open virtual display driver, RustDeskIddDriver (MS-PL, from Microsoft's
# Indirect Display Driver sample), built from its source with the WDK of the runner, for privacy mode 2 instead of
# Amyuni's closed usbmmidd_v2. The driver package (.inf, .dll, .cat) is signed with a THROWAWAY self-signed code
# signing certificate made in this job: its private key never leaves the runner (not exportable, not uploaded), only
# its .cer goes into the artifact, for the test machine's Root and TrustedPublisher stores.
# The unsigned files' SHA-256 (unsigned.sha256) is what two builds compare: a catalog and a signature carry the time.
# Usage: wmanager\build\build-idd.ps1 <out-folder>   (Visual Studio 2022 with the WDK, git)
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

# The driver's source at a pinned commit (2026-11-25, "report discarded frames and clean up indirect monitors")
$commit = '1eac3d28ad077e82662396869f0df364bf990992'
$src = "$tools\RustDeskIddDriver"
Invoke-Native 'driver clone' { git clone -q https://github.com/rustdesk-org/RustDeskIddDriver $src }
Invoke-Native 'driver checkout' { git -C $src checkout -q $commit }
# The INF's DriverVer: the driver commit's date, not the build's (stampinf stamps the clock otherwise)
$driverDate = [DateTimeOffset]::FromUnixTimeSeconds([long](git -C $src log -1 --format=%ct)).UtcDateTime.ToString('MM/dd/yyyy')
$driverVersion = '1.0.0.0'

# No time in the PE files, as in the program's build
$env:CL = '/Brepro'
$env:LINK = '/Brepro'

# 64-bit MSBuild: WDK 10.0.26100 ships its INF check (InfVerif.dll) for x64 and arm64 only, and the 32-bit MSBuild
# fails with "Unable to load DLL 'x86\InfVerif.dll'" (RustDeskIddDriver's own CI fails so since 2025)
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$msbuild = & $vswhere -latest -requires Microsoft.Component.MSBuild -find 'MSBuild\Current\Bin\amd64\MSBuild.exe' |
    Select-Object -First 1
if (-not $msbuild) { throw '64-bit MSBuild not found' }
$kits = "${env:ProgramFiles(x86)}\Windows Kits\10"
$wdk = Get-ChildItem "$kits\bin" -Directory | Where-Object { Test-Path "$($_.FullName)\x64\stampinf.exe" } |
    Sort-Object { [version]$_.Name } | Select-Object -Last 1
if (-not $wdk) { throw 'WDK not found (no stampinf.exe)' }
"WDK $($wdk.Name), MSBuild $msbuild" | Tee-Object "$Out\toolchain.txt"
Get-ChildItem "$kits\Include" -Directory | ForEach-Object { "Windows Kits include: $($_.Name)" } |
    Tee-Object -Append "$Out\toolchain.txt"

# SignMode=Off: the WDK would otherwise test-sign with a certificate of its own making
Invoke-Native 'msbuild driver' {
    & $msbuild "$src\RustDeskIddDriver\RustDeskIddDriver.vcxproj" -p:Configuration=Release -p:Platform=x64 `
        -p:TargetVersion=Windows10 -p:SignMode=Off -nologo -v:minimal
}
# The WDK's package folder (the stamped INF and the DLL; its catalog, if any, is made again below)
$built = "$src\RustDeskIddDriver\x64\Release\RustDeskIddDriver"
Get-ChildItem $built -File | ForEach-Object { "package file: $($_.Name) $($_.Length)" }
$pkg = "$Out\RustDeskIddDriver"
New-Item -ItemType Directory -Force -Path $pkg | Out-Null
Copy-Item "$built\RustDeskIddDriver.inf", "$built\RustDeskIddDriver.dll" $pkg
# The source's licence, which MS-PL asks to keep with the files
Copy-Item "$src\LICENSE" "$pkg\LICENSE.txt"

Invoke-Native 'stampinf' {
    & "$($wdk.FullName)\x64\stampinf.exe" -f "$pkg\RustDeskIddDriver.inf" -d $driverDate -v $driverVersion
}
Select-String -Path "$pkg\RustDeskIddDriver.inf" -Pattern '^DriverVer|UmdfLibraryVersion|NT(amd64|\$ARCH)' |
    ForEach-Object { $_.Line } | Tee-Object "$Out\inf-stamp.txt"

# The unsigned files, for the comparison of two builds
$lines = Get-ChildItem $pkg -File | Sort-Object Name | ForEach-Object {
    '{0}  {1}' -f (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower(), $_.Name
}
[IO.File]::WriteAllLines("$Out\unsigned.sha256", [string[]]$lines)

# The throwaway certificate: RSA 3072, code signing, three months, its key not exportable
$cert = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=wmanager remote trial driver (throwaway)' `
    -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 -KeyExportPolicy NonExportable `
    -CertStoreLocation Cert:\CurrentUser\My -NotAfter (Get-Date).AddMonths(3)
Export-Certificate -Cert $cert -FilePath "$Out\RustDeskIddDriver.cer" -Type CERT | Out-Null
"certificate $($cert.Thumbprint), SHA-256 $((Get-FileHash -Algorithm SHA256 "$Out\RustDeskIddDriver.cer").Hash.ToLower())" |
    Tee-Object "$Out\certificate.txt"

$signtool = "$($wdk.FullName)\x64\signtool.exe"
# The DLL first (the catalog holds its Authenticode hash, which leaves the signature out), then the catalog
Invoke-Native 'sign dll' { & $signtool sign /q /fd sha256 /sha1 $cert.Thumbprint /s My "$pkg\RustDeskIddDriver.dll" }
$inf2cat = Get-ChildItem "$($wdk.FullName)" -Recurse -Filter Inf2Cat.exe | Select-Object -First 1
if (-not $inf2cat) { throw 'Inf2Cat.exe not found' }
Invoke-Native 'inf2cat' { & $inf2cat.FullName "/driver:$pkg" '/os:10_X64,10_VB_X64,10_CO_X64,10_NI_X64,10_GE_X64' }
Invoke-Native 'sign catalog' { & $signtool sign /q /fd sha256 /sha1 $cert.Thumbprint /s My "$pkg\RustDeskIddDriver.cat" }
# Checked as the test machine will: the .cer in the machine's Root and TrustedPublisher stores (the machine's, as
# the user's Root store asks in a dialog), the DLL against the catalog; then out of the stores again
$trust = 'Cert:\LocalMachine\Root', 'Cert:\LocalMachine\TrustedPublisher'
foreach ($store in $trust) { Import-Certificate -FilePath "$Out\RustDeskIddDriver.cer" -CertStoreLocation $store | Out-Null }
try {
    Invoke-Native 'verify' { & $signtool verify /pa /c "$pkg\RustDeskIddDriver.cat" "$pkg\RustDeskIddDriver.dll" }
    Invoke-Native 'verify catalog' { & $signtool verify /pa "$pkg\RustDeskIddDriver.cat" }
} finally {
    foreach ($store in $trust) { Remove-Item "$store\$($cert.Thumbprint)" -ErrorAction SilentlyContinue }
    # The key goes with the runner; removed here too
    Remove-Item "Cert:\CurrentUser\My\$($cert.Thumbprint)" -DeleteKey -ErrorAction SilentlyContinue
}

Get-ChildItem $pkg -File | Sort-Object Name | ForEach-Object {
    '{0}  {1}  {2}' -f (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLower(), $_.Length, $_.Name
} | Tee-Object "$Out\signed.sha256"
