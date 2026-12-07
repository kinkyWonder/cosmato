#!/usr/bin/env python3
"""Exercise a complete 2v2 room: real host UI and three direct-IP guests."""
import argparse
from contextlib import ExitStack
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from dev import ROOT, isolated_env


def check(godot: str) -> None:
    with tempfile.TemporaryDirectory(prefix="cosmato-teams-") as directory, ExitStack() as stack:
        work = Path(directory)
        workers = []
        entry = [godot, "--headless", "--path", str(ROOT), "--script", "res://tools/team_room_checks.gd", "--"]

        def launch(role, marker, flags):
            folder = work / role
            folder.mkdir()
            env = isolated_env(folder)
            env["COSMATO_TEAM_ROOM_DIR"] = str(work)
            log = folder / "test.log"
            stream = stack.enter_context(log.open("w", encoding="utf-8"))
            worker = subprocess.Popen(entry + flags, cwd=ROOT, env=env, stdout=stream, stderr=subprocess.STDOUT)
            workers.append((role, worker, log))
            end = time.monotonic() + 16
            while time.monotonic() < end:
                if marker in log.read_text(encoding="utf-8"):
                    return
                if worker.poll() is not None:
                    break
                time.sleep(0.06)
            raise RuntimeError(f"{role} did not reach {marker}")

        try:
            launch("host", "TEAM_HOST_READY", ["--host"])
            for index in range(1, 4):
                launch(f"guest{index}", "TEAM_GUEST_READY", ["--touch-preview"] if index == 2 else [])
            for role, worker, log in workers:
                code = worker.wait(timeout=20)
                output = log.read_text(encoding="utf-8")
                if code or "COSMATO_TEAM_ROOM_OK" not in output or "SCRIPT ERROR:" in output:
                    raise RuntimeError(f"{role} did not pass room verification ({code})")
        finally:
            for role, worker, log in workers:
                if worker.poll() is None:
                    worker.terminate()
                    try:
                        worker.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        worker.kill()
                        worker.wait()
                print(f"--- {role} ---\n{log.read_text(encoding='utf-8')}", end="", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or shutil.which("godot4"))
    args = parser.parse_args()
    if not args.godot:
        parser.error("Pass --godot or put Godot on PATH.")
    check(args.godot)
