#!/usr/bin/env python3
"""Deterministic single-file bundler for Enesehs's Windows Optimizer.

Produces byte-for-byte identical output to scripts/build.ps1:
  - Concatenates src/*.ps1 in sorted order with #region/#endregion markers
  - Normalizes LF line endings and verifies pure 7-bit ASCII (PS 5.1 safe for both irm|iex and -File)
  - Writes releases/Enesehs-Windows-Optimizer-v<Version>.ps1 and .sha256
  - Supports --check for CI build-drift verification
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parent.parent
SRC_DIR = REPO_ROOT / "src"
RELEASES_DIR = REPO_ROOT / "releases"


def read_version(bootstrap_path: Path) -> str:
    content = bootstrap_path.read_text(encoding="utf-8")
    match = re.search(r'^\$Script:Version\s*=\s*"([^"]+)"', content, re.MULTILINE)
    if not match:
        raise RuntimeError(f"Could not find $Script:Version in {bootstrap_path}")
    return match.group(1)


def build_bundle_text(version: str, module_paths: list[Path]) -> str:
    header = "\n".join(
        [
            "# ==============================================================================",
            f"# Enesehs's Windows Optimizer v{version}",
            "# Auto-generated single-file distribution from src/*.ps1",
            "# Repository: https://github.com/enesehs/enesehs-windows-optimizer",
            "# License:    MIT License",
            "# DO NOT EDIT DIRECTLY - edit src/*.ps1 and run scripts/build.ps1 or scripts/build.py",
            "# ==============================================================================",
        ]
    )

    parts = [header]
    for mod in module_paths:
        raw = mod.read_text(encoding="utf-8").replace("\r\n", "\n").replace("\r", "\n")
        non_ascii = [(i + 1, ch) for i, ch in enumerate(raw) if ord(ch) > 127]
        if non_ascii:
            pos, ch = non_ascii[0]
            raise RuntimeError(
                f"Non-ASCII character U+{ord(ch):04X} found in {mod.name} at offset {pos}. "
                "Keep src/*.ps1 pure 7-bit ASCII for PowerShell 5.1 compatibility."
            )
        body = raw.rstrip("\n")
        parts.append(f"\n#region {mod.name}\n{body}\n#endregion {mod.name}")

    return "\n".join(parts) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Build single-file Enesehs Windows Optimizer release.")
    parser.add_argument("--check", action="store_true", help="Verify release artifact matches src/ without modifying files.")
    args = parser.parse_args()

    module_paths = sorted(SRC_DIR.glob("*.ps1"), key=lambda p: p.name)
    if not module_paths:
        print(f"ERROR: No .ps1 modules found in {SRC_DIR}", file=sys.stderr)
        return 1

    version = read_version(module_paths[0])
    out_name = f"Enesehs-Windows-Optimizer-v{version}.ps1"
    out_path = RELEASES_DIR / out_name
    sha_path = RELEASES_DIR / f"{out_name}.sha256"

    bundle_text = build_bundle_text(version, module_paths)
    bundle_bytes = bundle_text.encode("utf-8")
    digest = hashlib.sha256(bundle_bytes).hexdigest()
    sha_text = f"{digest}  {out_name}\n"

    if args.check:
        if not out_path.exists():
            print(f"DRIFT: Missing built artifact {out_path}", file=sys.stderr)
            return 1
        actual_bytes = out_path.read_bytes()
        if actual_bytes != bundle_bytes:
            print(f"DRIFT: {out_path} does not match src/*.ps1. Run scripts/build.py or scripts/build.ps1.", file=sys.stderr)
            return 1
        if not sha_path.exists() or sha_path.read_text(encoding="utf-8") != sha_text:
            print(f"DRIFT: {sha_path} does not match computed SHA-256.", file=sys.stderr)
            return 1
        print(f"OK: {out_name} matches src/*.ps1 ({len(module_paths)} modules, {len(bundle_bytes)} bytes, sha256={digest[:12]}...)")
        return 0

    RELEASES_DIR.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bundle_bytes)
    sha_path.write_bytes(sha_text.encode("utf-8"))
    print(f"Built {out_path.relative_to(REPO_ROOT)} ({len(module_paths)} modules, {len(bundle_bytes)} bytes)")
    print(f"SHA256: {digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
