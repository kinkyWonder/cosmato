#!/usr/bin/env python3
"""Verify write and fresh-process restore with isolated desktop and touch profiles."""
from pathlib import Path
import shutil
import sys
import tempfile

from dev import ROOT, isolated_env, run


def main():
    godot = sys.argv[1] if len(sys.argv) > 1 else shutil.which("godot") or shutil.which("godot4")
    if not godot:
        raise SystemExit("Pass the path to the Godot editor binary.")
    fixture = ROOT / "tools" / "settings_restart_checks.gd"
    with tempfile.TemporaryDirectory(prefix="cosmato-settings-") as tmp:
        for mode in ("desktop", "touch"):
            env = isolated_env(Path(tmp) / mode)
            base = [godot, "--headless", "--path", str(ROOT), "--script", str(fixture), "--",
                    f"--{mode}-preview"]
            for options in (["--write-settings"], []):
                if "SETTINGS_RESTART_OK" not in run(base + options, env=env, capture=True, timeout=40):
                    raise SystemExit(f"Settings check did not reach completion ({mode}, {options})")
    print("Desktop and touch settings survive fresh-process restart.")


if __name__ == "__main__":
    main()
