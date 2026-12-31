"""Run the strategic core's GDScript tests in stock Godot 4.7, headless.
Fails if any test fails or any SCRIPT ERROR / parse error is printed (GDScript cannot catch them).

Usage: python -I tools/run_core_tests.py [--godot PATH]
"""
from __future__ import annotations

import argparse
import os
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = "godot"      # on PATH; or set the GODOT variable, or pass --godot


WALKS = ["UKR ru 1280x720 6", "RUS ru 1280x720 6", "UKR en 1280x720 6", "RUS en 1280x720 6", "UKR es 1280x720 6", "RUS es 1280x720 6", "UKR uk 1280x720 6", "RUS uk 1280x720 6", "POL ru 1600x900 4", "POL+europe ru 1280x720 6", "ESP+europe es 1280x720 6", "LTU+europe uk 1280x720 6",
         "EGY+power ru 1280x720 3", "LUX+power uk 1280x720 3", "RUS+power es 1280x720 2", "DEU+power en 1600x900 2"]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--godot", default=os.environ.get("GODOT", GODOT))
    ap.add_argument("--jobs", type=int, default=min(8, max(2, (os.cpu_count() or 4) // 2)), help="Godots at a time")
    a = ap.parse_args()
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")      # the notes quote Russian texts
    proj = os.path.join(ROOT, "mod", "gc_campaign")
    files = sorted(f for f in os.listdir(os.path.join(proj, "tests")) if f.startswith("test_") and f.endswith(".gd"))

    def run(name: str) -> subprocess.CompletedProcess:
        return subprocess.run([a.godot, "--headless", "--path", proj, "--script", "res://tests/run_tests.gd", "--", name],
                              capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)

    def walk(args: str) -> subprocess.CompletedProcess:
        """The first weeks of a new player, through the real windows (tests/ui_walk.gd)."""
        return subprocess.run([a.godot, "--headless", "--path", proj, "--script", "res://tests/ui_walk.gd", "--", *args.split()],
                              capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=300)

    # One Godot process per test file and per walk, --jobs at a time.
    with ThreadPoolExecutor(a.jobs) as pool:
        walks = pool.map(walk, WALKS)
        procs = list(pool.map(run, files)) + list(walks)
    out = "\n".join(p.stdout + p.stderr for p in procs)
    errors = [l for l in out.splitlines() if ("SCRIPT ERROR" in l or "Parse Error" in l or l.startswith("ERROR"))
              and "resources still in use at exit" not in l]   # Godot's exit note about cached scripts
    for line in out.splitlines():
        if line.startswith(("ok ", "FAIL", "    ")) or "passed," in line:
            print(line)
    for p in procs:
        if p.returncode != 0 and "FAIL" not in p.stdout:      # died without a word
            print(f"\nexit {p.returncode}: {' '.join(p.args[p.args.index('--') + 1:])}\n  " + "\n  ".join((p.stdout + p.stderr).splitlines()[-12:]))
    if errors:
        print(f"\n{len(errors)} script errors:")
        for e in dict.fromkeys(errors):
            print("  " + e)
    return 0 if all(p.returncode == 0 for p in procs) and not errors else 1


if __name__ == "__main__":
    sys.exit(main())
