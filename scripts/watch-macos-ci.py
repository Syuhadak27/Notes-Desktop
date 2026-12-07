#!/usr/bin/env python3
"""Wait for the GitHub Actions run of the pushed commit and print its
status, steps and error annotations. Used while iterating on CI without
local Xcode; requires the repository to be public (read-only API)."""
import json
import subprocess
import sys
import time

BASE = "https://api.github.com/repos/Syuhadak27/Notes-Desktop"


def curl(url):
    return subprocess.check_output(["curl", "-s", url])


def main():
    sha = subprocess.check_output(["git", "rev-parse", "HEAD"]).decode().strip()
    print("commit", sha[:7], flush=True)
    run = None
    deadline = time.time() + 120
    while time.time() < deadline and run is None:
        data = json.loads(curl(BASE + "/actions/runs?per_page=10"))
        for r in data.get("workflow_runs", []):
            if r["head_sha"] == sha and r["path"].endswith("macos.yml"):
                run = r
                break
        if run is None:
            time.sleep(10)
    if run is None:
        print("NO_RUN_FOUND")
        return 1
    rid = run["id"]
    print("run", rid, run["status"], flush=True)
    last = None
    deadline = time.time() + 900
    while time.time() < deadline:
        r = json.loads(curl(f"{BASE}/actions/runs/{rid}"))
        line = f"{r['status']} {r['conclusion'] or ''}"
        if line != last:
            print("status:", line, flush=True)
            last = line
        if r["status"] == "completed":
            break
        time.sleep(20)

    jobs = json.loads(curl(f"{BASE}/actions/runs/{rid}/jobs"))
    failed = False
    for j in jobs.get("jobs", []):
        print("JOB", j["name"], j["status"], j["conclusion"] or "", flush=True)
        for s in j.get("steps", []):
            print("  ", s["number"], s["name"], "|", s["status"], s["conclusion"] or "-", flush=True)
            if s.get("conclusion") == "failure":
                failed = True
        anns = json.loads(curl(f"{BASE}/check-runs/{j['id']}/annotations"))
        seen = set()
        for a in anns:
            if a.get("annotation_level") == "failure":
                msg = a.get("message", "")
                key = msg[:200]
                if key in seen:
                    continue
                seen.add(key)
                print("ANNOTATION:", msg[:1500], flush=True)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
