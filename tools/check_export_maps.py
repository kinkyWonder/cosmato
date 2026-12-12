#!/usr/bin/env python3
"""Verify the playable maps in real Godot Windows/Android export artifacts."""

from __future__ import annotations

import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile


SMOKE = Path(__file__).resolve().parent / "maps" / "check_packed_maps.gd"


def unpack_windows(exe: Path, pack: Path) -> None:
    with exe.open("rb") as source, pack.open("wb") as target:
        source.seek(-12, os.SEEK_END)
        footer_offset = source.tell()
        size, tag = struct.unpack("<Q4s", source.read(12))
        if tag != b"GDPC" or not 112 <= size <= footer_offset:
            raise ValueError(f"{exe.name}: missing or invalid embedded Godot PCK")
        source.seek(footer_offset - size)
        if source.read(4) != b"GDPC":
            raise ValueError(f"{exe.name}: embedded Godot PCK did not start as expected")
        source.seek(-4, os.SEEK_CUR)
        while size:
            block = source.read(min(size, 1024 * 1024))
            if not block:
                raise ValueError(f"{exe.name}: truncated embedded Godot PCK")
            target.write(block)
            size -= len(block)


def unpack_android(apk: Path, pack: Path) -> None:
    with zipfile.ZipFile(apk) as source, zipfile.ZipFile(pack, "w") as target:
        for entry in source.infolist():
            if entry.is_dir() or not entry.filename.startswith("assets/"):
                continue
            with source.open(entry) as before, target.open(entry.filename[len("assets/"):], "w") as after:
                shutil.copyfileobj(before, after)
        if "project.binary" not in target.namelist():
            raise ValueError(f"{apk.name}: Godot project not found under assets/")


def verify(godot: str, package: Path) -> None:
    with tempfile.TemporaryDirectory(prefix="cosmato-export-maps-") as tmp:
        work = Path(tmp)
        if package.suffix.lower() == ".exe":
            pack = work / "windows.pck"
            unpack_windows(package, pack)
        elif package.suffix.lower() == ".apk":
            pack = work / "android.zip"
            unpack_android(package, pack)
        elif package.suffix.lower() in {".pck", ".zip"}:
            pack = package
        else:
            raise ValueError(f"Unknown Godot package format: {package.suffix}")
        print(f"Checking packaged maps: {package.name}", flush=True)
        env = dict(os.environ)
        for key in ("XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME"):
            home = work / key
            home.mkdir()
            env[key] = str(home)
        result = subprocess.run(
            [godot, "--headless", "--main-pack", str(pack), "--script", str(SMOKE)],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            cwd=work,
            env=env,
            timeout=50,
        )
        print(result.stdout, end="", flush=True)
        if result.returncode or "ERROR:" in result.stdout or "PACKED_EQUIPMENT_OK" not in result.stdout:
            raise ValueError(f"{package.name}: packed scene did not exit cleanly")
        if result.stdout.count("PACKED_MAP_OK ") != 5:
            raise ValueError(f"{package.name}: expected all five playable arenas")


def main() -> int:
    if len(sys.argv) < 3:
        print(f"Usage: {sys.argv[0]} GODOT PACKAGE [PACKAGE ...]", file=sys.stderr)
        return 2
    godot = shutil.which(sys.argv[1])
    if godot is None:
        print(f"Godot not found: {sys.argv[1]}", file=sys.stderr)
        return 2
    for name in sys.argv[2:]:
        try:
            verify(str(Path(godot).resolve()), Path(name).resolve(strict=True))
        except (OSError, ValueError, zipfile.BadZipFile, subprocess.SubprocessError) as error:
            print(f"Package map verification failed: {error}", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
