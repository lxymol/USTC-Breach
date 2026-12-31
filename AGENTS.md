---
description: Core architecture, Release-stability invariants, locked gameplay/UI/art specifications, and multiplayer design for USTC Campus Combat (Godot 4.8 Forward+ D3D12 / Jolt Physics).
---

# USTC 校园战境 — Project Architecture & Engineering Rules

> **Baseline Commit**: `ba378aa` (Release `.exe`: `build/USTC_Campus_Combat.exe`, ~475 MB, `embed_pck=true`).
> **Engine & Hardware**: Portable **Godot 4.8-stable Win64** (`tools/godot/Godot_v4.8-stable_win64*.exe`), Forward+ **Direct3D 12** + built-in **Jolt Physics**, targeting Windows 11 x64 (`RTX 5060 Laptop GPU` baseline, `100+ FPS` solo / `65–70 FPS` dual-instance).

---

## 1. Core Architecture Map

### Autoload Singletons (`project.godot`)
1. `GameEvents` (`scripts/core/game_events.gd`): Global decoupled event bus (combat, destruction, grapple, skill, HUD, audio, network status).
2. `GameConfig` (`scripts/core/game_config.gd`): Collision layers (`LAYER_WORLD`, `LAYER_DESTRUCTIBLE`, `LAYER_DEBRIS`, `LAYER_PLAYER`, `LAYER_BOT`, `LAYER_BOT_HEAD`), weapon/skill/grapple tuning, `SKILL_LOADOUT_CATALOG` (extensible multi-skill dock), match settings.
3. `AssetLibrary` (`scripts/core/asset_library.gd`): Lazy PBR material cache (`Grass004`, `Bark014`, `Bricks059/075A`, `Asphalt031`, `PavingStones138`), summer botanical shader materials (`get_summer_foliage_material`), multi-tier summer 3D tree/shrub mesh builders (`get_summer_tree_mesh`, `get_summer_shrub_mesh`), and USTC manifest loaders.
4. `InputBindings` (`scripts/core/input_bindings.gd`): Runtime rebindable keybindings persisted to `user://keybindings.cfg`.
5. `NetworkManager` (`scripts/net/network_manager.gd`): Decentralized **Listen-Server** ENet dual-stack (`*` wildcard IPv4+IPv6, UDP `7777`), per-interface multi-NIC UDP `7778` LAN beacon + IPv4 multicast `239.255.77.78` + active client probe `UDP 7779`, compact `USTC-...` Room Codes (binary IPv4+IPv6+port) with **Happy Eyeballs** 3.2s IPv6/IPv4 auto-fallback, and Host `_destruction_log` (cap 4096) for silent late-join replay.

