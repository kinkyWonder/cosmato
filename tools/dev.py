#!/usr/bin/env python3
"""Shared RoomLink developer entry point (Windows, Linux and macOS)."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "tools"
OUTPUTS = {
    "windows": ("--export-release", "Windows Desktop", "RoomLink.exe"),
    "android": ("--export-debug", "Android", "RoomLink-android-debug.apk"),
}


def isolated_env(location):
    env = os.environ.copy()
    for key in ("APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        path = location / key
        path.mkdir(parents=True, exist_ok=True)
        env[key] = str(path)
    if sys.platform == "darwin":
        env["HOME"] = str(location)
    return env


def run(cmd, *, env=None, capture=False, timeout=None):
    result = subprocess.run(
        cmd, cwd=ROOT, env=env, encoding="utf-8", errors="replace", timeout=timeout,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.STDOUT if capture else None,
    )
    if capture:
        print(result.stdout, end="")
    if result.returncode or (capture and "SCRIPT ERROR:" in result.stdout):
        raise SystemExit(result.returncode or 1)
    return result.stdout


def smoke(base, network):
    with tempfile.TemporaryDirectory(prefix="roomlink-check-") as tmp:
        location = Path(tmp)
        desktop = isolated_env(location / "pc")
        phone = isolated_env(location / "phone")
        run(base + ["--headless", "--editor", "--import"], env=desktop, capture=True, timeout=120)
        entry = base + ["--headless", "--script", str(TOOLS / "dev_checks.gd"), "--"]
        for env, args in [(desktop, ["--desktop-preview"]), (phone, ["--touch-preview"])]:
            if "ROOMLINK_CHECK_OK" not in run(entry + args, env=env, capture=True, timeout=30):
                raise SystemExit("Smoke check did not reach completion")
        if not network:
            return
        print("Checking direct PC ↔ touch-preview connection on loopback (UDP 7000/7001).", flush=True)
        log_path = location / "host.log"
        with log_path.open("w", encoding="utf-8") as log:
            host = subprocess.Popen(entry + ["--desktop-preview", "--host"], cwd=ROOT, env=desktop, stdout=log, stderr=subprocess.STDOUT)
            try:
                for _ in range(100):
                    if "HOST_READY" in log_path.read_text(encoding="utf-8", errors="replace"):
                        break
                    if host.poll() is not None:
                        raise SystemExit("Host did not start; check that UDP 7000/7001 are free.")
                    time.sleep(0.1)
                else:
                    raise SystemExit("Host did not become ready.")
                guest_log = run(entry + ["--touch-preview", "--guest"], env=phone, capture=True, timeout=35)
                if host.wait(timeout=10) or "ROOMLINK_CHECK_OK" not in guest_log:
                    raise SystemExit("Pair smoke check failed.")
                host_log = log_path.read_text(encoding="utf-8", errors="replace")
                if "SCRIPT ERROR:" in host_log or "ROOMLINK_CHECK_OK" not in host_log:
                    raise SystemExit("Host smoke check did not reach completion.")
            finally:
                if host.poll() is None:
                    host.terminate()
                    try:
                        host.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        host.kill()
                        host.wait()
                print(log_path.read_text(encoding="utf-8", errors="replace"), end="")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN"), help="path to the Godot editor binary")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("pc", help="start the desktop game")
    commands.add_parser("phone", help="preview the phone layout with mouse-as-touch on desktop")
    check = commands.add_parser("check", help="import and smoke-test both layouts; optionally test a two-peer room")
    check.add_argument("--network", action="store_true", help="also open a local test room; UDP 7000/7001 must be free")
    build = commands.add_parser("build", help="export builds with the installed Godot templates and Android SDK")
    build.add_argument("target", choices=["all", *OUTPUTS])
    args = parser.parse_args()
    godot = args.godot or shutil.which("godot") or shutil.which("godot4")
    if not godot:
        parser.error("Godot editor not found; supply --godot or set GODOT_BIN")
    godot = shutil.which(godot) or str(Path(godot).expanduser().resolve())
    binary = Path(godot)
    if os.name == "nt" and args.command in {"check", "build"} and not binary.stem.endswith("_console"):
        console = binary.with_name(binary.stem + "_console" + binary.suffix)
        if console.is_file():
            godot = str(console)
    base = [godot, "--path", str(ROOT)]
    if args.command == "check":
        smoke(base, args.network)
    elif args.command == "build":
        run(base + ["--headless", "--editor", "--import"], capture=True, timeout=120)
        folder = ROOT / "build"
        folder.mkdir(exist_ok=True)
        for key in OUTPUTS if args.target == "all" else [args.target]:
            mode, preset, name = OUTPUTS[key]
            output = folder / name
            output.unlink(missing_ok=True)
            run(base + ["--headless", mode, preset, str(output)], capture=True, timeout=240)
            if not output.is_file() or output.stat().st_size == 0:
                raise SystemExit(f"Godot did not create {output}")
            print(f"Built {output}")
    else:
        if not (ROOT / ".godot" / "imported").is_dir():
            run(base + ["--headless", "--editor", "--import"], capture=True, timeout=120)
        extra = ["--resolution", "1000x450", "--", "--touch-preview"] if args.command == "phone" else ["--", "--desktop-preview"]
        run(base + extra)


if __name__ == "__main__":
    try:
        main()
    except (OSError, subprocess.TimeoutExpired) as error:
        raise SystemExit(str(error)) from error
