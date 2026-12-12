#!/usr/bin/env python3
"""Exercise mixed human / server pilot sessions via direct IP and LAN."""
import argparse
import shutil
from check_relay import check


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=shutil.which("godot") or shutil.which("godot4"))
    args = parser.parse_args()
    for profile in ("desktop", "touch"):
        check(args.godot, profile, "BOT")
