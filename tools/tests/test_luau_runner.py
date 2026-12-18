#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import sys
import tempfile
import unittest
from pathlib import Path

from tools.luau_runner import resolve_executable, run_luau_test, run_tool, verify_runtime_version


class LuauRunnerTests(unittest.TestCase):
    def test_resolves_explicit_path_and_path_command(self):
        self.assertEqual(resolve_executable(sys.executable), str(Path(sys.executable).resolve()))
        self.assertEqual(resolve_executable(Path(sys.executable).name), resolve_executable(name=Path(sys.executable).name))

    def test_rejects_missing_or_non_executable_path(self):
        with tempfile.TemporaryDirectory() as tmp:
            missing = Path(tmp) / "missing"
            self.assertIsNone(resolve_executable(str(missing)))
            plain = Path(tmp) / "plain"
            plain.write_text("not executable", encoding="utf-8")
            self.assertIsNone(resolve_executable(str(plain)))

    def test_run_tool_captures_output_and_exit_code(self):
        result = run_tool(sys.executable, ["-c", "print('runner-ok'); raise SystemExit(7)"], cwd=Path.cwd())
        self.assertEqual(result.returncode, 7)
        self.assertIn("runner-ok", result.stdout)

    def test_run_tool_turns_timeout_into_exit_124(self):
        result = run_tool(sys.executable, ["-c", "import time; time.sleep(2)"], cwd=Path.cwd(), timeout=0.05)
        self.assertEqual(result.returncode, 124)
        self.assertIn("TIMEOUT", result.stdout)


    def test_run_luau_test_enforces_marker_and_cleans_temporary_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            result = run_luau_test(
                "print('LU_TEST_OK')", executable=sys.executable, cwd=tmp,
                success_marker="LU_TEST_OK", prefix="unit_",
            )
            self.assertEqual(result, 0)
            result = run_luau_test(
                "print('missing')", executable=sys.executable, cwd=tmp,
                success_marker="LU_TEST_OK", prefix="unit_",
            )
            self.assertEqual(result, 1)
            self.assertEqual(list(Path(tmp).iterdir()), [])

    def test_version_verification_is_root_relative_and_strict(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "VERSION").write_text("26.12.18.1.200\n", encoding="utf-8")
            runtime = root / "selfblox.lua"
            runtime.write_text('local VERSION = "26.12.18.1.200"\n', encoding="utf-8")
            verify_runtime_version(root)
            runtime.write_text('local VERSION = "stale"\n', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "VERSION mismatch"):
                verify_runtime_version(root)
            runtime.write_text('local VERSION = "one"\nlocal VERSION = "two"\n', encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "exactly one"):
                verify_runtime_version(root)


if __name__ == "__main__":
    unittest.main()
