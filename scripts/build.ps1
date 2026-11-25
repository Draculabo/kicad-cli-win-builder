#Requires -Version 7.4
param(
    [Parameter(Mandatory)] [string] $OutputZip,
    [string] $WorkRoot = (Join-Path $PSScriptRoot '..' '.work')
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$repo = Split-Path -Parent $PSScriptRoot
$lock = Get-Content -LiteralPath (Join-Path $repo 'sources.lock.json') -Raw | ConvertFrom-Json
$work = [IO.Path]::GetFullPath($WorkRoot)
$zip = [IO.Path]::GetFullPath($OutputZip)

function Get-PinnedCheckout($Remote, [string] $Destination, [string] $Ref) {
    if (!(Test-Path -LiteralPath (Join-Path $Destination '.git'))) {
        git init -q $Destination
    }

    # A failed download may leave an initialized repository without a HEAD.
    $PSNativeCommandUseErrorActionPreference = $false
    $checkedOut = git -C $Destination rev-parse --verify --quiet HEAD
    $PSNativeCommandUseErrorActionPreference = $true
    if (!$checkedOut) {
        git -C $Destination fetch --no-tags --depth=1 $Remote.url $Ref
        git -C $Destination checkout --quiet --detach FETCH_HEAD
        $checkedOut = git -C $Destination rev-parse HEAD
    }

    if ($checkedOut -ne $Remote.commit) {
        throw "Expected $($Remote.commit) in $Destination, found $checkedOut. Use a fresh work directory."
    }
}

function Get-PinnedTool($Tool) {
    $toolDir = Join-Path $work 'tools' $Tool.directory
    $archive = "$toolDir.zip"
    if (!(Test-Path -LiteralPath $archive)) {
        Invoke-WebRequest -Uri $Tool.url -OutFile "$archive.download"
        Move-Item -LiteralPath "$archive.download" -Destination $archive
    }

    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $Tool.sha256) {
        throw "SHA-256 mismatch for $archive."
    }

    if (!(Test-Path -LiteralPath $toolDir)) {
        Expand-Archive -LiteralPath $archive -DestinationPath (Split-Path -Parent $toolDir)
    }

    return $toolDir
}

if (!$IsWindows) {
    throw 'This build requires Windows x64 and Visual Studio 2022 C++ tools.'
}

$programFilesX86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
$vswhere = Join-Path $programFilesX86 'Microsoft Visual Studio' 'Installer' 'vswhere.exe'
$vsArgs = @(
    '-latest', '-products', '*', '-version', '[17.0,18.0)',
    '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath'
)
$vs = & $vswhere @vsArgs
if (!$vs) {
    throw 'Visual Studio 2022 C++ x64 tools were not found.'
}
Import-Module (Join-Path $vs 'Common7' 'Tools' 'Microsoft.VisualStudio.DevShell.dll')
Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments '-arch=x64 -host_arch=x64'
$ninja = (Get-Command ninja.exe -ErrorAction Stop).Source
$dumpbin = (Get-Command dumpbin.exe -ErrorAction Stop).Source
$redist = Join-Path $env:VCToolsRedistDir 'x64' 'Microsoft.VC143.CRT'
if (!(Test-Path -LiteralPath $redist -PathType Container)) {
    throw "Visual C++ x64 redistributables were not found in $redist."
}

$cache = Join-Path $repo '.cache' 'vcpkg'
New-Item -ItemType Directory -Force -Path $cache, (Join-Path $work 'tools') | Out-Null
$env:VCPKG_BINARY_SOURCES = "clear;files,$cache,readwrite"
$cmake = Join-Path (Get-PinnedTool $lock.cmake) 'bin' 'cmake.exe'
$swig = Join-Path (Get-PinnedTool $lock.swig) 'swig.exe'

$source = Join-Path $work 'kicad'
$vcpkg = Join-Path $work 'vcpkg'
$build = Join-Path $work 'build'
$patch = Join-Path $repo 'patches' '0001-specctra-routing-cli.patch'
Get-PinnedCheckout $lock.kicad $source $lock.kicad.ref
Get-PinnedCheckout $lock.vcpkg $vcpkg $lock.vcpkg.commit

