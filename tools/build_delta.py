#!/usr/bin/env python3
"""
Delta Patch Packager & Manifest Generator for USTC: BREACH (Godot 4.8)

Wraps Godot 4.8 CLI:
  - --export-pack "Windows Desktop" <USTC_Base.pck>
  - --export-patch "Windows Desktop" <patch_<ver>.pck> --patches <base.pck>
  - --export-release "Windows Desktop" <USTC_Campus_Combat.exe> (optional)

Also compares `project.godot` and all `[autoload]` scripts against a baseline git ref
to automatically flag `autoload_changed: true` & `requires_full_exe: true`, and
produces `update_manifest.json` with SHA-256 checksums and byte sizes.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any


MAX_SYNTHETIC_DELTA_BYTES = 20 * 1024 * 1024  # 20 MB QA threshold
PRODUCT_NAME = "USTC: BREACH"
DEFAULT_PRESET = "Windows Desktop"
DEFAULT_EXE_NAME = "USTC_Campus_Combat.exe"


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
    version = "4.0.0"
    version_code = 40000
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

    # Check both committed diff and uncommitted working tree edits against base_ref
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


def build_delta(args: argparse.Namespace) -> int:
    project_dir = Path(args.project_dir).resolve()
    out_dir = Path(args.out_dir)
    if not out_dir.is_absolute():
        out_dir = (project_dir / out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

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
        changelog = f"USTC: BREACH v{version}"

    # Optional full .exe export
    full_exe_path: Path | None = None
    if args.export_full_exe:
        full_exe_path = out_dir / DEFAULT_EXE_NAME
        run_godot(godot_bin, project_dir, ["--export-release", args.preset, str(full_exe_path)])
    elif args.full_exe:
        cand_exe = Path(args.full_exe)
        if not cand_exe.is_absolute():
            cand_exe = (project_dir / cand_exe).resolve()
        if cand_exe.exists():
            full_exe_path = cand_exe
    else:
        default_exe = out_dir / DEFAULT_EXE_NAME
        if default_exe.exists():
            full_exe_path = default_exe

    base_pck_path: Path | None = None
    if args.from_base:
        base_pck_path = Path(args.from_base)
        if not base_pck_path.is_absolute():
            base_pck_path = (project_dir / base_pck_path).resolve()
        if not base_pck_path.exists():
            raise FileNotFoundError(f"Baseline .pck not found: {base_pck_path}")

    # Export baseline pack if requested (or needed for synthetic delta QA)
    exported_base_pck = out_dir / "USTC_Base.pck"
    if args.export_base or args.export_base_only or (args.synthetic_delta_test and base_pck_path is None):
        run_godot(godot_bin, project_dir, ["--export-pack", args.preset, str(exported_base_pck)])
        if base_pck_path is None:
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
                # Create a tiny valid JSON asset (included by export_presets.cfg include_filter="*.json")
                # so --export-patch produces a non-empty delta even on a clean working tree.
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
        "schema_version": 1,
        "product": PRODUCT_NAME,
        "version": version,
        "version_code": version_code,
        "min_base_version": args.min_base_version,
        "requires_full_exe": requires_full_exe,
        "autoload_changed": autoload_changed,
        "patch_pck": make_artifact_entry(
            patch_pck_path, base_url, fallback_filename=f"patch_{version}.pck" if patch_pck_path else ""
        ),
        "full_exe": make_artifact_entry(full_exe_path, base_url, fallback_filename=DEFAULT_EXE_NAME),
        "changed_files": changed_files,
        "changelog": changelog,
    }

    manifest_path = out_dir / "update_manifest.json"
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print(f"[build_delta] Manifest written: {manifest_path}")
    print(f"[build_delta] version={version} ({version_code}), autoload_changed={autoload_changed}, requires_full_exe={requires_full_exe}")
    if patch_pck_path and patch_pck_path.exists():
        print(f"[build_delta] patch_pck={patch_pck_path} ({patch_pck_path.stat().st_size} B)")
    if full_exe_path and full_exe_path.exists():
        print(f"[build_delta] full_exe={full_exe_path} ({full_exe_path.stat().st_size} B)")
    return 0


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Build Godot 4.8 delta .pck patch and update_manifest.json")
    p.add_argument("--project-dir", default=".", help="Path to Godot project root")
    p.add_argument("--godot", default=None, help="Path to Godot 4.8 console executable")
    p.add_argument("--preset", default=DEFAULT_PRESET, help="Export preset name in export_presets.cfg")
    p.add_argument("--version", default=None, help="Release semver (e.g. 4.0.1)")
    p.add_argument("--version-code", type=int, default=None, help="Monotonic integer version code")
    p.add_argument("--min-base-version", default="4.0.0", help="Minimum base .exe version compatible with delta")
    p.add_argument("--out-dir", default="build", help="Output directory for packs & update_manifest.json")
    p.add_argument("--from-base", default=None, help="Path to baseline USTC_Base.pck for --export-patch")
    p.add_argument("--export-base", action="store_true", help="Export USTC_Base.pck into --out-dir")
    p.add_argument("--export-base-only", action="store_true", help="Only export USTC_Base.pck (no patch)")
    p.add_argument("--export-full-exe", action="store_true", help="Also export standalone USTC_Campus_Combat.exe")
    p.add_argument("--full-exe", default=None, help="Existing standalone .exe path to hash into manifest")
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
