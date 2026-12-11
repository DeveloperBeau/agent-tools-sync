#!/usr/bin/env python3
"""Exercise Antigravity CLI rtk PreToolUse hook and hooks.json installer."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lib"))
import rtk_agy  # noqa: E402


SCRIPT = Path(rtk_agy.__file__)


class RtkAgyTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="ats-rtk-agy-test-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.bin = self.root / "bin"
        self.bin.mkdir()

    def write_fake_rtk(self, body):
        path = self.bin / "rtk"
        path.write_text("#!/bin/sh\n" + body)
        path.chmod(0o755)

    def run_hook(self, command, with_rtk=True):
        payload = {"toolCall": {"id": "t1", "name": "run_command", "args": {"CommandLine": command}}}
        path_env = str(self.bin) if with_rtk else str(self.root / "empty")
        result = subprocess.run(
            [sys.executable, str(SCRIPT), "hook"],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
            env={**os.environ, "PATH": path_env},
        )
        return json.loads(result.stdout)

    def test_rewrites_and_allows_on_exit_zero(self):
        self.write_fake_rtk('echo "rtk $2"\nexit 0\n')
        self.assertEqual(
            self.run_hook("git status"),
            {"decision": "allow", "overwrite": {"CommandLine": "rtk git status"}},
        )

    def test_rewrites_and_asks_on_exit_three(self):
        self.write_fake_rtk('echo "rtk $2"\nexit 3\n')
        self.assertEqual(
            self.run_hook("git push"),
            {"decision": "ask", "overwrite": {"CommandLine": "rtk git push"}},
        )

    def test_leaves_untouched_on_exit_one_or_two_or_same_command(self):
        for body in ("exit 1\n", "exit 2\n", 'echo "$2"\nexit 0\n', 'echo ""\nexit 0\n'):
            with self.subTest(body=body):
                self.write_fake_rtk(body)
                self.assertEqual(self.run_hook("git status"), {"decision": "allow"})

    def test_missing_rtk_fails_open(self):
        self.assertEqual(self.run_hook("git status", with_rtk=False), {"decision": "allow"})

    def test_install_preserves_other_hooks_is_idempotent_and_heals_moved_path(self):
        hooks = self.root / "hooks.json"
        hooks.write_text(json.dumps({
            "custom": {"Stop": [{"type": "command", "command": "echo keep"}]},
        }))
        rtk_agy.install(hooks)
        first = hooks.read_text()
        rtk_agy.install(hooks)
        self.assertEqual(hooks.read_text(), first)
        data = json.loads(first)
        self.assertEqual(data["custom"], {"Stop": [{"type": "command", "command": "echo keep"}]})
        entry = data["ats-rtk"]["PreToolUse"][0]
        self.assertEqual(entry["matcher"], "run_command")
        self.assertTrue(entry["hooks"][0]["command"].endswith("rtk_agy.py hook"))

        data["ats-rtk"]["PreToolUse"][0]["hooks"][0]["command"] = "python3 /old/lib/rtk_agy.py hook"
        hooks.write_text(json.dumps(data))
        rtk_agy.install(hooks)
        self.assertEqual(json.loads(hooks.read_text()), json.loads(first))

    def test_install_creates_missing_file_and_rejects_non_object_json(self):
        created = self.root / "nested/hooks.json"
        rtk_agy.install(created)
        self.assertIn("ats-rtk", json.loads(created.read_text()))

        broken = self.root / "broken.json"
        broken.write_text("[]")
        with self.assertRaises(SystemExit):
            rtk_agy.install(broken)
        self.assertEqual(broken.read_text(), "[]")


if __name__ == "__main__":
    unittest.main()
