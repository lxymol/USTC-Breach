---
description: Core architecture, Release-stability & delta-update invariants, locked gameplay/UI/art/lighting specifications, and cross-platform Windows + macOS multiplayer design for Campus Fight (Godot 4.8 Forward+ D3D12/Metal / Jolt Physics / EOS).
---

# Campus Fight — Project Architecture & Engineering Rules

> **Baseline Release**: `v4.5.3` (commit `00b415f`, GitHub `lxymol/USTC-Breach`).
> **Distribution**: Modular multi-file portable builds (`embed_pck=false`, 5 asset packs under `packs/`):
> - **Windows x64**: `build/CampusFight/CampusFight.exe` + `CampusFight.pck` + `packs/01..05.pck` + EOS/VC++ DLLs (`CampusFight_Win64.zip`, ~410.5 MB).
> - **macOS Universal (`arm64` Apple Silicon + `x86_64` Intel)**: `CampusFight.app` (`Contents/Resources/packs/01..05.pck`, ad-hoc deep-signed) + `Fix_macOS_Launch.command` (`CampusFight_macOS.zip`, ~439.8 MB).
> - **Delta Auto-Updates**: Cross-platform `patch_<ver>.pck` (~740 KB) fetched via `gh-proxy.com` mirror + SHA-256 verified, mounted by `BootLoader` before `main.tscn` (`min_base_version = "4.4.2"`).
> **Engine & Hardware**: Portable **Godot 4.8-stable** (`tools/godot/Godot_v4.8-stable_win64*.exe`), Forward+ **Direct3D 12** (Windows) / **Apple Metal** (macOS) + built-in **Jolt Physics** (`RTX 5060 Laptop GPU` baseline: `~95 FPS` plaza / `~68 FPS` 1P).

---

## 1. Core Architecture Map

### Boot Sequence (`project.godot` -> `scenes/boot.tscn` -> `scenes/main.tscn`)
- **`BootLoader` (`scripts/boot/boot_loader.gd`)**: Runs BEFORE `main.tscn` loads:
  1. Mounts `packs/01_campus_buildings.pck` .. `05_characters_weapons.pck` (`replace=false`) from `<exe_dir>/packs` (Win) or `CampusFight.app/Contents/Resources/packs` (macOS) and registers their `.godot/uid_cache.bin` entries.
  2. Cleans stale `user://updates/*.tmp` & old `patch_*.pck`, verifies `active_patch.json` SHA-256, mounts active `patch_<ver>.pck` (`replace=true`), and calls `GameConfig.reload_tuning_from_pack()` + `NetworkManager.reload_patchable_modules()`.
  3. Transitions via `change_scene_to_file.call_deferred("res://scenes/main.tscn")`.

### Autoload Singletons (`project.godot` — FROZEN FOR DELTA COMPATIBILITY!)
1. `GameEvents` (`scripts/core/game_events.gd`): Global decoupled event bus.
2. `GameConfig` (`scripts/core/game_config.gd`): Collision layers (`LAYER_WORLD`, `LAYER_DESTRUCTIBLE`, `LAYER_DEBRIS`, `LAYER_PLAYER`, `LAYER_BOT`, `LAYER_BOT_HEAD`), `SKILL_LOADOUT_CATALOG`, and hot-reloadable tuning from `data/gameplay_tuning.json`.
3. `AssetLibrary` (`scripts/core/asset_library.gd`): Lazy PBR material cache, summer botanical shader materials, 3D tree/shrub builders, CJK `SystemFont`, and USTC asset loaders.
4. `InputBindings` (`scripts/core/input_bindings.gd`): Runtime rebindable keybindings (`user://keybindings.cfg`).
5. `PlayerProfile` (`scripts/core/player_profile.gd`): Persistent callsign/rename state (`user://profile.cfg`) synced across multiplayer.
6. `NetworkManager` (`scripts/net/network_manager.gd`): Decentralized **Listen-Server** supporting **Global Mode (`USTCE-...` via Epic Online Services)** and **LAN Mode (`USTC2-...` dual-stack IPv4+IPv6 ENet + UDP 7778/7779 discovery)**, Host `_destruction_log` (cap 4096) for silent late-join replay, and hot-reloadable `data/network_config.json`.

