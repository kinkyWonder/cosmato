#!/usr/bin/env python3
"""Exercise the actual create-server dialog and LAN and direct-IP joins."""
import argparse
from contextlib import ExitStack
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from dev import ROOT, isolated_env

SUCCESS = "COSMATO_SERVER_ROOM_OK"


def run_fixture(godot, map_id, work, touch=False):
    entry = [godot, "--headless", "--path", str(ROOT), "--script",
             "res://tools/server_room_checks.gd", "--", f"--{map_id}"]
    entry.append("--touch-preview" if touch else "--desktop-preview")
    with ExitStack() as stack:
        processes = {}
        logs = {}

        def start(role, flags):
            folder = work / role
            folder.mkdir(parents=True)
            log = folder / "test.log"
            stream = stack.enter_context(log.open("w", encoding="utf-8"))
            p = subprocess.Popen(entry + flags, cwd=ROOT, env=isolated_env(folder),
                                 stdout=stream, stderr=subprocess.STDOUT)
            processes[role], logs[role] = p, log

        def log_text(role):
            return logs[role].read_text(encoding="utf-8", errors="replace")

        def wait_marker(role, marker, seconds=17):
            until = time.monotonic() + seconds
            while time.monotonic() < until:
                if marker in log_text(role):
                    return
                if processes[role].poll() is not None:
                    break
                time.sleep(0.08)
            raise RuntimeError(f"{map_id}: {role} did not reach {marker}")

        try:
            start("host", ["--host"])
            wait_marker("host", "HOST_READY")
            start("lan", [])
            wait_marker("lan", "GUEST_READY")
            start("direct", ["--direct"])
            wait_marker("host", "ROOM_FULL")
            start("overflow", ["--full"])
            for role, proc in processes.items():
                status = proc.wait(timeout=20)
                output = log_text(role)
                if status or SUCCESS not in output or "SCRIPT ERROR:" in output:
                    raise RuntimeError(f"{map_id}: {role} did not complete (status {status})")
        finally:
            for role, proc in processes.items():
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait()
                print(f"--- {map_id}: {role} ---\n{log_text(role)}", end="", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or shutil.which("godot4"))
    parser.add_argument("--touch-preview", action="store_true", help="Enable phone controls on every peer")
    parser.add_argument("--maps", nargs="+", choices=("cafeteria_har", "zenith", "rift", "parcel", "lagoon"),
                        default=("cafeteria_har", "zenith", "rift", "parcel", "lagoon"))
    args = parser.parse_args()
    if not args.godot:
        parser.error("Pass --godot or put Godot on PATH.")
    with tempfile.TemporaryDirectory(prefix="cosmato-rooms-") as directory:
        for map_id in args.maps:
            run_fixture(args.godot, map_id, Path(directory) / map_id, args.touch_preview)
