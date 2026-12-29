# USTC 校园战境 | USTC Campus Combat

一款基于 **Three.js + Rapier3D (WASM) + TypeScript + Vite** 打造的 **1:1 真实人体比例（1 unit = 1 m）** 3D 校园战术破坏射击网页游戏，场景取材自 **中国科学技术大学东区（USTC East Campus）**，融合 *THE FINALS* 级建筑结构坍塌破坏与 *Apex / Titanfall* 立体抓钩机动体验。

A realistic 1:1 human-scale 3D campus combat FPS/TPS web game set in a compact, richly detailed slice of **USTC East Campus (中国科学技术大学东区)**, combining structural building demolition, kinetic falling-debris physics, and high-mobility rooftop grappling hook combat.

---

## 核心特色 · Key Features

- **1:1 真实尺度中科大东区微缩战境（USTC East Campus Arena）**
  - **第一教学楼（3 层可完全进入）**：红砖外立面、暖灰预制楼板、南门廊与「第一教学楼」铭牌、1F 大厅「红专并进 · 理实交融」校训照壁、贯通 1F→2F→3F→天台的平滑双跑楼梯、带物理公式黑板（薛定谔方程 & 麦克斯韦方程组）与可破坏课桌椅的 101–302 教室，以及可登顶激战的天台。
  - **物理实验楼（2 层可完全进入）**：现代混凝土 + 科大蓝（`#004A99`）立面、大面积可击碎玻璃幕墙、正对郭沫若广场的 2F 外挑阳台狙击点、光学实验台与机柜、平滑室内楼梯及天台。
  - **郭沫若广场 & 樱花大道**：花岗岩铺装广场、中央雕塑纪念碑、14 棵可砍断/炸倒的樱花树与法桐/银杏、东区校门（「中国科学技术大学」）、共享单车棚与东侧脚手架。
- **结构级建筑破坏 & 坠落碎块物理砸伤（Structural Destruction & Kinetic Debris）**
  - 630+ 可破坏建筑构件（承重柱、砖墙、玻璃窗、楼板、屋顶女儿墙、课桌、树干等），支持分级裂纹贴图（Stage 1/2）与承重连锁坍塌。
  - 破坏后生成不规则多面体 3D 碎块并接入 Rapier3D 刚体模拟；重型坠落砖石/楼板/倾倒树木（`speed > 2.8 m/s`, `mass >= 18 kg`）会真实砸伤并击飞玩家与 AI，同时将击杀归属给触发坍塌的攻击者。
- **双武器、立体抓钩与爆破炸弹（Combat, Grapple & Demolition Bomb）**
  - **QBZ-191 战术步枪** & **M870 破门霰弹枪**：3D 第一人称武器模型（含全息红点/机瞄 FOV 缩放、后坐力、换弹动画），支持 **1.85× 爆头判定**与随时切换 **FPS / TPS 视角**（`V`）。
  - **立体抓钩（`E` / `F`）**：42m 建筑锁定、3D 金属抓爪与发光钢缆，支持空中摆荡与 `Space` 跃顶弹射，一步飞上第一教学楼 / 物理实验楼天台。
  - **爆破炸弹（`Q` / `G`）**：2 发充能，沿准星**直线发射**（无重力下坠），支持直接撞击起爆或**空中二次按 `Q` 遥控空爆**，瞬间炸穿楼体墙面与楼板。
- **多层立体战术 AI 小队（Multi-Story Tactical AI Bots）**
  - 基于 108 个全连通多层导航节点的 A* 寻路，AI 支持上下楼梯、抓钩登顶天台、直线发射爆破炸弹炸毁掩体、按难度（Normal / Tactical / Elite）调整瞄准与战术行为。
- **全程序化 PBR 材质、粒子特效与 3D 空间音效**
  - 零外部资源依赖：Canvas2D 程序化漫反射/凹凸贴图、对象池化 InstancedMesh 爆炸火球/浓烟/冲击波/碎玻璃/樱花花瓣粒子、纯 Web Audio API 空间音频合成与战术雷达 HUD。

---

## 游戏模式 · Game Modes

- **单人混战（FFA）**：玩家与 3 / 5 / 7 名 AI 自由混战，率先达到目标击杀（15 / 25）或时间结束最高分获胜。
- **小队攻防（TDM）**：蓝队（北侧第一教学楼）vs 红队（南侧物理实验楼）团队协作对抗，含友伤保护与阵营比分统计。

---

## 操作指南 · Controls

| 按键 / Key | 功能 / Action |
| --- | --- |
| `W A S D` | 移动 / Move |
| `Shift` | 冲刺 / Sprint |
| `Space` | 跳跃 / 抓钩途中按 `Space` 跃顶弹射（Jump / Grapple Slingshot Vault） |
| `C` / `Ctrl` | 蹲伏 / Crouch |
| `Mouse Left (LMB)` | 开火 / Fire |
| `Mouse Right (RMB)` | 机械/全息瞄准 / Aim Down Sights (ADS) |
| `1` / `2` / 滚轮 | 切换步枪与霰弹枪 / Switch Rifle & Shotgun |
| `R` | 换弹 / Reload |
| `E` / `F` | 发射/断开抓钩 / Fire or Release Grappling Hook |
| `Q` / `G` | 直线发射爆破炸弹（飞行中再按一次遥控空爆） / Straight-line Launch Demolition Bomb (press again mid-air to air-burst) |
| `V` | 切换第一人称 / 第三人称视角 / Toggle FPS / TPS Camera |
| `Tab` | 按住查看实时战绩榜 / Hold for Scoreboard |
| `Esc` | 暂停菜单（灵敏度、音量、重开）/ Pause Menu |

---

## 项目架构 · Architecture

```text
src/
├── core/       # 渲染引擎 Engine、Rapier3D 物理封装 PhysicsWorld、程序化纹理 TextureFactory、事件总线 EventBus、常量与接口契约
├── world/      # 中科大东区场景 CampusBuilder、第一教学楼、物理实验楼、结构破坏系统 DestructionSystem、可倒树木 TreeSystem、多层导航 NavData
├── player/     # 1:1 玩家控制器 PlayerController、双武器 WeaponSystem、抓钩 GrappleSystem、可扩展技能 SkillSystem
├── ai/         # 多层 A* 导航 BotNav、1.75m 战术人形模型 BotMesh、6 状态战术 AI BotAgent 与编队管理 BotManager
├── effects/    # 池化粒子 VFXSystem、纯 Web Audio 空间音效 AudioSystem、雷达与界面 HUD
├── Game.ts     # 全局对局调度、固定时间步长循环与 window.__USTC_GAME__ 调试句柄
└── main.ts     # 入口挂载与加载引导
tests/          # Vitest 物理/破坏/战斗集成测试 & Playwright/Edge 实机 WebGL 自动化验收脚本
```

---

## 本地运行与测试 · Getting Started

需要 **Node.js 20+** 与支持 WebGL2 的现代浏览器（Chrome / Edge / Firefox）。

```bash
# 1. 安装依赖 / Install dependencies
npm install

# 2. 启动开发服务器 / Start Vite dev server
npm run dev

# 3. 类型检查与生产构建 / Typecheck & production build
npx tsc --noEmit
npm run build

# 4. 运行自动化单元测试 / Run Vitest test suites
npm test
```
