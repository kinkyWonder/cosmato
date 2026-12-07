#!/usr/bin/env python3
"""Verify weapon and grenade presets end-to-end from the equipment controls."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from dev import ROOT, isolated_env


godot = os.environ.get("GODOT_BIN") or shutil.which("godot") or shutil.which("godot4")
if not godot:
    raise SystemExit("Pass GODOT_BIN or put Godot on PATH.")
base = [godot, "--headless", "--path", str(ROOT), "--script",
        "res://tools/loadout_checks.gd"]
with tempfile.TemporaryDirectory(prefix="cosmato-loadout-") as directory:
    work = Path(directory)
    with (work / "host.log").open("w") as log:
        host = subprocess.Popen(base + ["--", "--host"], cwd=ROOT, env=isolated_env(work / "host"),
                                stdout=log, stderr=subprocess.STDOUT)
        try:
            until = time.monotonic() + 16
            while "LOADOUT_HOST_READY" not in (work / "host.log").read_text():
                if host.poll() is not None or time.monotonic() >= until:
                    raise SystemExit("Loadout host did not start.")
                time.sleep(0.06)
            guest = subprocess.run(base, cwd=ROOT, env=isolated_env(work / "guest"), stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, text=True, timeout=30)
            print(guest.stdout, end="")
            if guest.returncode or "LOADOUT_CHECK_OK_GUEST" not in guest.stdout or "SCRIPT ERROR:" in guest.stdout:
                raise SystemExit("Guest did not verify loadout.")
            if host.wait(timeout=10) or "LOADOUT_CHECK_OK_HOST" not in (work / "host.log").read_text():
                raise SystemExit("Host did not verify loadout.")
        finally:
            if host.poll() is None:
                host.terminate()
                try:
                    host.wait(timeout=4)
                except subprocess.TimeoutExpired:
                    host.kill()
            print((work / "host.log").read_text(), end="")
