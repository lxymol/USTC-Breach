# Campus Fight (`v4.5.2`)

A Windows & macOS cross-platform destructible 3D tactical FPS built with **Godot 4.8-stable (Forward+ D3D12 / Apple Metal + Jolt Physics + Epic Online Services)** — **支持 Windows 与 macOS 原生跨平台联机（全球联机 & 局域网联机互通）**。

---

## 下载与自动更新（模块化分包 · 解压即玩 · 后续增量自动更新）

### 1. 下载便携安装包（Windows x64 / macOS 通用版 Apple Silicon + Intel）
- **Windows（国内校园网高速镜像直链）**：
  https://gh-proxy.com/https://github.com/lxymol/USTC-Breach/releases/download/v4.5.2/CampusFight_Win64.zip
- **macOS 通用版 M1/M2/M3/M4 & Intel（国内校园网高速镜像直链）**：
  https://gh-proxy.com/https://github.com/lxymol/USTC-Breach/releases/download/v4.5.2/CampusFight_macOS.zip
- **GitHub Release 全部版本页面**：
  https://github.com/lxymol/USTC-Breach/releases/latest

> **Windows 首次运行提示**：
> 1. 请先右键 ZIP 选择 **「全部解压缩」** 到独立文件夹，**切勿在压缩包预览窗口内直接双击 exe**。
> 2. 双击 **`CampusFight\CampusFight.exe`** 即可运行。若弹出蓝色「Windows 已保护你的电脑」，点击 **「更多信息」→「仍要运行」** 即可（也可先运行目录内 `Fix_Multiplayer_Firewall.bat` 一键解除下载标记并放行防火墙）。
>
> **macOS 首次运行提示（支持 M 系列芯片与 Intel Mac）**：
> 1. 双击解压 `CampusFight_macOS.zip`，得到 `CampusFight.app` 与 `Fix_macOS_Launch.command`。
> 2. 由于独立开源游戏未购商业 Apple Developer 签名，首次打开请**双击运行 `Fix_macOS_Launch.command`**（或在终端执行 `xattr -dr com.apple.quarantine CampusFight.app`）一键解除系统隔离并启动；之后直接双击 `CampusFight.app`（或拖入「应用程序」文件夹）即可游玩。
> 3. 若首次进入全球联机时 macOS 弹出「钥匙串访问」提示，点击 **「始终允许」** 即可保存匿名联机 ID。

### 2. 模块化多文件结构（为后续高画质与地图拓展留足空间）
```text
CampusFight/
├── CampusFight.exe                 # 游戏主程序
├── CampusFight.pck                 # 核心逻辑、界面与着色器 (~2 MB)
├── packs/
│   ├── 01_campus_buildings.pck     # 校园建筑模型包
│   ├── 02_campus_environment.pck   # 外围场景与街景包
│   ├── 03_campus_props.pck         # 植被与互动组件包
│   ├── 04_textures_sky.pck         # PBR 材质与天空光照包
│   └── 05_characters_weapons.pck   # 角色与武器模型包
├── EOSSDK-Win64-Shipping.dll       # 全球联机运行库
├── libeosg.windows.template_release.x86_64.dll
├── xaudio2_9redist.dll
└── Fix_Multiplayer_Firewall.bat
```
- 游戏启动时自动挂载 `packs/` 下的全部资源包，并静默检查更新（内置国内 `gh-proxy.com` 镜像与 SHA-256 校验）。
- 后续玩法、界面、技能与平衡更新只需自动下载极小的增量 `.pck` 补丁，无需重下整包。

---

## 联机模式（Windows ↔ macOS 跨平台互通 · 全球联机 & 局域网联机）

- **全球联机（默认）**：内置免账号、免配置全球中继，跨校跨城市直接连通。
  1. 房主点击 **「创建房间」** → 选择 **「全球联机」** → 创建后点击 **「复制房间号」** 发给好友；
  2. 好友点击 **「加入房间」** → 粘贴房间号 → 点击 **「加入房间」** 即可进入。
- **局域网联机**：同一路由器或热点下可自动搜索房间，或复制房间号直接加入。

---

## 操作按键 / Controls

| 功能 | 默认按键 | 说明 |
|---|---|---|
| 移动 / 疾跑 / 下蹲 | `W A S D` / `Shift` / `C` 或 `Ctrl` | 全部按键可在设置或 `Esc` 菜单自定义 |
| **战术抓钩（通用机动）** | **`E`** | 46m 钢索抓钩，支持先跳后抓、屋顶惯性跃顶；飞行中按 `Space` 可主动脱钩 |
| **奥术爆破** | **`Q`** | 按 `Q` 切换双手聚能手势（光球悬浮双掌中央），**左键**发射直线爆破法球，释放后自动切回枪械 |
| **构筑墙体** | **`F`** | 按 `F` 预览（每次默认竖直），**右键**在 **竖直 / 水平** 间切换，**左键**放置后自动切回枪械 |
| 射击 / 瞄准 / 换弹 | `左键` / `右键` / `R` | `[1]` QBZ-191 战术步枪（30 发弹匣） / `[2]` CS/LR4 战术狙击枪（5 发弹匣），全武器无限备弹、支持换弹 |
| 跳跃 / 立即复活 | `Space` | 零坠落伤害、脱战 5 秒自动回血 |
| 视角切换 / 战绩 / 暂停 | `V` / `Tab` / `Esc` | 1P/3P 视角切换、实时战绩与呼号修改 |

---

## 开源许可与资产致谢

完整版权与第三方开源资产署名清单见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
