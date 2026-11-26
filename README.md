# KiCad Windows 布线 CLI

这个仓库从 `Draculabo/kicad` 的 `codex/routing-cli-10.0.8` 分支构建 Windows x64 布线 CLI。源码基于华秋 KiCad 10.0.8，包含 Specctra DSN 导出和 SES 回导命令。DSH 随包分发 ZIP，解压后直接调用 `bin\kicad-cli.exe`，无需安装 KiCad 或 Python。请保留 `bin` 下的 PCB 模块、DLL 和随包的 Python 运行时。CI 检出 `sources.lock.json` 固定的源码提交。

```powershell
.\bin\kicad-cli.exe pcb export specctra --protect-existing -o board.dsn board.kicad_pcb
.\bin\kicad-cli.exe pcb apply-session --session board.ses -o routed.kicad_pcb board.kicad_pcb
```

第一条命令导出供 FreeRouting 使用的 DSN。布线引擎生成 SES 后，第二条命令将它回导到新的 PCB 文件。输出 PCB 路径须为尚不存在的文件。

## GitHub Actions

- 在 Actions 里手动运行 **Windows routing CLI**。验证通过后，在此次运行的 Artifacts 下载 `kicad-routing-cli-10.0.8-win-x64.zip`。
- 推送匹配 `cli-v*` 的标签会执行同一套构建和验证，并将 ZIP 作为同名 GitHub Release 的附件。例如标签可用 `cli-v10.0.8-1`。
- 构建固定的 KiCad 提交和 vcpkg 版本，只编译 `kicad-cli` 与 `pcbnew_kiface`。独立的 Windows 作业会解压 ZIP，清理测试进程的工具搜索路径，再验证 DSN 导出、SES 回导、原板保持和未知网络拒绝。ZIP 内的 `BUILD-INFO.txt` 记录源码与构建提交。

## 本地运行

在带有 Visual Studio 2022 x64 C++ 工具和 Windows SDK 的 Windows 上，用 PowerShell 7.4 或更新版本运行。脚本需要 Git 和 Ninja；CMake 和 SWIG 会按锁文件下载并校验。依赖编译可能需要较多磁盘空间。

```powershell
./scripts/build.ps1 -OutputZip ./dist/kicad-routing-cli-10.0.8-win-x64.zip
./scripts/test-package.ps1 -ZipPath ./dist/kicad-routing-cli-10.0.8-win-x64.zip
```

源码和编译产物默认写入 `.work`，vcpkg 二进制缓存写入 `.cache/vcpkg`。切换锁定的源码提交后，可用 `-WorkRoot` 指定新的工作目录。
