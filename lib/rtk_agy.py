#!/usr/bin/env python3
"""Antigravity CLI PreToolUse hook that rewrites shell commands via `rtk rewrite`.

`rtk_agy.py hook` reads the Antigravity CLI hook payload on stdin and emits a
strict protojson PreToolUse response on stdout. `rtk_agy.py install HOOKS_JSON`
registers the hook under the `"ats-rtk"` entry in `~/.gemini/config/hooks.json`
without touching other hooks.
"""

import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import tempfile


def rewrite(command):
    """Return (decision, rewritten_command), or (None, None) to leave untouched."""
    rtk = shutil.which("rtk")
    if not rtk or not command:
        return None, None
    try:
        result = subprocess.run(
            [rtk, "rewrite", command],
            capture_output=True,
            text=True,
            timeout=5,
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        return None, None
    # rtk rewrite protocol: 0 = rewrite & allow, 3 = rewrite & ask,
    # 1 = no equivalent, 2 = deny rule (defer to native agent policy).
    if result.returncode == 0:
        decision = "allow"
    elif result.returncode == 3:
        decision = "ask"
    else:
        return None, None
    rewritten = result.stdout.strip()
    if not rewritten or rewritten == command:
        return None, None
    return decision, rewritten


def hook():
    payload = json.load(sys.stdin)
    tool_call = payload.get("toolCall") if isinstance(payload, dict) else None
    args = tool_call.get("args") if isinstance(tool_call, dict) else None
    raw = args.get("CommandLine") if isinstance(args, dict) else None
    command = raw.strip() if isinstance(raw, str) else ""
    decision, rewritten = rewrite(command)
    if not decision or not rewritten:
        print('{"decision": "allow"}')
        return
    print(json.dumps({
        "decision": decision,
        "overwrite": {"CommandLine": rewritten},
    }))


def write_atomic(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as file:
        file.write(content)
        temporary = Path(file.name)
    if path.exists():
        os.chmod(temporary, path.stat().st_mode)
    os.replace(temporary, path)


def ensure_hooks(path, command):
    """Register or update the `ats-rtk` PreToolUse entry. Return True if changed."""
    if path.exists():
        data = json.loads(path.read_text())
        if not isinstance(data, dict):
            raise SystemExit(f"{path}: hooks.json root must be a JSON object")
    else:
        data = {}
    desired = {
        "PreToolUse": [
            {
                "matcher": "run_command",
                "hooks": [{"type": "command", "command": command, "timeout": 5}],
            }
        ]
    }
    if data.get("ats-rtk") == desired:
        return False
    data["ats-rtk"] = desired
    write_atomic(path, json.dumps(data, indent=2) + "\n")
    return True


def install(hooks_path):
    command = "python3 " + shlex.quote(str(Path(__file__).resolve())) + " hook"
    if ensure_hooks(Path(hooks_path), command):
        print("Antigravity CLI hook registered")


if __name__ == "__main__":
    if sys.argv[1:2] == ["hook"]:
        hook()
    elif sys.argv[1:2] == ["install"] and len(sys.argv) == 3:
        install(sys.argv[2])
    else:
        raise SystemExit("usage: rtk_agy.py hook | install HOOKS_JSON")
