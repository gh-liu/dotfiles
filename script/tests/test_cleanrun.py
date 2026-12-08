"""Unit and contract tests for xdg_config/bin/cleanrun."""

from __future__ import annotations

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
CLEANRUN = ROOT / "xdg_config/bin/cleanrun"


class CleanrunTests(unittest.TestCase):
    def test_isolates_home_xdg_strips_secrets_and_cleans_up(self) -> None:
        env = dict(os.environ)
        env["GH_TOKEN"] = "ghp_dummy_secret"
        env["HTTPS_PROXY"] = "http://127.0.0.1:9999"
        env["OPENAI_API_KEY"] = "sk-dummy"
        env["CLEANRUN_CUSTOM_PASS"] = "preserved"

        probe = (
            "import json, os; "
            "print(json.dumps({"
            "'HOME': os.environ.get('HOME'), "
            "'XDG_CONFIG_HOME': os.environ.get('XDG_CONFIG_HOME'), "
            "'XDG_DATA_HOME': os.environ.get('XDG_DATA_HOME'), "
            "'XDG_CACHE_HOME': os.environ.get('XDG_CACHE_HOME'), "
            "'XDG_STATE_HOME': os.environ.get('XDG_STATE_HOME'), "
            "'TMPDIR': os.environ.get('TMPDIR'), "
            "'GH_TOKEN': os.environ.get('GH_TOKEN'), "
            "'HTTPS_PROXY': os.environ.get('HTTPS_PROXY'), "
            "'OPENAI_API_KEY': os.environ.get('OPENAI_API_KEY'), "
            "'CUSTOM': os.environ.get('CLEANRUN_CUSTOM_PASS')"
            "}))"
        )
        res = subprocess.run(
            [str(CLEANRUN), "--", sys.executable, "-c", probe],
            env=env,
            capture_output=True,
            text=True,
            check=True,
        )
        data = json.loads(res.stdout)
        sandbox_root = Path(data["HOME"]).parent

        self.assertNotEqual(data["HOME"], os.environ.get("HOME"))
        for key, sub in (
            ("HOME", "home"),
            ("XDG_CONFIG_HOME", "config"),
            ("XDG_DATA_HOME", "data"),
            ("XDG_CACHE_HOME", "cache"),
            ("XDG_STATE_HOME", "state"),
            ("TMPDIR", "tmp"),
        ):
            self.assertEqual(Path(data[key]), sandbox_root / sub)

        self.assertIsNone(data["GH_TOKEN"])
        self.assertIsNone(data["HTTPS_PROXY"])
        self.assertIsNone(data["OPENAI_API_KEY"])
        self.assertEqual(data["CUSTOM"], "preserved")
        self.assertFalse(sandbox_root.exists(), "temporary sandbox must be removed after exit")

    def test_keep_and_keep_env_flags_work_and_exit_code_propagates(self) -> None:
        env = dict(os.environ)
        env["GH_TOKEN"] = "ghp_keep_me"

        res = subprocess.run(
            [
                str(CLEANRUN),
                "--keep",
                "--keep-env",
                "--",
                sys.executable,
                "-c",
                "import os, sys; print(os.environ['HOME']); print(os.environ['GH_TOKEN']); sys.exit(7)",
            ],
            env=env,
            capture_output=True,
            text=True,
        )
        self.assertEqual(res.returncode, 7)
        lines = res.stdout.strip().splitlines()
        sandbox_root = Path(lines[0]).parent
        try:
            self.assertEqual(lines[1], "ghp_keep_me")
            self.assertTrue(sandbox_root.is_dir(), "--keep must preserve sandbox directory")
            self.assertIn(str(sandbox_root), res.stderr)
        finally:
            subprocess.run(["rm", "-rf", str(sandbox_root)], check=True)

    def test_print_profile_denies_network_and_restricts_writes(self) -> None:
        with tempfile.TemporaryDirectory() as extra:
            res = subprocess.run(
                [str(CLEANRUN), "--allow-write", extra, "--print-profile"],
                capture_output=True,
                text=True,
                check=True,
            )
            self.assertIn("(deny network*)", res.stdout)
            self.assertIn("(deny file-write*)", res.stdout)
            self.assertIn(f'(subpath "{os.path.realpath(extra)}")', res.stdout)

    def test_command_flags_after_command_are_not_consumed_by_cleanrun(self) -> None:
        res = subprocess.run(
            [str(CLEANRUN), sys.executable, "-c", "import sys; print(' '.join(sys.argv[1:]))", "--offline", "--keep"],
            capture_output=True,
            text=True,
            check=True,
        )
        self.assertEqual(res.stdout.strip(), "--offline --keep")

    def test_missing_command_and_unknown_option_fail_explicitly(self) -> None:
        missing = subprocess.run([str(CLEANRUN)], capture_output=True, text=True)
        self.assertEqual(missing.returncode, 2)
        self.assertIn("missing COMMAND", missing.stderr)

        unknown = subprocess.run([str(CLEANRUN), "--bogus", "true"], capture_output=True, text=True)
        self.assertEqual(unknown.returncode, 2)
        self.assertIn("unknown option", unknown.stderr)


if __name__ == "__main__":
    unittest.main()
