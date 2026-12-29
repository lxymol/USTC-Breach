# USTC 校园战境 — USTC Campus Combat

Native Windows 3D Destructible Tactical FPS built on **Godot Engine 4.8-stable (Forward+ Vulkan + built-in Jolt Physics)**, set on a 1:1 metric reconstruction of the **University of Science and Technology of China (USTC) East Campus — Guo Moruo Plaza Hero Core** (`合肥市包河区金寨路96号`).

> The original browser prototype is preserved in git history under tag `v0.1-web-prototype`.

## Key Controls
| Action | Input |
|---|---|
| Move | `W` `A` `S` `D` |
| Sprint | `F` |
| Grapple Hook | `E` |
| Demolition Bomb Skill Equip Toggle | `Q` (then `LMB` launch straight-line bomb / `RMB` ADS) |
| Fire / Aim (ADS) | `LMB` / `RMB` |
| Jump / Crouch / Reload | `Space` / `C` or `Ctrl` / `R` |
| Weapon Slots | `1` (Assault Rifle) / `2` (Tactical Shotgun) |
| First / Third Person Toggle | `V` |
| Scoreboard / Pause | `Tab` / `Esc` |

## Running & Exporting
- **Run (Vulkan Forward+)**:
  ```powershell
  .\tools\godot\Godot_v4.8-stable_win64_console.exe --path . --rendering-driver vulkan --rendering-method forward_plus
  ```
- **Export Standalone Windows Executable**:
  ```powershell
  .\tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" build/USTC_Campus_Combat.exe
  ```

See [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) for all open-source code, 3D model, animation, PBR texture, and HDRI attributions.
