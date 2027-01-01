#!/usr/bin/env python3
"""
Modular Universal macOS (.app) Release Builder & Verifier for Campus Fight (Godot 4.8 Forward+ Metal).

Produces:
  - <out-dir>/CampusFight_macOS/CampusFight.app   (Universal arm64 + x86_64, ad-hoc signed)
      Contents/MacOS/CampusFight
      Contents/Resources/CampusFight.pck          (lean core pack with verified BOM-free EOS creds)
      Contents/Resources/packs/01..05_*.pck       (identical modular asset packs as Windows!)
      Contents/Frameworks/libeosg.macos.template_release.framework/...
  - <out-dir>/CampusFight_macOS/Fix_macOS_Launch.command
  - <out-dir>/CampusFight_macOS.zip               (archived via macOS ditto to preserve symlinks & signatures)
  - <out-dir>/macos_package_meta.json             (filename, url, sha256, size for update_manifest.json)
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import stat
import struct
import subprocess
import sys
from pathlib import Path
from typing import Any


MACOS_ZIP_NAME = "CampusFight_macOS.zip"
MACOS_STAGE_DIR = "CampusFight_macOS"
MODULAR_PACK_SPECS: list[tuple[str, str]] = [
    ("Pack_CampusBuildings", "01_campus_buildings.pck"),
    ("Pack_CampusEnvironment", "02_campus_environment.pck"),
    ("Pack_CampusProps", "03_campus_props.pck"),
    ("Pack_TexturesSky", "04_textures_sky.pck"),
    ("Pack_CharactersWeapons", "05_characters_weapons.pck"),
]


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest().lower()


def run_cmd(cmd: list[str], cwd: Path | None = None) -> None:
    print(f"[build_macos] Running: {' '.join(cmd)}")
    proc = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )
    if proc.stdout.strip():
        print(proc.stdout.rstrip())
    if proc.stderr.strip():
        print(proc.stderr.rstrip(), file=sys.stderr)
    if proc.returncode != 0:
        raise RuntimeError(f"Command failed (exit={proc.returncode}): {' '.join(cmd)}")


def verify_pck_eos_credentials(pck_path: Path) -> None:
    with pck_path.open("rb") as f:
        if f.read(4) != b"GDPC":
            raise RuntimeError(f"Not a valid GDPC pack: {pck_path}")
        fmt, _maj, _mn, _pat, flags = struct.unpack("<IIIII", f.read(20))
        base_ofs, dir_ofs = struct.unpack("<QQ", f.read(16))
        f.seek(64, 1)
        if fmt >= 3 and (flags & 2) and dir_ofs > 0:
            f.seek(dir_ofs)
        cnt, = struct.unpack("<I", f.read(4))
        raw_creds: bytes | None = None
        for _ in range(cnt):
            plen, = struct.unpack("<I", f.read(4))
            rel = f.read(plen).rstrip(b"\x00").decode("utf-8", "replace")
            ofs, sz = struct.unpack("<QQ", f.read(16))
            f.seek(20, 1)
            if rel in ("data/eos_credentials.local.json", "res://data/eos_credentials.local.json"):
                f.seek(base_ofs + ofs)
                raw_creds = f.read(sz)
                break
    if raw_creds is None:
        raise RuntimeError(f"{pck_path.name}: missing data/eos_credentials.local.json (EOS global play would fail!)")
    if raw_creds.startswith(b"\xef\xbb\xbf"):
        raise RuntimeError(f"{pck_path.name}: data/eos_credentials.local.json has UTF-8 BOM!")
    parsed = json.loads(raw_creds.decode("utf-8"))
    for field in ("product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"):
        val = str(parsed.get(field, ""))
        if len(val) < 16 or any(ord(ch) < 0x21 or ord(ch) > 0x7E for ch in val):
            raise RuntimeError(f"{pck_path.name}: invalid EOS field '{field}' (len={len(val)})")
    enc_key = str(parsed.get("encryption_key", ""))
    if enc_key and any(ord(ch) < 0x21 or ord(ch) > 0x7E for ch in enc_key):
        raise RuntimeError(f"{pck_path.name}: invalid EOS field 'encryption_key'")
    print(f"[build_macos] Verified clean BOM-free EOS credentials inside {pck_path.name} (5/5 ASCII fields)")


def verify_universal_macho(app_path: Path) -> None:
    """Verify Universal arm64 + x86_64 slices on main executable, libeosg framework, and EOSSDK dylib."""
    if sys.platform != "darwin":
        return

    targets: list[Path] = []
    macos_dir = app_path / "Contents" / "MacOS"
    if macos_dir.is_dir():
        for entry in sorted(macos_dir.iterdir()):
            if entry.is_file() and not entry.is_symlink():
                targets.append(entry)

    frameworks_dir = app_path / "Contents" / "Frameworks"
    if frameworks_dir.is_dir():
        for dylib in sorted(frameworks_dir.rglob("libEOSSDK-Mac-Shipping.dylib")):
            if dylib.is_file() and not dylib.is_symlink():
                targets.append(dylib)
        for fw in sorted(frameworks_dir.glob("libeosg*.framework")):
            # Check actual Mach-O binary inside Versions/Current or framework root
            for cand in sorted(fw.rglob("libeosg*")):
                if cand.is_file() and not cand.is_symlink() and cand.suffix == "":
                    targets.append(cand)

    if not targets:
        raise RuntimeError(f"No Mach-O binaries found under {app_path} for Universal arch check")

    for bin_path in targets:
        proc = subprocess.run(
            ["lipo", "-archs", str(bin_path)],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            check=False,
        )
        if proc.returncode != 0:
            raise RuntimeError(f"lipo -archs failed for {bin_path}: {proc.stderr.strip()}")
        archs = set(proc.stdout.strip().split())
        if "arm64" not in archs or "x86_64" not in archs:
            raise RuntimeError(
                f"Binary {bin_path.relative_to(app_path)} is NOT Universal arm64+x86_64 (found: {sorted(archs)})"
            )
        print(f"[build_macos] Universal archs verified ({' '.join(sorted(archs))}): {bin_path.relative_to(app_path)}")


def adhoc_codesign_app(app_path: Path) -> None:
    """Sign embedded dylibs & frameworks bottom-up, then sign the outer .app bundle for Apple Silicon."""
    frameworks_dir = app_path / "Contents" / "Frameworks"
    if frameworks_dir.exists():
        # Sign every nested .dylib first (e.g., libEOSSDK-Mac-Shipping.dylib)
        for dylib in sorted(frameworks_dir.rglob("*.dylib")):
            if dylib.is_file() and not dylib.is_symlink():
                run_cmd(["codesign", "--force", "--sign", "-", str(dylib)])
        # Sign every .framework bundle next (e.g., libeosg.macos.template_release.framework)
        for fw in sorted(frameworks_dir.glob("*.framework")):
            if fw.is_dir():
                run_cmd(["codesign", "--force", "--sign", "-", str(fw)])

    # Sign the outer .app bundle cleanly (covers Info.plist, executable, and Resources/packs/*.pck)
    run_cmd(["codesign", "--force", "--sign", "-", str(app_path)])
    run_cmd(["codesign", "--verify", "--deep", "--strict", "--verbose=2", str(app_path)])
    print(f"[build_macos] Ad-hoc code signature verified strictly: {app_path}")


def copy_launch_helper(project_dir: Path, stage_dir: Path) -> None:
    src = project_dir / "Fix_macOS_Launch.command"
    if not src.exists():
        raise FileNotFoundError(f"Required Gatekeeper helper missing: {src}")
    dst = stage_dir / src.name
    # Force pure Unix LF line endings so macOS Terminal executes cleanly even when checked out on Windows
    text = src.read_text(encoding="utf-8").replace("\r\n", "\n").replace("\r", "\n")
    dst.write_text(text, encoding="utf-8", newline="\n")
    if b"\r" in dst.read_bytes():
        raise RuntimeError(f"{dst.name} still contains CR bytes after LF normalization")
    os.chmod(dst, 0o755)
    mode = dst.stat().st_mode
    if os.name != "nt" and not (mode & stat.S_IXUSR):
        raise RuntimeError(f"{dst.name} missing +x executable permission")
    if sys.platform == "darwin":
        run_cmd(["bash", "-n", str(dst)])


def build_macos(args: argparse.Namespace) -> int:
    project_dir = Path(args.project_dir).resolve()
    out_dir = Path(args.out_dir)
    if not out_dir.is_absolute():
        out_dir = (project_dir / out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    godot_bin = Path(args.godot).resolve()
    if not godot_bin.exists():
        raise FileNotFoundError(f"Godot binary not found: {godot_bin}")

    stage_dir = out_dir / MACOS_STAGE_DIR
    if stage_dir.exists():
        shutil.rmtree(stage_dir)
    stage_dir.mkdir(parents=True, exist_ok=True)

    app_path = stage_dir / "CampusFight.app"
    run_cmd([str(godot_bin), "--headless", "--path", str(project_dir), "--export-release", args.preset, str(app_path)], cwd=project_dir)

    if not app_path.exists() or not app_path.is_dir():
        raise RuntimeError(f"Expected macOS .app bundle directory missing: {app_path}")

    resources_dir = app_path / "Contents" / "Resources"
    pck_candidates = sorted(resources_dir.glob("*.pck"))
    if not pck_candidates:
        raise RuntimeError(f"No core .pck found inside {resources_dir}")
    core_pck = pck_candidates[0]
    print(f"[build_macos] Core .pck: {core_pck.name} ({core_pck.stat().st_size / (1024 * 1024):.2f} MB)")
    if not args.allow_missing_eos_creds:
        verify_pck_eos_credentials(core_pck)

    # Verify EOS macOS framework & libEOSSDK-Mac-Shipping.dylib were bundled into Contents/Frameworks
    eos_dylibs = list(app_path.rglob("libEOSSDK-Mac-Shipping.dylib"))
    if not eos_dylibs:
        raise RuntimeError("libEOSSDK-Mac-Shipping.dylib was NOT bundled into CampusFight.app!")
    print(f"[build_macos] Verified bundled EOS SDK: {eos_dylibs[0].relative_to(app_path)}")

    # Verify Universal arm64 + x86_64 Mach-O slices
    verify_universal_macho(app_path)

    # Export all 5 modular asset packs directly into CampusFight.app/Contents/Resources/packs/
    packs_dir = resources_dir / "packs"
    packs_dir.mkdir(parents=True, exist_ok=True)
    pack_meta: list[dict[str, Any]] = []
    for preset_name, pack_filename in MODULAR_PACK_SPECS:
        dest = packs_dir / pack_filename
        run_cmd([str(godot_bin), "--headless", "--path", str(project_dir), "--export-pack", preset_name, str(dest)], cwd=project_dir)
        if not dest.exists():
            raise RuntimeError(f"Expected modular pack missing: {dest}")
        pack_meta.append({
            "filename": pack_filename,
            "sha256": sha256_file(dest),
            "size": dest.stat().st_size,
        })
        print(f"  - Contents/Resources/packs/{pack_filename}: {dest.stat().st_size / (1024 * 1024):.2f} MB")

    # Ad-hoc codesign complete bundle (Frameworks + .app + Resources/packs)
    adhoc_codesign_app(app_path)

    # Copy double-clickable Gatekeeper launch helper next to CampusFight.app
    copy_launch_helper(project_dir, stage_dir)

    # Archive with macOS ditto so symlinks, Mach-O exec permissions, and signatures stay 100% intact
    zip_out = out_dir / MACOS_ZIP_NAME
    if zip_out.exists():
        zip_out.unlink()
    run_cmd(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(stage_dir), str(zip_out)])
    if not zip_out.exists():
        raise RuntimeError(f"Expected macOS zip missing: {zip_out}")

    base_url = (args.release_base_url or "").strip().rstrip("/")
    zip_url = f"{base_url}/{MACOS_ZIP_NAME}" if base_url else MACOS_ZIP_NAME
    meta = {
        "filename": MACOS_ZIP_NAME,
        "url": zip_url,
        "sha256": sha256_file(zip_out),
        "size": zip_out.stat().st_size,
        "modular_packs": pack_meta,
    }
    meta_path = out_dir / "macos_package_meta.json"
    meta_path.write_text(json.dumps(meta, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[build_macos] Archive ready: {zip_out.name} ({zip_out.stat().st_size / (1024 * 1024):.2f} MB)")
    print(f"[build_macos] Metadata written: {meta_path}")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Build Universal macOS modular bundle for Campus Fight")
    p.add_argument("--project-dir", default=".", help="Godot project root")
    p.add_argument("--godot", required=True, help="Path to Godot 4.8 macOS executable")
    p.add_argument("--preset", default="macOS", help="macOS preset name in export_presets.cfg")
    p.add_argument("--out-dir", default="build", help="Output directory")
    p.add_argument("--release-base-url", default="", help="Base URL prefix for artifact download URL")
    p.add_argument("--allow-missing-eos-creds", action="store_true", help="Allow building without local EOS creds")
    return p.parse_args(argv)


if __name__ == "__main__":
    try:
        raise SystemExit(build_macos(parse_args()))
    except Exception as exc:
        print(f"[build_macos] ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
