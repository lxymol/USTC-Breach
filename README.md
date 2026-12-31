# 科大战境 // USTC: BREACH (`v4.1.0`)

一款基于 **Godot 4.8-stable（Forward+ Direct3D 12 渲染 + 内置 Jolt Physics 物理引擎）** 打造的 **Windows 64 位原生 3D 校园可破坏战术射击游戏**，以真实地理尺度复原 **中国科学技术大学东区（合肥市包河区金寨路 96 号）夏季实景核心战区**：**老北门 — 眼镜湖/一鉴亭 — 第一教学楼 / 少年班学院 / 水上报告厅 / 东区老图书馆 & 郭沫若广场 / 1958 咖啡馆 — 中直路 3D `I ❤ 科大` — 东区西大门**，全立面、楼板、承重柱、街景微件与乔木皆具真实 Jolt 物理破坏与定向倒塌效果。

> 早期浏览器原型已归档在 Git 标签 `v0.1-web-prototype`。

---

## 玩家一键下载与自动增量更新（无需反复下载 500 MB！）

### 1. 首次下载（单文件便携版，解压都不用，双击即玩）
- **GitHub 官方 Release 直链**：
  https://github.com/lxymol/USTC-Breach/releases/latest/download/USTC_Campus_Combat.exe
- **中国高校校园网高速镜像下载（国内无代理直连实测 `686ms HTTP 200`）**：
  https://gh-proxy.com/https://github.com/lxymol/USTC-Breach/releases/download/v4.1.0/USTC_Campus_Combat.exe
- **Release 页面（查看所有版本与更新说明）**：
  https://github.com/lxymol/USTC-Breach/releases/latest

> 只需下载这**一个** `USTC_Campus_Combat.exe`（Windows 10/11 x64，内嵌完整资源，无需任何运行库）。

### 2. 后续自动增量更新（几十 KB ~ 几 MB，不再重下大包）
- 玩家启动游戏时会自动静默检测 GitHub 最新版本（内置 **国内校园网 `gh-proxy.com` 自动加速镜像 + SHA-256 严格校验**）。
- 发现新版本后，主界面右上角直接显示 **「一键更新 (xxx KB)」**，点击即可下载极小差量 `.pck` 补丁并自动重启生效，确保所有玩家随时处于同一版本无缝联机。

---

## 多人联机指南（零服务器成本 · 高校校园网优化）

游戏采用去中心化 **房主模式（Listen-Server）**，支持红蓝对抗 TDM / 单人混战 FFA 与 AI 补位，所有破坏/倒塌/构筑墙体均以极小种子 RPC 同步并支持中途加入自动回放废墟。

1. **零配置一键房间码（推荐：`USTC2-` 443 信令 + 教育网 IPv6 双向打洞）**：
   - 房主进入 **「创建房间」** → 点击 **「创建房间」** → 点击 **「复制房间码」** 发给队友；
   - 队友进入 **「加入房间」** → 粘贴房间码 → 点击 **「连接房间」**。
   - 内置 **443 端口 `ntfy.sh` 信令 + 校园网 IPv6 双向同步 UDP 打洞 + STUN IPv4 打洞 + 局域网直连**，双方同时向外发包，自动穿透高校状态防火墙与同寝室 Wi-Fi 隔离（适用于拥有 CERNET2 教育网原生 IPv6 的国内高校及同局域网/热点）。
2. **全国任意校园网 100% 必通通道（`USTC3-` 443 端口 WSS 云中继）**：
   - 若遇到**纯 IPv4 对称型 CGNAT** 或**完全封禁 UDP** 的严苛校园网，游戏已原生内置纯 **443 端口加密 WebSocket（`WssRelayMultiplayerPeer`）** 联机层（零 UDP、穿透一切校园网防火墙，约 `8 KB/s/人`）。
   - 房主可在大厅切换 **「443 云中继 (校园网防屏蔽)」** 生成 `USTC3-...` 房间码；部署方式见 [tools/relay_worker/README.md](tools/relay_worker/README.md)（配置进 `data/network_config.json` 后可通过几十 KB 增量补丁自动推给所有玩家，无需玩家做任何设置）。
3. **本机单机双开联机自测**：运行根目录 `Launch_Dual_Test.bat` 即可在一台电脑上双窗自动建房并加入。

---

## 键鼠操作说明 / Controls

| 功能 | 默认按键 | 说明 |
|---|---|---|
| 移动 / 疾跑 / 下蹲 | `W A S D` / `Shift` / `C` 或 `Ctrl` | 所有键位均可在设置 / `Esc` 暂停菜单自助改键并自动保存 |
| **立体抓钩（通用能力）** | **`E`** | 46m 锁定校园建筑与屋顶，发射即刻冷却，支持先跳后抓钩、屋顶惯性跃顶与防卡死保护；飞行中按 `Space` 可主动脱钩借力飞跃 |
| **奥术爆破技能** | **`Q`** | 切换纯手部施法状态：**左键** 发射直线无下坠奥术球（`4.4m` 精准爆破破墙/断柱/弹坑），**右键** 聚能聚焦瞄准；再按 `Q`/`1`/`2` 切回枪械 |
| **构筑物理墙体技能** | **`F`** | 切换高透明全息预览状态（不挡视线）：视角快速自动切换 **竖直墙 / 水平地板 / 水平天花板**（`±36°` 分界），**右键** 切近/远距，**左键** 地面或空中即时生成可破坏、可站立、可挡子弹的实体建筑墙体（无单人 3 墙数量限制） |
| 枪械开火 / 高倍开镜 / 换弹 | `左键` / `右键` / `R` | `[1]` QBZ-191 突击步枪（`40°` 高倍开放式弧形反射镜） / `[2]` M870 战术霰弹枪（`48°` 开镜） |
| 跳跃 / 阵亡立即复活 | `Space` | 零坠落伤害、脱战 5 秒自动回血（`12 HP/s`）；阵亡后按 `Space` 立即复活 |
| 第一 / 第三人称切换 | `V` | 1P 2-Bone IK 手臂视图 ↔ 3P 完整骨骼战术角色 |
| 战绩板 / 暂停改键 | `Tab` / `Esc` | 实时比分、小地图区分人类玩家与 AI 干员、支持随时自定义干员呼号 |

---

## 开发者构建与发版

```powershell
# 本地启动开发版（Forward+ D3D12）
.\tools\godot\Godot_v4.8-stable_win64_console.exe --path .

# 导出单文件独立 Release .exe
.\tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" build/USTC_Campus_Combat.exe

# 提交代码并推送版本标签（自动触发 GitHub Actions 构建完整包 + 极小差量 .pck 补丁并发布 Release）
.\tools\publish_github.ps1 -Tag "v4.1.0"
```

---

## 开源许可与资产致谢

完整版权与第三方开源资产署名清单见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