### Runtime Subsystems (Mounted by `scripts/main.gd`)
- **Orchestrator (`scripts/main.gd`)**: Match lifecycle (Offline / Host / Client), rotating panoramic USTC menu camera, CLI flags (`--windowed`, `--win-rect x,y,w,h`, `--mute`, `--nick`, `--port`, `--auto-host`, `--auto-join`, `--auto-start`), Host-authoritative damage/debris-crush/kill/respawn/score/5s-regen arbitration, `20 Hz` compact bot snapshot broadcast, and `RemotePlayer` lifecycle.
- **World & Destruction (`scripts/world/*`)**:
  - `campus_world.gd` + `campus_nav.gd` (`173` connected corridor nav nodes + Old North Gate / West Gate assault spawns).
  - **4 Enterable, Fine-Destructible, Directionally Collapsible Hero Buildings** (`147,846` `0.42m×0.34m` GPU-instanced blocks, `12` collapsible wings, `0/37` stair obstructions):
    - `ustc_first_teaching.gd` (第一教学楼 201#), `ustc_sgy_building.gd` (少年班学院 204#), `ustc_h2o_auditorium.gd` (水上报告厅), `ustc_library_complex.gd` (东区老图书馆).
  - `ustc_plaza_and_campus.gd`: Guo Moruo Square, enterable/collapsible USTC 1958 Café, Old North Gate (老北门 + cascading summer wisteria), Glasses Lake & Yijian Pavilion (眼镜湖 + cupped lotuses + animated water), West Gate (东区西大门 + sculpted 3D `I ❤ 科大`), 14 corridor/sightline buildings, tight L-shaped corridor airwalls, `32`-tri 360° panoramic summer USTC skyline billboard ring (`R=325m`), and `213` blastable campus micro-props.
  - `destruction_system.gd`: 2-tier Jolt destruction (lazy intact box + debounced greedy 2D strip colliders; deterministic `_active_rng` seeded explosions/chips/collapses; dynamic launchable props; strict debris caps `56/36`; **own-velocity-only** kinetic crush damage with permanent ground disarm).
  - `destructible_ground.gd`: 5-surface linear PBR ground + 3D carvable blast craters (`Grass004` manicured lawns).
  - `tree_manager.gd`: `616` summer corridor & perimeter trees (`platanus`, `camphor`, `cedar`, `cherry_summer`, `willow`; `94` destructible toppling Jolt trees) + Glasses Lake lotuses.
- **Player & Combat (`scripts/player/*`)**:
  - `player_controller.gd`: 1P/3P (`V`) rigged `Soldier.glb` + 2-Bone IK FPS arms, zero fall damage, `Space` instant respawn, **5s out-of-combat auto health regen (`12 HP/s`)**, post-grapple inertia preservation & roof-parapet auto-mantle, `30 Hz` MP state sync.
  - `grapple_controller.gd`: `E`-only braided steel cable + 3-prong piton, cooldown (`1.6s`) starts on fire, rooftop-aware arrival inertia (`2.05m` detach, clears all 7 hero roofs), 3-layer curb anti-snag.
  - `weapon_manager.gd`: Assault rifle & semi-auto shotgun with sleek curved-arch open reflex sights (zero blocked ADS triangles).
  - `skill_manager.gd` & `straight_bomb_projectile.gd`: `Q` toggles pure-hands Arcane Magic state (`RMB` focus aim, `LMB` zero-drop `40 m/s` straight-line orb, `3.8m` surgical blast, seeded MP sync, cosmetic remote orbs).
  - `remote_player.gd`: Rigged `Soldier.glb` human peers with synced animations, weapon swap, muzzle flash, 3P magic aura, 3D grapple cable, and `LAYER_BOT`/`LAYER_BOT_HEAD` hitboxes.
- **AI (`scripts/ai/*`)**: `bot_manager.gd`, `bot_agent.gd`, `bot_nav.gd`, `bot_rig.gd` — Host/Offline runs full AI; MP Client runs lightweight snapshot-interpolated proxy rigs forwarding hits via `NetworkManager.request_damage`.
- **UI & Effects (`scripts/ui/*`, `scripts/effects/*`)**:
  - `aaa_ui_kit.gd`, `game_hud.gd`, `lobby_panel.gd`, `keybind_panel.gd`, `minimap_control.gd`: Chamfered obsidian + brushed-gold AAA UI with sculpted `assets/ui/ustc_emblem.png` crest, PvZ:GW extensible multi-skill dock (`3+` slots), `WingedScoreboard`, 16-slot zero-alloc floating damage pool, readable IPv4/IPv6 + Room Code Lobby.
  - `atmosphere_controller.gd`, `vfx_manager.gd` (pre-warmed zero-alloc pools), `audio_manager.gd` (procedural PCM spatial SFX).

---

## 2. Hard-Won Stability & Architecture Redlines (NEVER Violate)

1. **Release-Build `0xC0000005` (`Object::is_class`) Crash Guard**:
   - Godot 4.8 Release templates (`DEBUG_ENABLED` OFF) segfault on freed `Object*` in `x is Class` or typed dict assignments.
   - **ALWAYS** validate `is_instance_valid(x)` FIRST on a `Variant` before any `is` / `as` check.
   - **NEVER** pass raw `Node`/`Object` references across RPCs, typed signals, or `call_deferred` — pass primitives, `String`, `Vector3`, `Dictionary`, or `int` `get_instance_id()` resolved via `instance_from_id()`.
   - **ALWAYS** defer Jolt physics/node mutations out of `body_entered` via `call_deferred`.
2. **Windows Renderer Lock (`d3d12`)**:
   - Keep `rendering/rendering_device/driver.windows="d3d12"` in `project.godot`. **NEVER** add `--rendering-driver vulkan` to Windows launchers (causes `nvoglv64.dll` 591.91 stack overflow `0xC00000FD` on NVIDIA Optimus).
3. **Standalone Embedded `.exe` Export**:
   - Keep `binary_format/embed_pck=true` and `include_filter="*.json"` in `export_presets.cfg` so `USTC_Campus_Combat.exe` stays 100% single-file send-and-play (always verify from an isolated `%TEMP%` CWD).
4. **Zero-Error / Zero-Leak Discipline**:
   - Guard every custom `_draw()` polygon (`abs(area) > 0.5`, bar width `>= 1.5px`) so `stderr = 0 B` (no `Invalid polygon data, triangulation failed`).
   - Keep VFX/damage-number pools allocation-free and verify `OBJECT_ORPHAN_NODE_COUNT == 0`.
5. **Multiplayer Authority & Bandwidth**:
   - **Listen-Server (Decentralized)**: Whoever clicks「创建联机房间」hosts that room; never hardcode a fixed server IP.
   - **NEVER replicate dynamic `RigidBody3D` debris** over ENet — broadcast tiny seeded destruction RPCs (`chip`, `explosion`, `wing_collapse`, `tree_fell`) logged in Host `_destruction_log` for silent late-join replay.
   - Note: USTC campus Wi-Fi (`eduroam` / `ustcnet`, `100.64.0.0/10`) blocks L2 UDP broadcast (`7778`), so preserve `USTC-...` Room Codes, visible IPv4/IPv6 in Host Lobby, Happy Eyeballs IPv6/IPv4 fallback, and `Fix_Multiplayer_Firewall.bat`.
   - When adding `GameEvents.actor_killed` / score hooks in MP, guard against double-emitting on Host local-player death.
   - When clearing grapple mantle state (`_parapet_mantle_dir`), always reset on landing, new grapple, and teleport/respawn.

---

## 3. Locked User Gameplay, Visual & Map Preferences

- **Controls**: `Shift` Sprint default; `E`-only grapple (CD starts on fire, strong rooftop end inertia + auto parapet mantle); `Q` toggles pure-hands Arcane Magic (`RMB` focus aim, `LMB` straight-line orb, `3.8m` blast — NO bazooka); `Space` instant respawn on death; **zero fall damage**; self-service Keybind Panel; **5s out-of-combat auto health regen (`12 HP/s`)**.
- **Physics Realism**: Debris/tree crush damage triggers ONLY on the object's **own velocity** toward the victim (`>= 5.8 m/s` / `>= 4.6 m/s` directional) during the active post-blast/fall window and **permanently disarms after landing** (running into settled rubble deals `0 HP`). Campus micro-props (road signs, signposts, bulletin boards, lamps, benches, bollards, bins, bikes, café parasols) blast flying as spinning `RigidBody3D`s.
- **Focused High-Detail Summer Corridor**: Concentrate detail & memory on **老北门 — 眼镜湖/一鉴亭 — 4 Large Hero Buildings (第一教学楼, 少年班学院, 水上报告厅, 东区老图书馆) & 郭沫若广场/1958 咖啡馆 — 中直路/3D I❤科大 — 东区西大门**. Keep far outer areas behind tight L-corridor airwalls + lightweight 360° summer skyline billboard ring. Keep authentic **July/August summer USTC foliage** (`assets/textures/summer_ustc/*` + `summer_foliage.gdshader` + manicured `Grass004` lawns — NO spiky stubble or cartoon trees).
- **UI & Homepage**: Keep the **sweeping aerial rotating USTC campus panorama** behind the **AAA chamfered obsidian-gold UI** (`ustc_emblem.png`, zero `|` vertical pipes, zero SaaS/AI dashboard forms, NO foreground 3D soldier stage on homepage), plus the PvZ:GW extensible multi-skill combat HUD (designed for adding more selectable skills next) and open curved-arch reflex optics.
