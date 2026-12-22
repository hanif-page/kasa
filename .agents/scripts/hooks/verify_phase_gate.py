#!/usr/bin/env python3
"""Stop hook: runs Dockerized Rust/Flutter verification gates and forces self-correction on failure."""

import json
import os
import subprocess
import sys


def run_cmd(cmd: list[str], cwd: str) -> tuple[int, str]:
    proc = subprocess.run(
        cmd,
        cwd=cwd,
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    return proc.returncode, proc.stdout.strip()


def changed_paths(cwd: str) -> list[str]:
    code, out = run_cmd(["git", "status", "--porcelain"], cwd)
    if code != 0 or not out:
        return []
    paths = []
    for line in out.splitlines():
        if len(line) > 3:
            paths.append(line[3:].strip())
    return paths


def main() -> None:
    try:
        payload = json.load(sys.stdin)
    except Exception:
        print("{}")
        return

    # Prevent infinite continuation loops and only gate normal turn completion.
    if payload.get("terminationReason") != "NO_TOOL_CALL":
        print("{}")
        return
    if payload.get("continuationActive"):
        print("{}")
        return

    cwd = payload.get("cwd") or os.getcwd()
    if not os.path.exists(os.path.join(cwd, "docker-compose.yml")):
        print("{}")
        return

    changed = changed_paths(cwd)
    if not changed:
        print("{}")
        return

    failures = []

    backend_changed = any(p.startswith("backend/") for p in changed)
    if backend_changed and os.path.exists(os.path.join(cwd, "backend", "Cargo.toml")):
        code, out = run_cmd(
            ["docker", "compose", "run", "--rm", "rust", "cargo", "check", "--all-targets"],
            cwd,
        )
        if code != 0:
            failures.append(f"[Backend Gate Failed: cargo check]\n{out[-2000:]}")

    app_changed = any(p.startswith("app/") for p in changed)
    if app_changed and os.path.exists(os.path.join(cwd, "app", "pubspec.yaml")):
        code, out = run_cmd(
            ["docker", "compose", "run", "--rm", "flutter", "flutter", "analyze"],
            cwd,
        )
        if code != 0:
            failures.append(f"[Flutter Gate Failed: flutter analyze]\n{out[-2000:]}")

    if failures:
        reason = (
            "Automated self-feedback gate caught errors before completion:\n\n"
            + "\n\n".join(failures)
            + "\n\nFix all reported errors and re-verify before finishing."
        )
        print(json.dumps({"decision": "continue", "reason": reason}))
        return

    print("{}")


if __name__ == "__main__":
    main()
