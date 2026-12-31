---
name: ustc-godot-build-qa
description: >-
  Build, statically audit, export standalone Release Windows executables, process
  edge-dilated foliage/UI alpha textures, and run isolated single- and dual-instance
  QA tests for USTC Campus Combat (Godot 4.8 Forward+ D3D12). Use whenever modifying
  GDScript, assets, shaders, export presets, or verifying Release .exe stability.
---

# USTC Campus Combat — Godot 4.8 Build, Export & QA Runbook

## 1. Portable Engine Paths
- Console (headless import, `--check-only`, `--export-release`, QA scripts):
  `e:\ustcgame\tools\godot\Godot_v4.8-stable_win64_console.exe`
- GUI binary:
  `e:\ustcgame\tools\godot\Godot_v4.8-stable_win64.exe`
- Export output (standalone `embed_pck=true`):
  `e:\ustcgame\build\USTC_Campus_Combat.exe`
- Windows launchers: `Launch_USTC_Campus_Combat.bat`, `Launch_Dual_Test.bat`, `Fix_Multiplayer_Firewall.bat`.

## 2. Mandatory Pre-Export Validation Sequence (PowerShell 5.1)

Run from `e:\ustcgame` (use `;` and check `$LASTEXITCODE`, never `&&`):

1. **Re-import assets cleanly (0 errors/warnings)**:
   ```powershell
   & tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --import
   ```
2. **Syntax & type check EVERY `.gd` script (`0` failures)**:
   ```powershell
   $fail = 0
   Get-ChildItem scripts -Recurse -Filter *.gd | ForEach-Object {
     & tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --check-only --script $_.FullName
     if ($LASTEXITCODE -ne 0) { Write-Host "FAIL: $($_.FullName)"; $fail++ }
   }
   Write-Host "FAILED=$fail"
   ```
3. **Release-Safety Static Audit**:
   - Confirm no `x is Class` appears before `is_instance_valid(x)` on potentially freed `Variant`s.
   - Confirm zero `Node`/`Object` parameters in `@rpc` methods.
   - Confirm `export_presets.cfg` keeps `binary_format/embed_pck=true` and `include_filter="*.json"`, and `project.godot` keeps `driver.windows="d3d12"`.

## 3. Standalone Release `.exe` Export
```powershell
& tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --export-release "Windows Desktop" build/USTC_Campus_Combat.exe
```

## 4. Isolated `%TEMP%` Standalone Verification
Always verify the exported `.exe` from a clean directory outside `e:\ustcgame` (proving zero repo-relative path leaks or missing embedded JSON/textures):
1. Record `%LOCALAPPDATA%\CrashDumps` count before launch.
2. Launch `e:\ustcgame\build\USTC_Campus_Combat.exe` with `WorkingDirectory = "$env:TEMP\ustc_qa_isolated"` and **ZERO rendering-driver CLI flags**.
3. Capture stdout/stderr to files and verify:
   - Process exit code `== 0`
   - `stderr` size `== 0` bytes (zero shader, triangulation, or runtime errors)
   - New crash dumps `== 0`
   - `Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == 0`
   - Live D3D12 screenshots visually inspected via `read_file` before sign-off.
4. For multiplayer verification, launch two simultaneous `.exe` instances using `--windowed --win-rect ... --auto-host` and `--mute --auto-join 127.0.0.1:7777` (or live `USTC-...` Room Code), plus verify `Launch_Dual_Test.bat` and `Fix_Multiplayer_Firewall.bat`.

## 5. Edge-Dilated Alpha Cutout Recipe (New Foliage / UI PNGs)
When converting generated solid-black (`#000000`) textures to transparent RGBA PNGs for Godot Forward+:
1. Use **border flood-fill** from image edges (not global luminance thresholding) so dark interior wood/twigs/enamel stay 100% opaque.
2. Apply anti-aliased edge alpha feathering.
3. Run **nearest-opaque RGB color dilation/bleeding** across all `A == 0` pixels so mipmaps filter leaf-green-on-leaf-green with **zero black halos** at distance.
4. Import via `--headless --import` and visually verify over bright blue sky.
