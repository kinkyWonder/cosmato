#!/usr/bin/env python3
"""Shared Cosmato developer entry point (Windows, Linux and macOS)."""
import argparse
import json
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
    "windows": ("--export-release", "Windows Desktop", "Cosmato.exe"),
    "android": ("--export-debug", "Android", "Cosmato-android-debug.apk"),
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


def report_hit_cases(host_log, guest_log):
    scenarios = ("stationary", "moving", "cover edge", "blocked", "delayed moving")
    shots_per_peer = len(scenarios)

    def read_events(log):
        records = {}
        for line in log.splitlines():
            if line.startswith("ROOMLINK_HIT "):
                record = json.loads(line.removeprefix("ROOMLINK_HIT "))
                records.setdefault(record["event"], []).append(record)
        return records

    def impacts(records):
        return [(record["shooter"], record["shot_id"], record["impact_id"], record["target"], record["part"], record["current_life"])
                for record in records.get("impact_report", [])]

    host = read_events(host_log)
    guest = read_events(guest_log)
    authority = host.get("host_trace", [])
    shot_keys = {(shot["shooter"], shot["shot_id"]) for shot in authority}
    if len(shot_keys) != 2 * shots_per_peer or len(authority) != len(shot_keys):
        raise SystemExit("The host must resolve each shot exactly once.")
    replays = {(shot["shooter"], shot["shot_id"]) for shot in host.get("duplicate_shot", [])}
    if len(replays) != 2 or not replays <= shot_keys:
        raise SystemExit("The host did not discard both repeated requests.")
    for records in (host, guest):
        inputs = records.get("input", [])
        views = records.get("display_trace", [])
        reports = records.get("fire_report", [])
        if (len(inputs) != shots_per_peer or len(views) != shots_per_peer
                or len(reports) != len(shot_keys)
                or {(shot["shooter"], shot["shot_id"]) for shot in reports if shot["fired"]} != shot_keys):
            raise SystemExit("Hit diagnostics did not record the same shots on both peers.")
    confirmed = [(shot["shooter"], shot["shot_id"], shot["impact_id"], shot["target"], shot["part"], True)
                 for shot in authority if shot["impact_id"] is not None]
    if impacts(host) != confirmed or impacts(guest) != confirmed:
        raise SystemExit("Host and guest did not receive the same confirmed impacts.")
    for role, records in (("host", host), ("guest", guest)):
        cases = records["display_trace"]
        traces = {shot["shot_id"]: shot for shot in authority if shot["shooter"] == cases[0]["shooter"]}
        for scenario, view in zip(scenarios, cases):
            accepted = traces.get(view["shot_id"])
            if not accepted:
                raise SystemExit(f"No host decision for {role} / {scenario}.")
            print(f"HIT CASE {role} / {scenario}: displayed part={view['part']}, host part={accepted['part']}")
            if scenario == "blocked":
                if view["part"] is not None or accepted["part"] is not None or not accepted["wall"]:
                    raise SystemExit(f"Solid cover did not stop the shot from {role}.")
            elif view["part"] != 1 or accepted["part"] != view["part"]:
                raise SystemExit(f"Shot registration differs from the displayed torso for {role} / {scenario}.")
            if role == "guest" and scenario in {"moving", "cover edge", "delayed moving"}:
                if not accepted["targets"][0]["rewound"]:
                    raise SystemExit(f"Host did not use a historical pose for {scenario}.")


