---
name: ustc-godot-build-qa
description: >-
  Build, statically audit, export modular Windows & Universal macOS releases, generate
  delta .pck patches, process edge-dilated foliage/UI alpha textures, and run isolated
  single-, dual-instance, and cross-platform QA tests for Campus Fight (Godot 4.8
  Forward+ D3D12/Metal). Use whenever modifying GDScript, assets, shaders, tuning JSON,
  export presets, CI workflows, or releasing a new version.
---

# Campus Fight — Godot 4.8 Modular Build, Release & QA Runbook

## 1. Local Toolchain Paths (Windows 11)
- Godot 4.8 console (import, `--check-only`, export, headless QA):
  `e:\ustcgame\tools\godot\Godot_v4.8-stable_win64_console.exe`
- Godot 4.8 GUI binary: `e:\ustcgame\tools\godot\Godot_v4.8-stable_win64.exe`
- Python 3: `C:\Users\13043\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe`
- GitHub plugin CLI (`lxymol`): `C:\Users\13043\.gemini\config\plugins\github\skills\github\scripts\gh.cmd` (keep plain `git` and `gh.cmd` in separate commands).
- Modular Windows output: `e:\ustcgame\build\CampusFight\CampusFight.exe` + `CampusFight.pck` + `packs/01..05.pck` + `build\CampusFight_Win64.zip`.

## 2. Mandatory Pre-Export Validation Sequence (PowerShell 5.1)
Run from `e:\ustcgame` (use `;` and `$LASTEXITCODE`, never `&&`/`||`):

1. **Syntax & type check EVERY `.gd` script (`0` failures) + zero `\uXXXX` check**:
   ```powershell
   $godot = "e:\ustcgame\tools\godot\Godot_v4.8-stable_win64_console.exe"
   $fail = 0
   Get-ChildItem scripts, tools -Recurse -Filter *.gd | ForEach-Object {
     & $godot --headless --path . --check-only --script $_.FullName 2>&1 | Out-Null
     if ($LASTEXITCODE -ne 0) { Write-Host "FAIL: $($_.FullName)"; $fail++ }
   }
   Write-Host "CHECK_ONLY_FAILED=$fail"
   ```
2. **Delta Compatibility & Release-Safety Audit**:
   - Check `git diff --name-only <last_full_base_tag>` — confirm `project.godot` and the 6 `[autoload]` scripts are UNTOUCHED unless a full reinstall is intentional.
   - Confirm every `x is Class` on potentially freed `Variant`s is preceded by `is_instance_valid(x)`, zero `Node`/`Object` RPC args, `driver.windows="d3d12"`, and `data/eos_credentials.local.json` is NOT staged.
3. **Re-import assets cleanly**:
   ```powershell
   & tools\godot\Godot_v4.8-stable_win64_console.exe --headless --path . --import
   ```

## 3. Local Modular Windows Export
Update `version.json`, `export_presets.cfg` (both Windows `preset.0` and macOS `preset.6`), `README.md`, and `.github/workflows/crossplay-e2e-qa.yml`, then export:
```powershell
$py = "C:\Users\13043\.cache\codex-runtimes\codex-primary-runtime\dependencies\python\python.exe"
$godot = "e:\ustcgame\tools\godot\Godot_v4.8-stable_win64_console.exe"
& $py tools\build_delta.py --godot $godot --export-modular --version X.Y.Z --version-code XYYZZ --min-base-version 4.4.2 --base-ref <prev_tag> --out-dir build
```
`build_delta.py` automatically verifies BOM-free ASCII EOS credentials inside `CampusFight.pck`, builds all 5 `packs/*.pck`, bundles VC++ runtime DLLs + `Fix_Multiplayer_Firewall.bat`, and zips `build/CampusFight_Win64.zip`.

## 4. Isolated `%TEMP%` & Dual-Instance Verification
> **PowerShell 5.1 gotcha**: Always capture `$h = $p.Handle` immediately after `Start-Process -PassThru` before calling `WaitForExit()`, or `$p.ExitCode` evaluates to `$null`.

1. **Isolated Smoke Test (`0 B stderr`, `0` new CrashDumps, `4/4 PASS`)**:
   - Launch `e:\ustcgame\build\CampusFight\CampusFight.exe` with `WorkingDirectory = "$env:TEMP\cf_qa_iso"`, args `--headless --mute --qa-script e:/ustcgame/tools/crossplay_smoke_test.gd` (ZERO rendering-driver flags!).
   - Verify `passed=4/4`, `Relay=ForceRelays`, `STDERR_BYTES=0`, `NEW_CRASHDUMPS=0`.
2. **Dual-Instance LAN/IPv6 E2E**:
   - Launch Host (`--e2e-mode lan`) and Client (`tools/e2e_crossplay_client.gd --room-code <USTC2-...>`) in `--headless --mute` (no desktop popups); verify `5/5` Host + `7/7` Client, synced explosion + wall + authoritative damage, `0` orphans.
3. **Visual D3D12 Verification (when changing art/UI/lighting/weapons)**:
   - Run windowed D3D12 capture and visually inspect PNGs via `read_file` before sign-off.

## 5. Unified GitHub Release CI (Windows + Universal macOS + Delta)
1. Commit & push `master` + annotated tag `vX.Y.Z` (`git push origin master; git push origin vX.Y.Z`).
2. Watch `.github/workflows/release.yml` via `gh.cmd run watch <id> -R lxymol/USTC-Breach --exit-status`:
   - `build-windows` (`windows-latest`): exports Win64 zip + `patch_X.Y.Z.pck` against baseline `USTC_Base.pck` + runs Windows smoke test.
   - `build-macos` (`macos-latest` Apple Silicon): injects EOS secrets, exports Universal `arm64+x86_64` `CampusFight.app` (`tools/build_macos.py`), ad-hoc signs with `codesign --verify --deep --strict`, packs via `ditto`, and runs LIVE Apple Silicon smoke test.
   - `publish-release`: enforces bit-for-bit Windows ↔ macOS `rpc_sha256` parity (`tools/merge_release_manifest.py`), merges `full_macos` into `update_manifest.json`, and publishes the unified GitHub Release.
3. Verify live domestic mirror reachability:
   - Fetch `https://gh-proxy.com/https://github.com/lxymol/USTC-Breach/releases/latest/download/update_manifest.json` -> confirm `HTTP 200`, `version`, `requires_full_exe`, `patch_pck`, `full_exe`, and `full_macos`.

## 6. Edge-Dilated Alpha Cutout Recipe (Foliage / UI PNGs)
1. Border flood-fill from image edges (never global luminance thresholding) so dark wood/twigs/enamel stay opaque.
2. Anti-aliased edge alpha feathering.
3. Nearest-opaque RGB color dilation across all `A == 0` pixels (eliminates distant black mipmap halos).
4. Re-import via `--headless --import` and visually inspect against bright sky.
