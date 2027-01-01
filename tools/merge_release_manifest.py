#!/usr/bin/env python3
"""Merge macOS full-package metadata into update_manifest.json before GitHub Release publish."""

from __future__ import annotations

import argparse
import json
from pathlib import Path


def main() -> int:
    p = argparse.ArgumentParser()
    p.add_argument("--manifest", required=True)
    p.add_argument("--macos-meta", required=True)
    args = p.parse_args()

    manifest_path = Path(args.manifest)
    mac_meta_path = Path(args.macos_meta)

    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    mac_meta = json.loads(mac_meta_path.read_text(encoding="utf-8"))

    manifest["full_macos"] = {
        "filename": str(mac_meta.get("filename", "CampusFight_macOS.zip")),
        "url": str(mac_meta.get("url", "")),
        "sha256": str(mac_meta.get("sha256", "")),
        "size": int(mac_meta.get("size", 0)),
    }
    manifest_path.write_text(json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"[merge_release_manifest] Merged full_macos ({manifest['full_macos']['filename']}, {manifest['full_macos']['size']} B) into {manifest_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