def smoke(base, network, hit_diagnostics, round_rules=False):
    with tempfile.TemporaryDirectory(prefix="roomlink-check-") as tmp:
        location = Path(tmp)
        desktop = isolated_env(location / "pc")
        phone = isolated_env(location / "phone")
        run(base + ["--headless", "--editor", "--import"], env=desktop, capture=True, timeout=120)
        entry = base + ["--headless", "--script", str(TOOLS / "dev_checks.gd"), "--"]
        for env, args in [(desktop, ["--desktop-preview"]), (phone, ["--touch-preview"])]:
            if "ROOMLINK_CHECK_OK" not in run(entry + args, env=env, capture=True, timeout=30):
                raise SystemExit("Smoke check did not reach completion")
        if round_rules:
            for fixture, marker in [("drift_checks.gd", "COSMATO_DRIFT_OK"),
                                    ("relay_checks.gd", "COSMATO_RELAY_OK"),
                                    ("bot_routes_checks.gd", "COSMATO_BOT_ROUTES_OK"),
                                    ("bot_checks.gd", "COSMATO_BOT_OK"),
                                    ("orbit_checks.gd", "COSMATO_ORBIT_OK"),
                                    ("cover_checks.gd", "ROOMLINK_COVER_CHECKS_OK"),
                                    ("injury_checks.gd", "ROOMLINK_INJURY_CHECK_OK"),
                                    ("traversal_checks.gd", "COSMATO_TRAVERSAL_OK"),
                                    ("shard_feedback_checks.gd", "COSMATO_SHARD_FEEDBACK_CHECKS_OK"),
                                    ("automatic_tuning_checks.gd", "COSMATO_AUTOMATIC_TUNING_OK"),
                                    ("charge_preview_checks.gd", "COSMATO_CHARGE_PREVIEW_OK"),
                                    ("rifle_presentation_checks.gd", "COSMATO_RIFLE_PRESENTATION_OK"),
                                    ("loadout_balance_checks.gd", "COSMATO_LOADOUT_BALANCE_OK"),
                                    ("gear_palette_checks.gd", "GEAR_PALETTE_OK"),
                                    ("equipment_motion_checks.gd", "COSMATO_EQUIPMENT_MOTION_OK"),
                                    ("authored_equipment_checks.gd", "COSMATO_AUTHORED_EQUIPMENT_OK"),
                                    ("equipment_models_checks.gd", "COSMATO_EQUIPMENT_MODELS_OK"),
                                    ("drag_checks.gd", "COSMATO_DRAG_CHECKS_OK"),
                                    ("shoulder_checks.gd", "COSMATO_SHOULDER_CHECKS_OK"),
                                    ("inventory_room_rules_checks.gd", "ROOM_INVENTORY_RULES_OK"),
                                    ("distance_and_marks_checks.gd", "COSMATO_DISTANCE_AND_MARKS_OK"),
                                    ("footstep_checks.gd", "COSMATO_FOOTSTEPS_OK"),
                                    ("stereo_checks.gd", "COSMATO_STEREO left="),
                                    ("match_blast_checks.gd", "COSMATO_MATCH_BLAST_OK"),
                                    ("shoulder_stance_checks.gd", "COSMATO_SHOULDER_STANCE_OK")]:
                # A fixture may persist its own equipment/profile. Never leak
                # that kit into a subsequent two-peer assertion (or the user).
                fixture_env = isolated_env(location / Path(fixture).stem)
                if marker not in run(base + ["--headless", "--script", str(TOOLS / fixture)],
                                     env=fixture_env, capture=True, timeout=40):
                    raise SystemExit(f"{fixture} did not reach completion")
            for layout in ("desktop", "touch"):
                room = base + ["--headless", "--fixed-fps", "60", "--script",
                               str(TOOLS / "drift_room_checks.gd"), "--", f"--{layout}-preview"]
                if "COSMATO_DRIFT_ROOM_OK" not in run(room, env=isolated_env(location / ("drift-" + layout)),
                                                      capture=True, timeout=40):
                    raise SystemExit(f"Solar Drift {layout} room did not reach completion")
            run([sys.executable, str(TOOLS / "check_relay.py"), "--godot", base[0]], timeout=180)
            run([sys.executable, str(TOOLS / "check_bots.py"), "--godot", base[0]], timeout=120)
        if not network and not hit_diagnostics and not round_rules:
            return
        print("Checking direct PC to touch-preview connection on loopback (UDP 7000/7001).", flush=True)
        if hit_diagnostics or round_rules:
            desktop["ROOMLINK_HIT_CASES_DIR"] = phone["ROOMLINK_HIT_CASES_DIR"] = str(location)
        if hit_diagnostics:
            entry = entry + ["--hit-diagnostics"]
        if round_rules:
            entry = entry + ["--round-rules"]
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
                timeout = 105 if round_rules else 45 if hit_diagnostics else 35
                guest_log = run(entry + ["--touch-preview", "--guest"], env=phone, capture=True, timeout=timeout)
                if host.wait(timeout=10) or "ROOMLINK_CHECK_OK" not in guest_log:
                    raise SystemExit("Pair smoke check failed.")
                host_log = log_path.read_text(encoding="utf-8", errors="replace")
                if "SCRIPT ERROR:" in host_log or "ROOMLINK_CHECK_OK" not in host_log:
                    raise SystemExit("Host smoke check did not reach completion.")
                if hit_diagnostics:
                    report_hit_cases(host_log, guest_log)
                if round_rules and any("ROOMLINK_ROUND_RULES_OK" not in output for output in (host_log, guest_log)):
                    raise SystemExit("Round rules did not reach completion on both peers.")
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
    check.add_argument("--hit-diagnostics", action="store_true", help="compare shots in a local two-peer room")
    check.add_argument("--round-rules", action="store_true", help="verify score, loadouts and reconnect in a local two-peer room")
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
        smoke(base, args.network, args.hit_diagnostics, args.round_rules)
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
