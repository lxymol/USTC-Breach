# USTC 校园战境 — USTC Campus Combat

一款基于 **Godot 4.8-stable (Forward+ Vulkan 渲染 + 内置 Jolt Physics 物理引擎)** 打造的 **Windows 原生 3D 校园可破坏战术射击桌面软件**，以 1:1 真实地理尺度与实景考据复原 **中国科学技术大学东区（合肥市包河区金寨路96号）郭沫若广场核心区**。

> 早期浏览器原型已完整保留在 Git 标签 `v0.1-web-prototype` 中。

---

## 快速启动 / Quick Launch

### 方式 1：直接运行独立 Windows 可执行软件（推荐）
- 双击运行 **`build\USTC_Campus_Combat.exe`**（单文件便携式 64 位独立软件，无需浏览器、无需安装运行库）
- 或直接双击根目录一键启动器 **`Launch_USTC_Campus_Combat.bat`**（优先启动 `build\USTC_Campus_Combat.exe`，若不存在则自动回退到内置 Godot 4.8 引擎）

### 方式 2：通过命令行启动或重新打包
```powershell
# 使用 RTX / Vulkan Forward+ 渲染运行开发版
.\tools\godot\Godot_v4.8-stable_win64_console.exe --path . --rendering-driver vulkan --rendering-method forward_plus

# 一键导出独立 Windows x86_64 桌面可执行文件
.\tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" build/USTC_Campus_Combat.exe
```

---

## 键鼠操作说明 / Controls

| 功能 Action | 按键 Binding | 说明 Notes |
|---|---|---|
| 前后左右移动 Move | `W` `A` `S` `D` | 状态机移动、脚步声与平滑上台阶 |
| **疾跑 Sprint** | **`F`** | 高速冲刺（`9.4 m/s`）、视野拉宽与低持枪战术姿态（**绝不触发抓钩**） |
| **立体抓钩 Grapple Hook** | **`E`** | 46 米锁定建筑屋顶/立面，发光金属索牵引；空中按 `Space` 跃顶弹射 |
| **直线爆破技能 Skill State** | **`Q`** | 切换 **直线爆破发射器技能状态**（**不直接发射**）：激活后 **左键 `LMB`** 发射零下坠直线爆破弹，**右键 `RMB`** 精确瞄准并开启 3D 激光指示器（不取消技能状态）；再按 `Q`/`1`/`2`/滚轮切回主武器 |
| 开火 / 瞄准 Fire & ADS | `鼠标左键` / `鼠标右键` | 步枪/霰弹枪开火与机瞄；技能状态下同样支持左键发射与右键瞄准 |
| 跳跃 / 下蹲 / 换弹 | `Space` / `C` 或 `Ctrl` / `R` | 土狼时间跳跃、头顶检测下蹲、武器换弹动画 |
| 切换武器 Weapons | `1` / `2` / `滚轮` | `[1]` QBZ-191 突击步枪 / `[2]` M870 战术霰弹枪 |
| 第一 / 第三人称切换 | `V` | 1P 2-Bone IK 真实手臂武器视图 ↔ 3P 完整骨骼动画战术角色 |
| 战绩记分板 / 暂停菜单 | `Tab` / `Esc` | 记分板（含砖块砸杀统计）、画质档位、灵敏度与音量设置 |

---

## 核心特色与真实中科大东区地标 / Authentic USTC Landmarks & Features

- **1:1 真实中科大东区郭沫若广场核心区（基于 OpenStreetMap + 实景照片考据）**：
  - **第一教学楼（一教 201#）**：经典 1958 凹字形 4 层红砖平顶教学楼、南门四柱门廊、可进入 1F–4F 水磨石走廊与教室（含真实照片扫描课桌椅、黑板与楼梯直通屋顶）
  - **东区老图书馆 + 6F 东区图书馆新馆**：2023 翻新红砖白柱立面、标志性 15 扇 4F 半圆拱窗、金色「图 书 馆」题字、双雪松与背后 6 层红砖双塔新馆天际线
  - **水上报告厅（H2O Auditorium 203#）**：2018 现代改造悬挑暖棕格栅体量、混凝土柱廊、全高玻璃幕墙、亲水景观池与五横杆不锈钢护栏石桥
  - **郭沫若广场与校园风貌**：`4m×4m` 浅灰/酒红花岗岩拼花广场、郭沫若先生抱臂立像、倒影水池、六级半圆形国旗台（三面迎风飘扬旗帜）、**USTC 1958 东区咖啡馆**、**校风纪念碑（勤奋学习 红专并进）**、华罗庚/郭永怀/钱临照铜像、绿底校园路牌（天使路/勤奋路/红专路）以及远景 **樱花大道、眼镜湖、老北门、少年班学院、二教、西大门**
- **精细粒度双层结构破坏（Jolt Physics）**：
  - **`0.55m × 0.45m` 精细砖石子块网格（27,500+ 可破坏细块）**：步枪点射可逐块击穿小窥视孔，直线爆破弹炸出锯齿状有机弹坑，支撑结构断裂触发 BFS 悬空坍塌
  - **重型碎块坠落砸伤与倒木系统**：飞溅/塌落的 Jolt `RigidBody3D` 砖石碎块与被击倒的樱花树/法国梧桐/雪松树干均具真实动能，砸中玩家或 AI 敌人可触发高额砸伤甚至砸杀！
- **完整骨骼动画 3D 人物与智能 AI 战队**：全员采用真实 PBR 骨骼动画 3D 战术士兵（56 组动作融合与独立爆头判定），支持 FFA 混战 / TDM 阵营攻防、多楼层 A* 导航与抓钩飞楼战术。

---

## 开源许可与资产致谢 / Third-Party Credits

本项目使用 MIT / CC0 / CC-BY 开源引擎、代码与真实 3D / PBR 摄影资产（Godot 4.8、VoronoiShatter、CosmoTreeGen、Godot TPS Demo、Three.js Soldier、Inhabitants Arsenal、Poly Haven 1K Models & 2K HDRI、AmbientCG 1K PBR Texture Sets 等），完整版权与署名清单见 [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md)。
