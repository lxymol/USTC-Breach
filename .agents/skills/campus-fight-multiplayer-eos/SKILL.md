---
name: campus-fight-multiplayer-eos
description: >-
  Diagnose, tune, and end-to-end test Campus Fight's cross-platform (Windows <-> macOS)
  and cross-campus multiplayer stack: Epic Online Services (EOS) anonymous DeviceID login,
  3-stage ForceRelays/AllowRelays handshake resilience, dual-stack ENet LAN/CERNET2 IPv6,
  macOS Universal packaging/Gatekeeper, and gh-proxy.com delta mirrors. Use when working on
  multiplayer, networking, EOS, macOS builds, or live cross-platform E2E tests.
---

# Campus Fight — Cross-Platform & Campus Multiplayer Runbook

## 1. Transport Architecture & Room Code Formats
- **Global Mode (`USTCE-...`, default)**:
  - Uses `epic-online-services-godot` 3.1.0 (`EOS SDK 1.20.1.2`, `EOSGMultiplayerPeer`) with **anonymous DeviceID Connect login** (zero Epic login popup).
  - Default relay policy: symmetric **`EOS.P2P.RelayControl.ForceRelays`** (connects in ~0.45–1.5s across CGNAT, Symmetric NAT, AP isolation, and Win ↔ macOS).
  - **3-Stage Symmetric Resilience (`scripts/main.gd::_tick_eos_handshake_resilience`)**:
    1. `0–8.5s`: Attempt 1 with `ForceRelays`.
    2. `8.5–17s`: If still connecting, Client tears down stalled `PeerConnection` (`leave_room(false)`), waits `0.70s` so Host clears `SessionGuid`, and retries fresh `ForceRelays`.
    3. `17s+`: After 2 unestablished `peer_connection_closed` events for the same `remote_user_id`, Host automatically escalates to `AllowRelays` right as Client retries Attempt 3 with `AllowRelays` (enabling domestic CERNET2 IPv6 / direct STUN + relay fallback when a campus ISP blocks TURN UDP).
  - **Delta-Patch Gotcha**: `NetworkManager` is an `[autoload]` that `preload`s `eos_transport.gd` before `BootLoader` mounts patches. Any runtime EOS policy change must be applied in BOTH `scripts/net/eos_transport.gd` AND `scripts/main.gd`'s `_bind_eos_force_relay_guard()` so delta-patched installs inherit it immediately.
- **LAN Mode (`USTC2-...`)**:
  - Dual-stack ENet (`*` wildcard IPv4 + IPv6, UDP `7777`) + multi-NIC UDP `7778`/`7779` beacon/probe.
  - Same dorm/hotspot auto-discovers at 0–5ms; two domestic CERNET2 campuses with native `2001:da8:...` IPv6 can also direct-connect by pasting `USTC2-...`.

## 2. EOS Diagnostics & Known Failure Signatures
- Local diagnostics log: `user://network_diag.log` (`%APPDATA%\Godot\app_userdata\Campus Fight\network_diag.log` on Win; `~/Library/Application Support/Godot/app_userdata/Campus Fight/network_diag.log` on macOS).
- Enable deep trace in QA scripts:
  ```gdscript
  EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.P2P, EOS.Logging.LogLevel.VeryVerbose)
  EOS.Logging.LoggingInterface.set_log_level(EOS.Logging.LogCategory.RTC, EOS.Logging.LogLevel.VeryVerbose)
  ```
- **Known Signatures**:
  - `EOS_InvalidParameters` on login/init: Check UTF-8 BOM in `data/eos_credentials.local.json` or non-ASCII characters in `device_model`/`display_name`.
  - `NAT Type was Unknown` + 0 local candidates under `ForceRelays`: Campus outbound UDP to overseas TURN server is temporarily dropped/throttled (our 3-stage escalation automatically retries and falls back to symmetric `AllowRelays`).
  - `IceConnectionFailed` under `AllowRelays` with only 3 candidates (host/srflx, 0 relay): Asymmetric/CGNAT direct mismatch -> requires symmetric `ForceRelays`.
  - Same-PC EOS self-join blocked intentionally (Windows shares one EOS DeviceID per OS user; use LAN Mode for same-PC dual-instance tests).

## 3. macOS Universal Packaging & Verification Checklist
- Build script: `tools/build_macos.py` (invoked on `macos-latest` in `.github/workflows/release.yml`).
- Required invariants:
  - `lipo -archs` confirms `arm64` + `x86_64` on `Contents/MacOS/<CFBundleExecutable>`, `libeosg.macos.template_release`, and `libEOSSDK-Mac-Shipping.dylib`.
  - Archive MUST be created with `ditto -c -k --sequesterRsrc --keepParent` (never plain Python `zipfile`, which strips macOS symlinks & exec bits).
  - `Fix_macOS_Launch.command` MUST have `+x`, LF-only line endings (`! grep -q $'\r'`), and valid `bash -n`.
  - `codesign --verify --deep --strict --verbose=2 CampusFight.app` must pass.
  - Do NOT add macOS private font `"PingFang SC"` to `SystemFont.font_names` (causes `FreeType: Error loading font: ''`).
  - GitHub Actions `macos-15-intel` VMs lack Metal GPU (GUI boot exits `-6` SIGABRT — expected on Intel CI VMs; use `--headless` there and test Apple Metal GUI on `macos-latest` Apple Silicon).

## 4. Live Cross-Platform E2E Testing (`.github/workflows/crossplay-e2e-qa.yml`)
1. Launch local Windows Host in **`--headless --mute`** (prevents desktop window popups from interfering!) with a host QA script emitting live `USTCE-...` room code.
2. Dispatch workflow with ZERO test-script relay overrides (`force_relays=false`):
   ```powershell
   & "C:\Users\13043\.gemini\config\plugins\github\skills\github\scripts\gh.cmd" workflow run crossplay-e2e-qa.yml -R lxymol/USTC-Breach --ref master -f release_tag=vX.Y.Z -f room_code=<CODE> -f target_os=macos -f force_relays=false -f mac_runner=macos-15-intel
   ```
   (Use `mac_runner=macos-latest` for Apple Silicon when queue is light, or `macos-15-intel` for immediate zero-queue Universal package + live E2E verification.)
3. Verify `baked_in_force_relays_policy`, `packs_and_world_integrity`, `connected_to_remote_host`, `bidirectional_30hz_player_and_bot_sync`, `destruction_and_wall_rpcs_synced`, `authoritative_combat_damage_roundtrip`, `reverse_direction_host_eos_force_relay_and_lan`, and `zero_orphan_nodes`.
