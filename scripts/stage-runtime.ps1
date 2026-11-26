#Requires -Version 7.4
param(
    [Parameter(Mandatory)] [string] $BuildRoot,
    [Parameter(Mandatory)] [string] $VcpkgRoot,
    [Parameter(Mandatory)] [string] $RedistDir,
    [Parameter(Mandatory)] [string] $Stage
)

$ErrorActionPreference = 'Stop'
$bin = New-Item -ItemType Directory -Path (Join-Path $Stage 'bin') -Force

# Follow kicad-win-builder: stage the build's own runtime and copy the
# release DLLs and Python runtime from the same vcpkg installation.
$vcpkgBin = Join-Path $VcpkgRoot 'bin'
$python = Join-Path $VcpkgRoot 'tools' 'python3'
foreach ($folder in @($vcpkgBin, $RedistDir, $python)) {
    Get-ChildItem -LiteralPath $folder -File -Filter '*.dll' |
        Copy-Item -Destination $bin.FullName
}
Copy-Item -LiteralPath (Join-Path $python 'Lib') -Destination $bin.FullName -Recurse
$pythonExtensions = Join-Path $python 'DLLs'
if (Test-Path -LiteralPath $pythonExtensions -PathType Container) {
    Copy-Item -LiteralPath $pythonExtensions -Destination $bin.FullName -Recurse
}

$projectRuntime = @(
    'kicad/kicad-cli.exe'
    'pcbnew/_pcbnew.dll'
    'common/kicommon.dll'
    'common/gal/kigal.dll'
    '3d-viewer/3d_cache/sg/kicad_3dsg.dll'
    'api/kiapi.dll'
    'auth/auth.dll'
    'copilot/assistant/assistant.dll'
    'hq/runtime/hqruntime.dll'
    'hq/sdk/cpp/hqsdk.dll'
)
foreach ($file in $projectRuntime) {
    Copy-Item -LiteralPath (Join-Path $BuildRoot $file) -Destination $bin.FullName
}

if (!(Test-Path -LiteralPath (Join-Path $bin.FullName 'python311.dll') -PathType Leaf)) {
    throw 'KiCad requires python311.dll from the pinned vcpkg build.'
}