# Reuse a checkout only if it is clean or already contains exactly the routing patch.
$changes = git -C $source status --porcelain
if (!$changes) {
    git -C $source apply --index --whitespace=error $patch
} else {
    git -C $source apply --reverse --check --index $patch
    $unstaged = $changes | Where-Object { $_[1] -ne ' ' }
    $patchFiles = git apply --numstat $patch | ForEach-Object { ($_ -split "\t", 3)[2] }
    $patchHashes = Select-String -LiteralPath $patch -Pattern '^index [0-9a-f]{40}\.\.([0-9a-f]{40})' |
        ForEach-Object { $_.Matches[0].Groups[1].Value }
    $index = git -C $source diff --cached --raw --no-abbrev --no-renames
    $indexFiles = $index | ForEach-Object { ($_ -split "\t", 2)[1] }
    $indexHashes = $index | ForEach-Object { ($_ -split ' ', 5)[3] }
    if ($unstaged -or (Compare-Object $patchFiles $indexFiles) -or (Compare-Object $patchHashes $indexHashes)) {
        throw 'Unexpected changes in the KiCad checkout. Use a fresh work directory.'
    }
}

Push-Location $vcpkg
try {
    & .\bootstrap-vcpkg.bat -disableMetrics
} finally {
    Pop-Location
}

$triplet = 'x64-windows-release'
$overlay = Join-Path $repo 'triplets'
$toolchain = Join-Path $vcpkg 'scripts' 'buildsystems' 'vcpkg.cmake'
$cmakeArgs = @(
    '-S', $source, '-B', $build, '-G', 'Ninja',
    "-DCMAKE_MAKE_PROGRAM=$ninja", '-DCMAKE_BUILD_TYPE=Release',
    "-DCMAKE_TOOLCHAIN_FILE=$toolchain", "-DSWIG_EXECUTABLE=$swig",
    "-DVCPKG_TARGET_TRIPLET=$triplet", "-DVCPKG_HOST_TRIPLET=$triplet",
    "-DVCPKG_OVERLAY_TRIPLETS=$overlay",
    '-DVCPKG_INSTALL_OPTIONS=--clean-after-build',
    '-DKICAD_BUILD_I18N=OFF', '-DKICAD_BUILD_QA_TESTS=OFF', '-DKICAD_SCRIPTING_WXPYTHON=OFF'
)
& $cmake @cmakeArgs
& $cmake --build $build --target kicad-cli pcbnew_kiface --parallel 4

$stage = Join-Path $work "stage-$([guid]::NewGuid())"
$installed = Join-Path $build 'vcpkg_installed' $triplet
$stageArgs = @(
    "-DBUILD_ROOT=$build", "-DVCPKG_BIN=$installed/bin", "-DREDIST_DIR=$redist",
    "-DDUMPBIN=$dumpbin", "-DSTAGE_DIR=$stage", '-P', (Join-Path $PSScriptRoot 'stage-runtime.cmake')
)
& $cmake @stageArgs

$licenses = Join-Path $stage 'licenses'
New-Item -ItemType Directory -Path $licenses | Out-Null
Get-ChildItem -LiteralPath $source -File -Filter 'LICENSE*' |
    Copy-Item -Destination $licenses
$portLicenses = New-Item -ItemType Directory -Path (Join-Path $licenses 'vcpkg')
Get-ChildItem -LiteralPath (Join-Path $installed 'share') -Directory | ForEach-Object {
    $copyright = Join-Path $_.FullName 'copyright'
    if (Test-Path -LiteralPath $copyright -PathType Leaf) {
        Copy-Item -LiteralPath $copyright -Destination (Join-Path $portLicenses.FullName "$($_.Name).txt")
    }
}

$builderCommit = git -C $repo rev-parse HEAD
@(
    "KiCad source: $($lock.kicad.url) @ $($lock.kicad.commit)"
    "Build scripts and source patch: https://github.com/Draculabo/kicad-cli-win-builder/tree/$builderCommit"
    "vcpkg: $($lock.vcpkg.url) @ $($lock.vcpkg.commit)"
    "Triplet: $triplet"
) | Set-Content -LiteralPath (Join-Path $stage 'BUILD-INFO.txt') -Encoding utf8

New-Item -ItemType Directory -Force -Path (Split-Path -Parent $zip) | Out-Null
Compress-Archive -Path (Join-Path $stage '*') -DestinationPath $zip -CompressionLevel Optimal -Force
Get-FileHash -LiteralPath $zip -Algorithm SHA256
