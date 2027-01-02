#!/usr/bin/env python3
"""
Modular Multi-Pack Release Builder, Delta Patch Packager & Manifest Generator
for Campus Fight (Godot 4.8 Forward+ D3D12)

Supports:
  - Modular multi-file portable builds (--export-modular):
      build/CampusFight/
        CampusFight.exe               (lean Godot 4.8 Release binary)
        CampusFight.pck               (lightweight core scripts/scenes/UI/shaders/JSON)
        packs/
          01_campus_models.pck        (3D campus architecture & props)
          02_textures_sky.pck         (PBR textures, summer foliage, HDRI skies)
          03_characters_weapons.pck   (rigged characters & weapon GLBs)
        *.dll                         (Epic EOS native runtime DLLs)
        Fix_Multiplayer_Firewall.bat
      -> Packaged cleanly into build/CampusFight_Win64.zip
  - Tiny core delta patches (--export-patch against USTC_Base.pck):
      Because USTC_Base.pck is the lean core CampusFight.pck, gameplay/UI/skill
      updates produce ultra-small patches in seconds!
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path
from typing import Any


MAX_SYNTHETIC_DELTA_BYTES = 20 * 1024 * 1024  # 20 MB QA threshold
PRODUCT_NAME = "Campus Fight"
DEFAULT_PRESET = "Windows Desktop"
DEFAULT_EXE_NAME = "CampusFight.exe"
DEFAULT_ZIP_NAME = "CampusFight_Win64.zip"
DEFAULT_PKG_FOLDER = "CampusFight"
VCRT_RUNTIME_DLLS: tuple[str, ...] = (
    "vcruntime140.dll",
    "vcruntime140_1.dll",
    "msvcp140.dll",
)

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


def find_godot_executable(project_dir: Path, explicit: str | None) -> Path:
    candidates: list[Path] = []
    if explicit:
        candidates.append(Path(explicit))
    env_bin = os.environ.get("GODOT_BIN", "").strip()
    if env_bin:
        candidates.append(Path(env_bin))
    candidates.extend([
        project_dir / "tools" / "godot" / "Godot_v4.8-stable_win64_console.exe",
        project_dir / "tools" / "godot" / "Godot_v4.8-stable_win64.exe",
    ])
    for which_name in ("Godot_v4.8-stable_win64_console.exe", "godot4", "godot"):
        found = shutil.which(which_name)
        if found:
            candidates.append(Path(found))

    for cand in candidates:
        if cand.exists() and cand.is_file():
            return cand.resolve()
    raise FileNotFoundError(
        "Could not locate Godot 4.8 executable. Pass --godot <path> or set GODOT_BIN."
    )


def parse_version_json(project_dir: Path) -> tuple[str, int] | None:
    ver_path = project_dir / "version.json"
    if not ver_path.exists():
        return None
    try:
        data = json.loads(ver_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return None
    if not isinstance(data, dict):
        return None
    version = str(data.get("version", "")).strip().lstrip("vV")
    if not version:
        return None
    raw_code = data.get("version_code")
    version_code = int(raw_code) if isinstance(raw_code, int) and raw_code > 0 else version_to_code(version)
    return version, version_code


def parse_project_version(project_dir: Path) -> tuple[str, int]:
    from_json = parse_version_json(project_dir)
    if from_json is not None:
        return from_json
    cfg_path = project_dir / "scripts" / "core" / "game_config.gd"
    version = "4.3.0"
    version_code = 40300
    if not cfg_path.exists():
        return version, version_code
    text = cfg_path.read_text(encoding="utf-8", errors="replace")
    m_ver = re.search(r'const\s+APP_VERSION\s*:?=?\s*"([^"]+)"', text)
    if m_ver:
        version = m_ver.group(1).strip()
    m_code = re.search(r"const\s+APP_VERSION_CODE\s*:?=?\s*(\d+)", text)
    if m_code:
        version_code = int(m_code.group(1))
    else:
        version_code = version_to_code(version)
    return version, version_code


def version_to_code(version: str) -> int:
    clean = version.strip().lstrip("vV")
    parts = [int(p) for p in re.findall(r"\d+", clean)[:3]]
    while len(parts) < 3:
        parts.append(0)
    return parts[0] * 10000 + parts[1] * 100 + parts[2]


def extract_autoload_paths(project_godot_text: str) -> set[str]:
    paths: set[str] = set()
    in_autoload = False
    for raw_line in project_godot_text.splitlines():
        line = raw_line.strip()
        if not line or line.startswith(";"):
            continue
        if line.startswith("[") and line.endswith("]"):
            in_autoload = line.lower() == "[autoload]"
            continue
        if in_autoload and "=" in line:
            _, val = line.split("=", 1)
            val = val.strip().strip('"').lstrip("*")
            if val.startswith("res://"):
                paths.add(val[len("res://") :])
    return paths


def run_git(project_dir: Path, args: list[str]) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", *args],
        cwd=str(project_dir),
        capture_output=True,
        text=True,
        encoding="utf-8",
        errors="replace",
        check=False,
    )


def inspect_git_diff(project_dir: Path, base_ref: str | None) -> tuple[bool, list[str], str]:
    if not base_ref:
        return False, [], ""

    current_proj = (project_dir / "project.godot").read_text(encoding="utf-8", errors="replace")
    autoload_files = extract_autoload_paths(current_proj)

    base_proj_res = run_git(project_dir, ["show", f"{base_ref}:project.godot"])
    if base_proj_res.returncode == 0:
        autoload_files |= extract_autoload_paths(base_proj_res.stdout)

    diff_res = run_git(project_dir, ["diff", "--name-only", base_ref])
    if diff_res.returncode != 0:
        diff_res = run_git(project_dir, ["diff", "--name-only", f"{base_ref}..HEAD"])

    changed_files: list[str] = []
    if diff_res.returncode == 0:
        changed_files = [
            line.strip().replace("\\", "/")
            for line in diff_res.stdout.splitlines()
            if line.strip()
        ]

    autoload_changed = False
    for fpath in changed_files:
        if fpath == "project.godot" or fpath in autoload_files:
            autoload_changed = True
            break

    log_res = run_git(project_dir, ["log", "--oneline", f"{base_ref}..HEAD", "-n", "20"])
    auto_changelog = log_res.stdout.strip() if log_res.returncode == 0 else ""
    return autoload_changed, changed_files, auto_changelog


def run_godot(godot_bin: Path, project_dir: Path, args: list[str]) -> None:
    cmd = [str(godot_bin), "--headless", "--path", str(project_dir), *args]
    print(f"[build_delta] Running: {' '.join(cmd)}")
    proc = subprocess.run(
        cmd,
        cwd=str(project_dir),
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
        raise RuntimeError(f"Godot command failed (exit={proc.returncode}): {' '.join(cmd)}")


def join_url(base_url: str, filename: str) -> str:
    if not base_url:
        return filename
    return f"{base_url.rstrip('/')}/{filename}"


def make_artifact_entry(path: Path | None, base_url: str, fallback_filename: str = "") -> dict[str, Any]:
    if path is None or not path.exists():
        return {
            "filename": fallback_filename,
            "url": "",
            "sha256": "",
            "size": 0,
        }
    return {
        "filename": path.name,
        "url": join_url(base_url, path.name),
        "sha256": sha256_file(path),
        "size": path.stat().st_size,
    }


def zip_portable_folder(pkg_dir: Path, zip_out: Path) -> Path:
    if zip_out.exists():
        zip_out.unlink()
    parent_root = pkg_dir.parent
    with zipfile.ZipFile(zip_out, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        for file_path in sorted(pkg_dir.rglob("*")):
            if file_path.is_file():
                arcname = file_path.relative_to(parent_root).as_posix()
                zf.write(file_path, arcname)
    return zip_out


def verify_pck_eos_credentials(pck_path: Path) -> None:
    """Verify data/eos_credentials.local.json inside a Godot .pck has zero BOM and valid ASCII tokens."""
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
        print(f"[build_delta] Note: {pck_path.name} does not contain data/eos_credentials.local.json")
        return
    if raw_creds.startswith(b"\xef\xbb\xbf"):
        raise RuntimeError(f"{pck_path.name}: data/eos_credentials.local.json starts with a UTF-8 BOM!")
    parsed = json.loads(raw_creds.decode("utf-8"))
    if not isinstance(parsed, dict):
        raise RuntimeError(f"{pck_path.name}: data/eos_credentials.local.json is not a JSON object")
    for field in ("product_id", "sandbox_id", "deployment_id", "client_id", "client_secret"):
        val = str(parsed.get(field, ""))
        if not val or len(val) < 16:
            raise RuntimeError(f"{pck_path.name}: EOS field '{field}' is missing or too short (len={len(val)})")
        if any(ord(ch) < 0x21 or ord(ch) > 0x7E for ch in val):
            raise RuntimeError(f"{pck_path.name}: EOS field '{field}' contains invalid/non-ASCII/BOM character!")
    enc_key = str(parsed.get("encryption_key", ""))
    if enc_key and any(ord(ch) < 0x21 or ord(ch) > 0x7E for ch in enc_key):
        raise RuntimeError(f"{pck_path.name}: EOS field 'encryption_key' contains invalid/non-ASCII/BOM character!")
    print(f"[build_delta] Verified clean BOM-free EOS credentials inside {pck_path.name} (5/5 fields valid ASCII)")


def validate_from_base_path(
    from_base: str | None,
    project_dir: Path,
    out_dir: Path,
    export_modular: bool,
) -> Path | None:
    if not from_base:
        return None
    raw_path = Path(from_base)
    base_pck_path = raw_path.resolve() if raw_path.is_absolute() else (project_dir / raw_path).resolve()
    if export_modular:
        pkg_dir = (out_dir / DEFAULT_PKG_FOLDER).resolve()
        if base_pck_path == pkg_dir or pkg_dir in base_pck_path.parents:
            raise ValueError(
                f"--from-base ({base_pck_path}) points inside modular output directory ({pkg_dir}), "
                f"which is wiped by shutil.rmtree during --export-modular; copy the baseline .pck outside {pkg_dir} first."
            )
    if not base_pck_path.exists():
        raise FileNotFoundError(f"Baseline .pck not found: {base_pck_path}")
    return base_pck_path


def embed_win32_exe_icon(exe_path: Path, ico_path: Path) -> None:
    """Stamp app_icon.ico into Windows PE RT_GROUP_ICON ('GODOT_ICON' & #1) via Win32 UpdateResourceW.

    Godot 4.8's native PE resource writer can omit the named 'GODOT_ICON' group resource when
    exporting headlessly without rcedit, causing DisplayServerWindows's LoadIconW(hInstance,
    "GODOT_ICON") to fall back to the generic blank IDI_APPLICATION taskbar icon once launched.
    """
    if os.name != "nt" or not exe_path.exists() or not ico_path.exists():
        return
    import ctypes
    from ctypes import wintypes

    raw = ico_path.read_bytes()
    if len(raw) < 6:
        raise RuntimeError(f"Invalid ICO file (too short): {ico_path}")
    reserved, ico_type, count = struct.unpack_from("<HHH", raw, 0)
    if reserved != 0 or ico_type != 1 or count <= 0:
        raise RuntimeError(f"Invalid ICO header in {ico_path}")

    rt_icon = ctypes.c_void_p(3)         # RT_ICON
    rt_group_icon = ctypes.c_void_p(14)  # RT_GROUP_ICON
    lang_en_us = 0x0409

    k32 = ctypes.windll.kernel32
    k32.BeginUpdateResourceW.argtypes = [wintypes.LPCWSTR, wintypes.BOOL]
    k32.BeginUpdateResourceW.restype = wintypes.HANDLE
    k32.UpdateResourceW.argtypes = [
        wintypes.HANDLE,
        ctypes.c_void_p,
        ctypes.c_void_p,
        wintypes.WORD,
        ctypes.c_void_p,
        wintypes.DWORD,
    ]
    k32.UpdateResourceW.restype = wintypes.BOOL
    k32.EndUpdateResourceW.argtypes = [wintypes.HANDLE, wintypes.BOOL]
    k32.EndUpdateResourceW.restype = wintypes.BOOL

    entries: list[tuple[bytes, bytes, int]] = []
    for idx in range(count):
        w, h, color_cnt, res_b, planes, bpp, img_size, img_ofs = struct.unpack_from(
            "<BBBBHHII", raw, 6 + idx * 16
        )
        img_bytes = raw[img_ofs : img_ofs + img_size]
        icon_id = idx + 1
        # GRPICONDIRENTRY (14 bytes: same header as ICONDIRENTRY, with uint16 nID instead of uint32 dwImageOffset)
        grp_entry = struct.pack(
            "<BBBBHHIH", w, h, color_cnt, res_b, planes or 1, bpp or 32, img_size, icon_id
        )
        entries.append((grp_entry, img_bytes, icon_id))

    grp_blob = struct.pack("<HHH", 0, 1, len(entries)) + b"".join(e[0] for e in entries)

    h_upd = k32.BeginUpdateResourceW(str(exe_path), False)
    if not h_upd:
        raise RuntimeError(f"BeginUpdateResourceW failed for {exe_path} (err={ctypes.GetLastError()})")
    try:
        for _grp_e, img_bytes, icon_id in entries:
            buf = ctypes.create_string_buffer(img_bytes, len(img_bytes))
            ok = k32.UpdateResourceW(h_upd, rt_icon, ctypes.c_void_p(icon_id), lang_en_us, buf, len(img_bytes))
            if not ok:
                raise RuntimeError(f"UpdateResourceW(RT_ICON #{icon_id}) failed (err={ctypes.GetLastError()})")
        grp_buf = ctypes.create_string_buffer(grp_blob, len(grp_blob))
        # Stamp BOTH "GODOT_ICON" (used by Godot 4 DisplayServerWindows LoadIconW) and #1 (Windows Explorer default)
        if not k32.UpdateResourceW(h_upd, rt_group_icon, ctypes.c_wchar_p("GODOT_ICON"), lang_en_us, grp_buf, len(grp_blob)):
            raise RuntimeError(f"UpdateResourceW(GODOT_ICON) failed (err={ctypes.GetLastError()})")
        if not k32.UpdateResourceW(h_upd, rt_group_icon, ctypes.c_void_p(1), lang_en_us, grp_buf, len(grp_blob)):
            raise RuntimeError(f"UpdateResourceW(RT_GROUP_ICON #1) failed (err={ctypes.GetLastError()})")
    except Exception:
        k32.EndUpdateResourceW(h_upd, True)
        raise
    if not k32.EndUpdateResourceW(h_upd, False):
        raise RuntimeError(f"EndUpdateResourceW failed for {exe_path} (err={ctypes.GetLastError()})")
    print(f"[build_delta] Embedded Win32 PE icon ({len(entries)} sizes -> GODOT_ICON & #1): {exe_path.name}")


def bundle_vcrt_runtime_dlls(pkg_dir: Path) -> list[str]:
    """Copy app-local Visual C++ 2015-2022 runtime DLLs required by EOSSDK-Win64-Shipping.dll."""
    bundled: list[str] = []
    if os.name != "nt":
        return bundled
    sys_root = Path(os.environ.get("SystemRoot", r"C:\Windows"))
    sys32 = sys_root / "System32"
    for dll_name in VCRT_RUNTIME_DLLS:
        src = sys32 / dll_name
        if src.exists() and src.is_file():
            shutil.copy2(src, pkg_dir / dll_name)
            bundled.append(dll_name)
    return bundled


def build_modular_folder(
    godot_bin: Path,
    project_dir: Path,
    out_dir: Path,
    core_preset: str,
) -> tuple[Path, Path, list[Path]]:
    pkg_dir = out_dir / DEFAULT_PKG_FOLDER
    packs_dir = pkg_dir / "packs"
    if pkg_dir.exists():
        shutil.rmtree(pkg_dir)
    packs_dir.mkdir(parents=True, exist_ok=True)

    exe_path = pkg_dir / DEFAULT_EXE_NAME
    run_godot(godot_bin, project_dir, ["--export-release", core_preset, str(exe_path)])
    if not exe_path.exists():
        raise RuntimeError(f"Expected modular exe missing: {exe_path}")
    embed_win32_exe_icon(exe_path, project_dir / "assets" / "ui" / "app_icon.ico")
    core_pck_path = pkg_dir / "CampusFight.pck"
    if not core_pck_path.exists():
        raise RuntimeError(f"Expected core pack missing: {core_pck_path}")
    verify_pck_eos_credentials(core_pck_path)

    pack_paths: list[Path] = []
    for preset_name, pack_filename in MODULAR_PACK_SPECS:
        dest = packs_dir / pack_filename
        run_godot(godot_bin, project_dir, ["--export-pack", preset_name, str(dest)])
        if not dest.exists():
            raise RuntimeError(f"Expected asset pack missing: {dest}")
        pack_paths.append(dest)

    bundled_vcrt = bundle_vcrt_runtime_dlls(pkg_dir)
    if bundled_vcrt:
        print(f"[build_delta] Bundled VC++ runtime DLLs: {', '.join(bundled_vcrt)}")

    fw_bat = project_dir / "Fix_Multiplayer_Firewall.bat"
    if fw_bat.exists():
        shutil.copy2(fw_bat, pkg_dir / fw_bat.name)

    zip_path = zip_portable_folder(pkg_dir, out_dir / DEFAULT_ZIP_NAME)
    print(f"[build_delta] Modular folder ready: {pkg_dir}")
    print(f"  - {exe_path.name}: {exe_path.stat().st_size / (1024 * 1024):.2f} MB")
    print(f"  - {core_pck_path.name}: {core_pck_path.stat().st_size / (1024 * 1024):.2f} MB")
    for pp in pack_paths:
        print(f"  - packs/{pp.name}: {pp.stat().st_size / (1024 * 1024):.2f} MB")
    print(f"  - Archive: {zip_path.name} ({zip_path.stat().st_size / (1024 * 1024):.2f} MB)")
    return pkg_dir, zip_path, pack_paths


def build_delta(args: argparse.Namespace) -> int:
    project_dir = Path(args.project_dir).resolve()
    out_dir = Path(args.out_dir)
    if not out_dir.is_absolute():
        out_dir = (project_dir / out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    # Validate --from-base BEFORE build_modular_folder() calls shutil.rmtree(out_dir / "CampusFight")
    base_pck_path = validate_from_base_path(args.from_base, project_dir, out_dir, bool(args.export_modular))

    godot_bin = find_godot_executable(project_dir, args.godot)
    default_ver, default_code = parse_project_version(project_dir)

    version = (args.version or default_ver).strip().lstrip("vV")
    if args.version_code is not None:
        version_code = args.version_code
    elif args.version:
        version_code = version_to_code(version)
    else:
        version_code = default_code
    base_url = (args.release_base_url or "").strip()

    autoload_changed, changed_files, git_changelog = inspect_git_diff(project_dir, args.base_ref)
    if args.require_autoload_changed:
        autoload_changed = True

    changelog = ""
    if args.changelog_file:
        changelog = Path(args.changelog_file).read_text(encoding="utf-8", errors="replace").strip()
    elif args.changelog:
        changelog = args.changelog.strip()
    elif git_changelog:
        changelog = git_changelog
    else:
        changelog = f"{PRODUCT_NAME} v{version}"

    full_pkg_path: Path | None = None
    modular_pack_paths: list[Path] = []
    exported_base_pck = out_dir / "USTC_Base.pck"

    if args.export_modular:
        pkg_dir, zip_path, modular_pack_paths = build_modular_folder(
            godot_bin, project_dir, out_dir, args.preset
        )
        full_pkg_path = zip_path
        # Core CampusFight.pck IS the exact lean baseline pack for fast future delta patches!
        shutil.copy2(pkg_dir / "CampusFight.pck", exported_base_pck)
    elif args.export_full_exe:
        exe_out = out_dir / DEFAULT_EXE_NAME
        run_godot(godot_bin, project_dir, ["--export-release", args.preset, str(exe_out)])
        embed_win32_exe_icon(exe_out, project_dir / "assets" / "ui" / "app_icon.ico")
        full_pkg_path = exe_out
    elif args.full_exe:
        cand_exe = Path(args.full_exe)
        if not cand_exe.is_absolute():
            cand_exe = (project_dir / cand_exe).resolve()
        if cand_exe.exists():
            full_pkg_path = cand_exe
    else:
        default_zip = out_dir / DEFAULT_ZIP_NAME
        if default_zip.exists():
            full_pkg_path = default_zip

    if not args.export_modular and (
        args.export_base or args.export_base_only or (args.synthetic_delta_test and base_pck_path is None)
    ):
        run_godot(godot_bin, project_dir, ["--export-pack", args.preset, str(exported_base_pck)])
        if base_pck_path is None:
            base_pck_path = exported_base_pck
    elif args.export_modular and base_pck_path is None and exported_base_pck.exists():
        base_pck_path = exported_base_pck

    patch_pck_path: Path | None = None
    synthetic_probe_file: Path | None = None
    should_export_patch = (
        not args.export_base_only
        and base_pck_path is not None
        and (bool(args.from_base) or bool(args.synthetic_delta_test))
    )
    try:
        if should_export_patch:
            patch_pck_path = out_dir / f"patch_{version}.pck"
            if args.synthetic_delta_test:
                synthetic_probe_file = project_dir / "delta_probe_qa.json"
                synthetic_probe_file.write_text(
                    json.dumps(
                        {
                            "synthetic_qa": True,
                            "version": version,
                            "version_code": version_code,
                        },
                        indent=2,
                    ),
                    encoding="utf-8",
                )
                if "delta_probe_qa.json" not in changed_files:
                    changed_files.append("delta_probe_qa.json")

            run_godot(
                godot_bin,
                project_dir,
                [
                    "--export-patch",
                    args.preset,
                    str(patch_pck_path),
                    "--patches",
                    str(base_pck_path),
                ],
            )
            if not patch_pck_path.exists():
                raise RuntimeError(f"Expected patch pack was not created: {patch_pck_path}")
            patch_size = patch_pck_path.stat().st_size
            if args.synthetic_delta_test:
                if patch_size <= 0:
                    raise RuntimeError("Synthetic delta patch is empty (0 bytes).")
                if patch_size >= MAX_SYNTHETIC_DELTA_BYTES:
                    raise RuntimeError(
                        f"Synthetic delta patch {patch_size} bytes exceeds {MAX_SYNTHETIC_DELTA_BYTES} bytes!"
                    )
                print(
                    f"[build_delta] Synthetic delta QA passed: {patch_pck_path.name} = {patch_size} bytes (< 20 MB)"
                )
    finally:
        if synthetic_probe_file is not None and synthetic_probe_file.exists():
            synthetic_probe_file.unlink()

    requires_full_exe = bool(args.require_full_exe or autoload_changed or patch_pck_path is None)

    manifest: dict[str, Any] = {
        "schema_version": 2,
        "product": PRODUCT_NAME,
        "version": version,
        "version_code": version_code,
        "min_base_version": args.min_base_version,
        "requires_full_exe": requires_full_exe,
        "autoload_changed": autoload_changed,
        "patch_pck": make_artifact_entry(
            patch_pck_path, base_url, fallback_filename=f"patch_{version}.pck" if patch_pck_path else ""
        ),
        "full_exe": make_artifact_entry(full_pkg_path, base_url, fallback_filename=DEFAULT_ZIP_NAME),
        "modular_packs": [
            {
                "filename": pp.name,
                "sha256": sha256_file(pp),
                "size": pp.stat().st_size,
            }
            for pp in modular_pack_paths
        ],
        "changed_files": changed_files,
        "changelog": changelog,
    }

    manifest_path = out_dir / "update_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(f"[build_delta] Manifest written: {manifest_path}")
    print(
        f"[build_delta] version={version} ({version_code}), autoload_changed={autoload_changed}, requires_full_exe={requires_full_exe}"
    )
    if patch_pck_path and patch_pck_path.exists():
        print(f"[build_delta] patch_pck={patch_pck_path} ({patch_pck_path.stat().st_size} B)")
    if full_pkg_path and full_pkg_path.exists():
        print(f"[build_delta] full_pkg={full_pkg_path} ({full_pkg_path.stat().st_size} B)")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Build Campus Fight modular multi-pack release & delta .pck patch")
    p.add_argument("--project-dir", default=".", help="Path to Godot project root")
    p.add_argument("--godot", default=None, help="Path to Godot 4.8 console executable")
    p.add_argument("--preset", default=DEFAULT_PRESET, help="Core export preset name in export_presets.cfg")
    p.add_argument("--version", default=None, help="Release semver (e.g. 4.3.0)")
    p.add_argument("--version-code", type=int, default=None, help="Monotonic integer version code")
    p.add_argument("--min-base-version", default="4.4.2", help="Minimum base version compatible with delta")
    p.add_argument("--out-dir", default="build", help="Output directory for packs & update_manifest.json")
    p.add_argument("--from-base", default=None, help="Path to baseline USTC_Base.pck for --export-patch")
    p.add_argument("--export-modular", action="store_true", help="Export full modular CampusFight/ folder + packs/*.pck + CampusFight_Win64.zip")
    p.add_argument("--export-base", action="store_true", help="Export lean core USTC_Base.pck into --out-dir")
    p.add_argument("--export-base-only", action="store_true", help="Only export USTC_Base.pck (no patch)")
    p.add_argument("--export-full-exe", action="store_true", help="Export single core exe")
    p.add_argument("--full-exe", default=None, help="Existing package path to hash into manifest")
    p.add_argument("--base-ref", default=None, help="Baseline git tag/commit to detect autoload/project.godot diffs")
    p.add_argument("--release-base-url", default="", help="Base URL prefix for artifact download URLs")
    p.add_argument("--changelog", default="", help="Release changelog text")
    p.add_argument("--changelog-file", default=None, help="Path to UTF-8 changelog file")
    p.add_argument("--require-full-exe", action="store_true", help="Force requires_full_exe=true")
    p.add_argument("--require-autoload-changed", action="store_true", help="Force autoload_changed=true")
    p.add_argument(
        "--synthetic-delta-test",
        action="store_true",
        help="Run a self-contained delta pack QA check against baseline .pck and verify size < 20 MB",
    )
    return p.parse_args(argv)


if __name__ == "__main__":
    try:
        raise SystemExit(build_delta(parse_args()))
    except Exception as exc:
        print(f"[build_delta] ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
