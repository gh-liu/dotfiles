"""Static and runtime verification for Neovim treesitter query placement and precedence."""

from __future__ import annotations

from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
NVIM_DIR = ROOT / "xdg_config/nvim"
QUERIES_DIR = NVIM_DIR / "queries"
AFTER_QUERIES_DIR = NVIM_DIR / "after/queries"
PRECEDENCE_TEST = NVIM_DIR / "tests/query-precedence.lua"

# Standard query types shipped by Neovim/plugins that require `; extends` in after/queries/.
PLUGIN_QUERY_NAMES = {
    "highlights.scm",
    "injections.scm",
    "folds.scm",
    "indents.scm",
    "locals.scm",
    "textobjects.scm",
    "context.scm",
}


class NvimQueryTests(unittest.TestCase):
    def test_after_queries_extending_plugin_queries_declare_extends(self) -> None:
        scm_files = sorted(AFTER_QUERIES_DIR.rglob("*.scm"))
        self.assertTrue(scm_files)
        for scm in scm_files:
            with self.subTest(query=str(scm.relative_to(NVIM_DIR))):
                first_line = scm.read_text(encoding="utf-8").splitlines()[0].strip()
                if scm.name in PLUGIN_QUERY_NAMES:
                    self.assertRegex(
                        first_line,
                        r"^;+\s*extends$",
                        f"{scm} overrides a plugin query name under after/queries/ without '; extends' (silently ignored by Neovim)",
                    )

    def test_override_queries_in_queries_dir_do_not_declare_extends(self) -> None:
        for scm in sorted(QUERIES_DIR.rglob("*.scm")):
            with self.subTest(query=str(scm.relative_to(NVIM_DIR))):
                first_line = scm.read_text(encoding="utf-8").splitlines()[0].strip()
                self.assertNotRegex(
                    first_line,
                    r"^;+\s*extends$",
                    f"{scm} uses '; extends' under queries/; move extensions to after/queries/",
                )

    def test_runtime_query_precedence_with_nvim(self) -> None:
        nvim = shutil.which("nvim")
        if not nvim:
            self.skipTest("nvim binary not installed")
        res = subprocess.run(
            [nvim, "--headless", "-u", "NONE", "-l", str(PRECEDENCE_TEST)],
            capture_output=True,
            text=True,
            check=False,
        )
        self.assertEqual(res.returncode, 0, f"nvim precedence test failed:\n{res.stdout}\n{res.stderr}")
        self.assertIn("All 11 query precedence checks passed", res.stdout + res.stderr)


if __name__ == "__main__":
    unittest.main()