### Runtime Subsystems (Non-Autoload — Fully Delta-Patchable!)
- **Orchestrator (`scripts/main.gd`)**: Match lifecycle, panoramic USTC menu camera, CLI QA/self-test flags, Host-authoritative damage/debris-crush/kill/respawn/score/5s-regen arbitration, `20 Hz` bot snapshot sync (`12 Hz` in relay mode), `RemotePlayer` lifecycle, **`UpdaterManager` mounting**, and **3-stage symmetric EOS handshake resilience** (`ForceRelays` 0–8.5s -> fresh retry 8.5–17s -> symmetric Host+Client `AllowRelays` escalation at 17s+).
- **Networking Helpers (`scripts/net/*`)**: `eos_transport.gd` (anonymous EOS DeviceID login, `DisableOverlay`, `ForceRelays` default, `user://network_diag.log`), `nat_traversal.gd`, `stun_client.gd`, `zero_cost_signaling.gd`, `wss_relay_peer.gd`.
- **Delta Updater (`scripts/core/updater_manager.gd`)**: Checks `update_manifest.json` (`gh-proxy.com` -> direct GitHub -> `ghfast.top`), selects `full_macos` on macOS or `full_exe` on Windows when full update is required, downloads + SHA-256 verifies `patch_<ver>.pck`, stages `active_patch.json`, and relaunches via `OS.create_instance()`.
- **World & Destruction (`scripts/world/*`)**:
  - `campus_world.gd` + `campus_nav.gd` (`173` corridor nav nodes).
  - **4 Enterable, Fine-Destructible, Collapsible Hero Buildings** (`168,931` fine GPU-instanced blocks, `12` collapsible wings): `ustc_first_teaching.gd` (201#), `ustc_sgy_building.gd` (204#, realistic facade + destructible entrance stairs), `ustc_h2o_auditorium.gd`, `ustc_library_complex.gd`.
  - `ustc_plaza_and_campus.gd`: Guo Moruo Square, 1958 Café, Old North Gate, Glasses Lake & Yijian Pavilion, West Gate + 3D `I ❤ 科大`, destructible stairs/flagpoles/statues/micro-props, 360° summer skyline ring.
  - `destruction_system.gd`: 2-tier Jolt destruction + fine-grained damage (no whole-slab vanish on small blasts), player-deployed destructible Barrier Walls (vertical & horizontal), deterministic seeded explosions (`MAX_DEBRIS_PER_EXPLOSION = 20`), own-velocity-only crush damage with permanent ground disarm.
  - `destructible_ground.gd`: 5-surface linear PBR ground + 3D carvable blast craters including **deformable green grass lawns** (carved green craters + green chunks; lawns never vanish as blocks).
  - `tree_manager.gd`: `547` summer corridor/perimeter trees (with culling bug fixed) & Glasses Lake lotuses.
- **Player, Weapons & Skills (`scripts/player/*`)**:
  - `player_controller.gd`, `grapple_controller.gd` (`E` universal grapple, works right after jumping, rooftop inertia + parapet mantle), `weapon_manager.gd` + `weapon_mesh_factory.gd` (Slot 1: **QBZ-191 Tactical Rifle** 30-rd; Slot 2: **CS/LR4 Precision Sniper Rifle** 5-rd scoped; reloadable infinite reserve), `skill_manager.gd` + `straight_bomb_projectile.gd` (`Q` Arcane Bomb, `F` Barrier Wall, distinct hand gestures, auto-return to weapon on cast), `remote_player.gd`.
- **AI, UI & Effects (`scripts/ai/*`, `scripts/ui/*`, `scripts/effects/*`)**:
  - `bot_manager.gd`, `bot_agent.gd`, `bot_nav.gd`, `bot_rig.gd`.
  - `aaa_ui_kit.gd`, `game_hud.gd`, `lobby_panel.gd`, `keybind_panel.gd`, `minimap_control.gd` (distinct human vs. bot radar icons, callsign rename, concise zero-jargon AAA UI).
  - `atmosphere_controller.gd` (golden-afternoon 3-plane cross-lighting, calibrated shadows/AO, zero acne / zero ceiling seam pinpricks), `vfx_manager.gd`, `audio_manager.gd`.

---

## 2. Hard-Won Stability, Delta-Update & Cross-Platform Redlines (NEVER Violate)

1. **Release-Build `0xC0000005` (`Object::is_class`) Crash Guard**:
   - ALWAYS validate `is_instance_valid(x)` FIRST on a `Variant` before any `is` / `as` check.
   - NEVER pass raw `Node`/`Object` references across `@rpc`, typed signals, or `call_deferred` — pass primitives, `String`, `Vector3`, `Dictionary`, or `int` `get_instance_id()` resolved via `instance_from_id()`.
   - ALWAYS defer Jolt physics/node mutations out of `body_entered` via `call_deferred`.
   - NEVER use `\uXXXX` escape sequences in `.gd` string literals.
2. **Windows Renderer Lock (`d3d12`)**:
   - Keep `rendering/rendering_device/driver.windows="d3d12"` in `project.godot`. NEVER pass `--rendering-driver vulkan` on Windows (causes `nvoglv64.dll` stack overflow `0xC00000FD` on NVIDIA Optimus).
3. **Zero-Autoload Delta Update Discipline (`min_base_version = "4.4.2"`)**:
   - **DO NOT edit `project.godot` or any of the 6 `[autoload]` scripts** unless an engine/protocol change genuinely requires a full reinstall — touching any autoload forces `autoload_changed=true` and `requires_full_exe=true` (~410 MB download instead of ~740 KB delta!).
   - Put tunable combat/network parameters in `data/gameplay_tuning.json` / `data/network_config.json`, and put hot-patchable hooks in `scripts/main.gd` (remember `NetworkManager` preloads `eos_transport.gd` before `BootLoader` mounts patches, so runtime patches to EOS behavior must hook through `main.gd` as well as `eos_transport.gd`).
   - Keep `binary_format/embed_pck=false` and modular presets `Pack_CampusBuildings`..`Pack_CharactersWeapons` intact in `export_presets.cfg`.
4. **EOS Credentials & Secret Hygiene**:
   - `data/eos_credentials.local.json` is strictly gitignored — NEVER commit it or print credentials.
   - Always write EOS JSON as **BOM-free UTF-8** and keep all tokens printable ASCII (`0x21..0x7E`); CI and `build_delta.py` enforce `verify_pck_eos_credentials()`.
   - Keep EOS Connect `device_model` (`"Windows PC"` / `"macOS Mac"`) and `display_name` (`"CF_Player"`) pure ASCII; real Chinese nicknames sync via game RPC.
5. **Cross-Platform Win ↔ macOS & Campus Network Invariants**:
   - Maintain **100% identical `NetworkManager` RPC signatures** across Windows and macOS (enforced by CI `publish-release` SHA-256 parity gate).
   - Keep Global Mode (`USTCE-...`) defaulting to symmetric `ForceRelays` + `main.gd`'s 3-stage self-healing escalation (`ForceRelays` -> retry -> symmetric `AllowRelays`) so domestic cross-city campus networks work across both relay and CERNET2 IPv6/direct paths; keep LAN Mode (`USTC2-...`) direct dual-stack ENet.
   - NEVER replicate dynamic `RigidBody3D` debris over ENet/EOS — broadcast tiny seeded destruction RPCs logged in Host `_destruction_log`.
   - NEVER mutate `AssetLibrary._cjk_font.font_names` with macOS private font `"PingFang SC"` (causes `FreeType: Error loading font: ''` errors on macOS).
   - On Windows, always bundle VC++ runtime DLLs (`vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll`) alongside `EOSSDK-Win64-Shipping.dll`.
6. **Zero-Error / Zero-Leak Discipline**:
   - Guard every custom `_draw()` polygon (`abs(area) > 0.5`, bar width `>= 1.5px`) so `stderr = 0 B` and `OBJECT_ORPHAN_NODE_COUNT == 0`.
   - Reset `_parapet_mantle_dir` on landing, new grapple, and teleport/respawn; guard against double-emitting `actor_killed` on Host local death.

---

## 3. Locked User Gameplay, UI, Visual & Map Preferences

- **Brand & UI**:
  - Name: **`Campus Fight`** (English-only title, minimalist crest `assets/ui/ustc_emblem.png` + `app_icon.ico`).
  - Clean AAA obsidian-gold UI over the **sweeping aerial rotating USTC campus panorama** (zero `|` pipes, zero verbose explanatory paragraphs, zero technical IPv4/IPv6 jargon, NO foreground 3D soldier stage on homepage).
  - Quick Deploy defaults to **FFA (混战模式)**; Multiplayer exposes **全球联机** (default) & **局域网联机** only; includes callsign rename and distinct human vs. bot minimap icons.
- **Controls, Weapons & Skills** (`data/gameplay_tuning.json`):
  - **Movement & Grapple**: `Shift` Sprint; `E` **Tactical Grapple** (universal ability for everyone, NOT a skill; works immediately after jumping with zero auto-cancel; `Space` releases mid-air; rooftop arrival inertia + auto parapet mantle); `Space` instant respawn on death; **zero fall damage**; **5s out-of-combat auto health regen (`12 HP/s`)**.
  - **Weapons**: `[1]` **QBZ-191 Tactical Rifle** (`30` mag, `28` dmg, `ads_fov 38°`, curved-arch open reflex sight) & `[2]` **CS/LR4 Precision Sniper Rifle** (`5` mag, `88` dmg, `2.4x` HS, `ads_fov 18°`, scoped) — **both require reloading with infinite reserve ammo (`reserve_max = -1`)**. Low, natural FPS hip-fire placement with anatomical 1:1 hand grip (left thumb wraps on `-X` side, zero right-hand clipping).
  - **`Q` Arcane Bomb**: Pure-hands charging gesture with enlarged glowing orb centered between both palms + distinct audible charge SFX; `LMB` fires `42 m/s` straight zero-drop orb (`4.4m` blast, `3.5m` crater); **auto-switches back to weapon on cast**.
  - **`F` Barrier Wall**: Translucent non-obstructive preview; **always resets to Vertical on each activation** (never remembers previous mode); `RMB` toggles Vertical ↔ Horizontal (floor/ceiling); `LMB` deploys destructible wall at `2.55m` forward (`3.80m` far) with **no per-player wall count cap**; **auto-switches back to weapon on cast**.
- **Physics, Destruction & Lighting**:
  - Own-velocity-only debris/tree crush damage (`>= 5.8 / 4.6 m/s`), permanently disarmed after landing (`0 HP` when running into settled rubble).
  - Fine-grained full destructibility (stairs, flagpoles, statues, walls, micro-props — no huge chunk vanishing on small blasts); **Guo Moruo Plaza grass lawns are deformable green ground** (carved green craters + green debris, never vanishing as blocks), while large trees/vegetation remain destructible.
  - Golden-afternoon 3-plane cross-lighting with clear architectural light/dark relief across walls and facades, baked contact AO, zero shadow acne, zero ceiling pinpricks; no redundant floating text signs on gates/doors that already have modeled lettering; authentic July/August summer USTC foliage (`summer_foliage.gdshader`).
