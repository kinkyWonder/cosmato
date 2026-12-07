#!/usr/bin/env python3
"""Exercise automatic fire on actual ENet with near-simultaneous RPC arrivals."""
from contextlib import ExitStack
from pathlib import Path
import json
import shutil
import subprocess
import sys
import tempfile
import time
from dev import ROOT, isolated_env


def main():
    godot = sys.argv[1] if len(sys.argv) > 1 else shutil.which("godot")
    with tempfile.TemporaryDirectory(prefix="cosmato-auto-") as directory, ExitStack() as stack:
        path = Path(directory)
        workers = []
        try:
            for role in ["host", "shooter", "target"]:
                env = isolated_env(path / role)
                env["COSMATO_AUTO_TEST"] = directory
                log = path / f"{role}.log"
                out = stack.enter_context(log.open("w", encoding="utf-8"))
                proc = subprocess.Popen([godot, "--headless", "--path", str(ROOT), "--script",
                                         "res://tools/automatic_network_checks.gd", "--", role],
                                        cwd=ROOT, env=env, stdout=out, stderr=subprocess.STDOUT)
                workers.append((role, proc, log))
                deadline = time.monotonic() + 14
                while "AUTO_NETWORK_READY" not in log.read_text(encoding="utf-8"):
                    if proc.poll() is not None or time.monotonic() >= deadline:
                        raise RuntimeError(f"{role} failed to connect")
                    time.sleep(.05)
            for role, proc, log in workers:
                code = proc.wait(timeout=25)
                output = log.read_text(encoding="utf-8")
                if code or "COSMATO_AUTOMATIC_NETWORK_OK" not in output or "SCRIPT ERROR:" in output:
                    raise RuntimeError(f"{role} failed")
                if role == "host":
                    traces = [json.loads(line.split(" ", 1)[1]) for line in output.splitlines()
                              if line.startswith("ROOMLINK_HIT ")]
                    shots = [record for record in traces if record["event"] == "host_trace"]
                    if [record["shot_id"] for record in shots] != [1, 2, 3]:
                        raise RuntimeError("Host must resolve all three requests exactly once")
                    moving = shots[-1]
                    if not any(target["peer"] == moving["target"] and target["rewound"]
                               for target in moving["targets"]):
                        raise RuntimeError("Delayed moving hit must use the guest's historical pose")
        finally:
            for role, proc, log in workers:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                print(f"--- {role} ---\n{log.read_text(encoding='utf-8')}")


if __name__ == "__main__":
    main()
