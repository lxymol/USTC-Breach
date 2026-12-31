# 《科大战境 // USTC: BREACH》GitHub 发布与玩家增量更新指南

> **Release & Delta Update Guide (Godot 4.8-stable)**

---

## 1. 整体架构 / Architecture Overview

本项目采用 **单文件底座 + 极小增量 `.pck` 补丁** 的零服务器成本发布体系（全部托管在 GitHub Releases）：

1. **完整底座客户端 (`USTC_Campus_Combat.exe`)**：内嵌完整 PCK 资源（约 `475 MB`），新玩家首次下载即可双击即玩。
2. **基准资源包 (`USTC_Base.pck`)**：随每个需要完整包的版本一起上传到 GitHub Release，供后续版本通过 Godot 4.8 原生 `--export-patch` 生成极小增量补丁。
3. **增量补丁 (`patch_<ver>.pck`)** 与 **更新清单 (`update_manifest.json`)**：
   - 仅包含相较基准版本变更的场景、GDScript 脚本、UI、贴图等资源（通常仅数百 KB ~ 数 MB）。
   - `tools/build_delta.py` 会自动比对 `project.godot` 与所有 `[autoload]` 单例脚本相对于基准 Tag 的 git 差异：一旦核心启动项或 `project.godot` 发生变化，自动标记 `"autoload_changed": true` 与 `"requires_full_exe": true`，引导玩家下载最新完整 `.exe`。
4. **客户端热加载生命周期 (`boot.tscn` + `UpdaterManager`)**：
   - `scenes/boot.tscn`（`scripts/boot/boot_loader.gd`）作为工程启动入口，在加载 `main.tscn` 前先清理 `user://updates/` 中已失效的旧版 `patch_*.pck`（避免 Windows 文件句柄占用导致无法删除），随后用 `HashingContext(HASH_SHA256)` 校验 `active_patch.json` 指定的当前补丁并挂载 `ProjectSettings.load_resource_pack(..., true)`，最后无感切换至 `res://scenes/main.tscn`。
   - `UpdaterManager`（`scripts/core/updater_manager.gd`）挂载在 `main.gd` 下（**故意不注册为 `[autoload]`**，以便后续版本可通过增量 `.pck` 直接更新 `UpdaterManager` 自身及所有游戏逻辑）。

---

## 2. 首次发布到 GitHub / First-Time GitHub Setup & Push

### 2.1 登录 GitHub CLI（推荐）
在仓库根目录 `e:\ustcgame` 打开 PowerShell：

```powershell
gh auth login -h github.com -p https -w
```

### 2.2 一键建仓、推送代码并触发首次 Release 构建

```powershell
# 确认本地修改已提交
git status

# 创建公开仓库、推送 master，并打上 v4.0.0 标签触发 GitHub Actions 自动打包
.\tools\publish_github.ps1 -RepoName "USTC-Breach" -Visibility public -Tag "v4.0.0"
```

如果暂不使用 `gh`，也可在 GitHub 网页端建好空仓库后指定 `-RemoteUrl`：

```powershell
.\tools\publish_github.ps1 -RemoteUrl "https://github.com/<你的用户名>/USTC-Breach.git" -Tag "v4.0.0"
```

推送 `v*.*.*` 标签后，`.github/workflows/release.yml` 会在 `windows-latest` 上自动执行：
1. 下载 Godot `4.8-stable` Win64 控制台版及官方导出模板；
2. 执行 `--headless --import` 与全量 `scripts/**/*.gd --check-only` 静态门禁；
3. 导出 `USTC_Campus_Combat.exe`、`USTC_Base.pck`、增量 `patch_<ver>.pck` 与 `update_manifest.json`；
4. 自动创建 GitHub Release 并上传所有产物。

> **重要提示**：如果修改了仓库名，请同步更新 `scripts/core/updater_manager.gd` 中的 `DEFAULT_MANIFEST_URL`（或通过 `user://updater.cfg` 覆盖），使其指向你自己的 `https://github.com/<owner>/<repo>/releases/latest/download/update_manifest.json`。

---

## 3. 发布增量更新版本 / Releasing Incremental Updates

### 方式 A：通过 Git Tag 触发 GitHub Actions 全自动构建（推荐）
1. 在根目录 **`version.json`** 中递增 `version` 与 `version_code`（例如 `"4.0.1"` / `40001`；`export_presets.cfg` 仅在发布完整 `.exe` 底座时同步更新）。
   > **注意**：增量补丁请勿修改 `scripts/core/game_config.gd` 等 `[autoload]` 脚本或 `project.godot`，否则 `tools/build_delta.py` 会自动判定为 `autoload_changed: true` 与 `requires_full_exe: true`，引导玩家下载完整 `.exe`。
2. 提交变更并推送带 `v` 前缀的语义化标签：
   ```powershell
   git add -A
   git commit -m "release: v4.0.1"
   git push origin master
   git tag -a v4.0.1 -m "Release v4.0.1"
   git push origin v4.0.1
   ```
3. CI 会自动回溯最近一次完整底座 Release 下载 `USTC_Base.pck`，生成累积增量 `patch_4.0.1.pck` 与 `update_manifest.json`（若检测到 `[autoload]` 或 `project.godot` 变动，则自动设为 `requires_full_exe: true`）。

### 方式 B：本机离线打包增量补丁 (`tools/build_delta.py`)

```powershell
# 1) 导出基准 .pck（仅首次或底座变动时）
python tools/build_delta.py --version 4.0.0 --out-dir build --export-full-exe --export-base-only

# 2) 基于基准 .pck 生成后续增量 patch_4.0.1.pck 与 update_manifest.json
python tools/build_delta.py `
  --version 4.0.1 `
  --from-base build/USTC_Base.pck `
  --base-ref v4.0.0 `
  --out-dir build `
  --release-base-url "https://github.com/<owner>/<repo>/releases/download/v4.0.1"

# 3) 本地自检合成增量包体积 (< 20 MB) 与清单生成
python tools/build_delta.py --synthetic-delta-test --version 4.0.1 --out-dir "$env:TEMP\ustc_delta_qa"
```

---

## 4. 玩家下载与自动增量更新说明 / Player Download & Delta Update

1. **首次游玩**：从 GitHub Releases 下载 **`USTC_Campus_Combat.exe`**（以及可选的 `Fix_Multiplayer_Firewall.bat`），双击即可运行，无需安装额外依赖。
2. **版本更新**：
   - 在游戏主界面点击 **检查更新**（或由 `UpdaterManager` 请求 `update_manifest.json`）。
   - 若远端 `version_code > 当前 version_code` 且 `requires_full_exe == false`：游戏将自动下载极小的 `patch_<ver>.pck` 到 `%APPDATA%\Godot\app_userdata\<游戏名>\updates\patch_<ver>.pck.tmp`，完成 **SHA-256 完整性校验** 后原子落盘并写入 `active_patch.json`。
   - 点击 **立即重启应用更新** 后，`boot.tscn` 会在进入主场景前自动清理旧版本补丁并挂载新补丁。
   - 若遇重大底层升级（`requires_full_exe == true`），界面会提示前往 Release 页面下载新版完整 `USTC_Campus_Combat.exe`。
3. **自定义更新源（局域网/本地测试）**：
   - 通过命令行参数指定测试清单地址：`USTC_Campus_Combat.exe --manifest-url http://127.0.0.1:8080/update_manifest.json`
   - 或在 `user://updater.cfg` 中配置：
     ```ini
     [updater]
     manifest_url="http://127.0.0.1:8080/update_manifest.json"
     ```
