#Requires -Version 7.4
param([Parameter(Mandatory)] [string] $ZipPath)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$zip = (Resolve-Path -LiteralPath $ZipPath).Path
$fixtures = Join-Path $PSScriptRoot '..' 'tests' 'fixtures'
$work = Join-Path $PSScriptRoot '..' '.work' "verify $([guid]::NewGuid())"
$package = Join-Path $work 'extracted package'
$inputDir = Join-Path $work 'board files'
New-Item -ItemType Directory -Path $inputDir | Out-Null

Expand-Archive -LiteralPath $zip -DestinationPath $package
$cli = (Resolve-Path -LiteralPath (Join-Path $package 'bin' 'kicad-cli.exe')).Path
Copy-Item -LiteralPath (Join-Path $fixtures 'board.kicad_pcb'), (Join-Path $fixtures 'board.ses') -Destination $inputDir

$board = Join-Path $inputDir 'board.kicad_pcb'
$session = Join-Path $inputDir 'board.ses'
$dsn = Join-Path $inputDir 'board.dsn'
$routed = Join-Path $inputDir 'routed.kicad_pcb'
$original = (Get-FileHash -LiteralPath $board).Hash

$environment = @{
    PATH = "$env:SystemRoot\System32;$env:SystemRoot"
    KICAD_CONFIG_HOME = (Join-Path $work 'config')
    KICAD_RUN_FROM_BUILD_DIR = $null
    KICAD_STOCK_DATA_HOME = $null
}
$previous = @{}

Push-Location $inputDir
try {
    foreach ($name in $environment.Keys) {
        $variable = "Env:$name"
        $previous[$name] = (Get-Item -LiteralPath $variable -ErrorAction SilentlyContinue).Value
        if ($null -eq $environment[$name]) {
            # KiCad selects the build layout when the variable exists, even if empty.
            Remove-Item -LiteralPath $variable -ErrorAction SilentlyContinue
        } else {
            Set-Item -LiteralPath $variable -Value $environment[$name]
        }
    }

    $log = & $cli pcb export specctra --protect-existing -o $dsn $board 2>&1
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $dsn -PathType Leaf)) {
        throw "PCB to DSN failed: $log"
    }
    if ([regex]::Matches((Get-Content -LiteralPath $dsn -Raw), '\(type fix\)').Count -lt 2) {
        throw 'The DSN did not protect the original track and via.'
    }

    $log = & $cli pcb apply-session --session $session -o $routed $board 2>&1
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $routed -PathType Leaf)) {
        throw "Applying the SES failed: $log"
    }
    $result = Get-Content -LiteralPath $routed -Raw
    $blocks = [regex]::Split($result, '\r?\n\t(?=\()')
    $tracks = @($blocks | Where-Object { $_ -match '^\(segment\b' })
    $originalTrack = $tracks | Where-Object { $_ -match '4cc36d9f-c38a-402b-a28c-e54b14084fcc' }
    $newTrack = $tracks | Where-Object { $_ -match '\(end 14 10\)' }
    $originalVia = $blocks | Where-Object { $_ -match '6cc5e2e8-ad7d-41ab-9b11-38be232ba585' }
    $footprint = $blocks | Where-Object { $_ -match '^\(footprint\b' }
    if ($tracks.Count -ne 2 -or !$originalTrack -or $originalTrack -match '\(locked yes\)' -or
        $originalVia -notmatch '\(locked yes\)' -or $newTrack -notmatch '\(net "GND"\)' -or
        $footprint -notmatch '\(at 10 10\)') {
        throw 'The routed PCB did not preserve the original copper and placement or add the expected GND track.'
    }

    $invalidSession = Join-Path $inputDir 'invalid.ses'
    $invalidOutput = Join-Path $inputDir 'invalid.kicad_pcb'
    (Get-Content -LiteralPath $session -Raw).Replace('(net GND', '(net MISSING') |
        Set-Content -LiteralPath $invalidSession -Encoding utf8
    $log = & $cli pcb apply-session --session $invalidSession -o $invalidOutput $board 2>&1
    if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $invalidOutput) -or "$log" -notmatch 'MISSING') {
        throw "An SES with an unknown net must be rejected without writing an output: $log"
    }
    if ((Get-FileHash -LiteralPath $board).Hash -ne $original) {
        throw 'The input PCB was changed.'
    }
} finally {
    Pop-Location
    foreach ($name in $previous.Keys) {
        $variable = "Env:$name"
        if ($null -eq $previous[$name]) {
            Remove-Item -LiteralPath $variable -ErrorAction SilentlyContinue
        } else {
            Set-Item -LiteralPath $variable -Value $previous[$name]
        }
    }
}

Write-Host 'The extracted ZIP passed the DSN export and SES import checks.'
