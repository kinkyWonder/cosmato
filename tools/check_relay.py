#!/usr/bin/env python3
"""Exercise Relay rooms on loopback, with separate user data."""
import argparse
from contextlib import ExitStack
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from dev import ROOT, isolated_env


def check(godot: str, layout: str, marker: str = "") -> None:
    marker = marker or ("ORBIT" if layout == "orbit" else "RELAY")
    fixture = marker.lower() + "_room_checks"
    with tempfile.TemporaryDirectory(prefix="cosmato-relay-") as directory, ExitStack() as stack:
        work = Path(directory)
        workers = []
        entry = [godot, "--headless", "--path", str(ROOT), "--script",
                 f"res://tools/{fixture}.gd", "--", f"--{layout}-preview"]
        try:
            for role in ("host", "guest"):
                folder = work / role
                folder.mkdir()
                log = folder / "test.log"
                stream = stack.enter_context(log.open("w", encoding="utf-8"))
                env = isolated_env(folder)
                env["COSMATO_FIXTURE"] = str(work)
                worker = subprocess.Popen(entry + [f"--{role}"], cwd=ROOT, env=env,
                                          stdout=stream, stderr=subprocess.STDOUT)
                workers.append((role, worker, log))
                end = time.monotonic() + 16
                while f"{marker}_{role.upper()}_READY" not in log.read_text(encoding="utf-8", errors="replace"):
                    if worker.poll() is not None or time.monotonic() > end:
                        raise RuntimeError(f"{layout} {role} did not enter the room")
                    time.sleep(0.06)
            for role, worker, log in workers:
                code = worker.wait(timeout=46)
                output = log.read_text(encoding="utf-8", errors="replace")
                if code or f"COSMATO_{marker}_ROOM_OK" not in output or "ERROR:" in output:
                    raise RuntimeError(f"{layout} {role} failed {marker} checks ({code})")
        finally:
            for role, worker, log in workers:
                if worker.poll() is None:
                    worker.terminate()
                    try:
                        worker.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        worker.kill()
                        worker.wait()
                print(f"--- {layout} {role} ---\n{log.read_text(encoding='utf-8', errors='replace')}",
                      end="", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or shutil.which("godot4"))
    only = parser.add_mutually_exclusive_group()
    only.add_argument("--orbit-only", action="store_true")
    args = parser.parse_args()
    if not args.godot:
        parser.error("Pass --godot or put Godot on PATH.")
    check(args.godot, "orbit")
    if not args.orbit_only:
        for profile in ("desktop", "touch"):
            check(args.godot, profile)
        check(args.godot, "desktop", "PATTERN")
