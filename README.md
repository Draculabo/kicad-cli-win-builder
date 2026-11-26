# KiCad CLI for Windows

This repository builds and distributes `kicad-cli.exe` for Windows x64. Use the portable ZIP from PowerShell, in CI jobs, or as part of another Windows application. The repository maintains the build scripts, dependency pins, and package checks for these releases.

## Download and run

1. Download the Windows x64 ZIP from [GitHub Releases](https://github.com/Draculabo/kicad-cli-win-builder/releases). New releases use the filename `kicad-cli-<version>-win-x64.zip`. Older releases may use the `kicad-routing-cli-` prefix.
2. Extract the entire ZIP and open PowerShell in the extracted directory.
3. Check the CLI version and list the available commands.

   ```powershell
   .\bin\kicad-cli.exe version
   .\bin\kicad-cli.exe --help
   .\bin\kicad-cli.exe pcb --help
   ```

The ZIP includes the modules, DLLs, and Python runtime required by the build. Keep the extracted directory structure intact.

## Versions and command support

The current build is based on Huaqiu KiCad 10.0.8 and includes `kicad-cli` and the PCB module. See [sources.lock.json](sources.lock.json) for the pinned source and dependency versions. Command support depends on the release. The current package checks cover Specctra DSN export and SES import.

### Example: Export a DSN and apply an SES

Export the board as a Specctra DSN.

```powershell
.\bin\kicad-cli.exe pcb export specctra --protect-existing -o board.dsn board.kicad_pcb
```

Use a router that supports Specctra to turn `board.dsn` into `board.ses`. Then apply the session to a new copy of the board.

```powershell
.\bin\kicad-cli.exe pcb apply-session --session board.ses -o routed.kicad_pcb board.kicad_pcb
```

Choose an output path that does not exist. The CLI leaves the input PCB unchanged.

## Bundle the CLI with another application

Extract the entire ZIP into your application's resource directory and call `bin/kicad-cli.exe` relative to that directory. Pin the release and verify the ZIP's SHA-256 checksum during your build.

## Build from source

On Windows x64, install the Visual Studio 2022 C++ build tools and the Windows SDK. Use PowerShell 7.4 or later and make sure Git and Ninja are on `PATH`. The build script downloads and verifies the pinned versions of CMake and SWIG.

```powershell
git clone https://github.com/Draculabo/kicad-cli-win-builder.git
cd kicad-cli-win-builder
./scripts/build.ps1 -OutputZip ./dist/kicad-cli-10.0.8-win-x64.zip
./scripts/test-package.ps1 -ZipPath ./dist/kicad-cli-10.0.8-win-x64.zip
```

Build files go into `.work/` by default. The vcpkg cache uses `.cache/vcpkg/`. You can also run the [Build KiCad CLI for Windows workflow](https://github.com/Draculabo/kicad-cli-win-builder/actions/workflows/windows.yml) manually and download the ZIP after verification passes.

## Source and licenses

- `BUILD-INFO.txt` in the ZIP records the KiCad, build scripts, and vcpkg source commits.
- `licenses/` in the ZIP contains license files for KiCad and the included vcpkg dependencies. This repository does not currently declare a separate license for its build scripts.
