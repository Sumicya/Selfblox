#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools" / "apiscan.py"


class ApiScanCliTests(unittest.TestCase):
    def run_scan(self, source):
        dump = {
            "Classes": [
                {"Name": "Instance", "Superclass": None, "Tags": [], "Members": [
                    {"Name": "Name", "MemberType": "Property"},
                    {"Name": "Parent", "MemberType": "Property"},
                ]},
                {"Name": "Workspace", "Superclass": "Instance", "Tags": ["Service"], "Members": [
                    {"Name": "CurrentCamera", "MemberType": "Property"},
                ]},
                {"Name": "Part", "Superclass": "Instance", "Tags": [], "Members": [
                    {"Name": "Position", "MemberType": "Property"},
                    {"Name": "Size", "MemberType": "Property"},
                ]},
                {"Name": "DataModel", "Superclass": "Instance", "Tags": [], "Members": [
                    {"Name": "GetService", "MemberType": "Function"},
                ]},
            ],
            "Enums": [{"Name": "Material", "Items": [{"Name": "SmoothPlastic"}]}],
        }
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            source_path = tmp / "source.luau"
            dump_path = tmp / "api.json"
            source_path.write_text(source, encoding="utf-8")
            dump_path.write_text(json.dumps(dump), encoding="utf-8")
            return subprocess.run(
                [sys.executable, str(SCRIPT), str(source_path), "--api", str(dump_path)],
                cwd=ROOT, text=True, capture_output=True, check=False,
            )

    def test_importing_scanner_has_no_cli_side_effects(self):
        result = subprocess.run(
            [sys.executable, "-c", "import tools.apiscan"],
            cwd=ROOT, text=True, capture_output=True, check=False,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_valid_service_instance_property_and_enum(self):
        result = self.run_scan(
            'local ws = game:GetService("Workspace")\n'
            'local p = mk("Part", {Name = "probe"})\n'
            'local pos = p.Position\n'
            'local m = Enum.Material.SmoothPlastic\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_long_comments_and_strings_do_not_create_api_references(self):
        result = self.run_scan(
            '--[=[ Enum.DoesNotExist.Fake ]=]\n'
            'local note = "Enum.DoesNotExist.Fake"\n'
            'local ws = game:GetService("Workspace")\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_unknown_members_are_reported_without_crashing(self):
        result = self.run_scan(
            'local ws = game:GetService("Workspace")\n'
            'local bad = ws.DefinitelyNotAnApiMember\n'
        )
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("DefinitelyNotAnApiMember", result.stdout)

    def test_unknown_inferred_class_does_not_raise_keyerror(self):
        result = self.run_scan(
            'local bad = mk("MissingClass")\n'
            'local x = bad.Position\n'
        )
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("推断类型 MissingClass", result.stdout)

    def test_colon_calls_require_function_members(self):
        result = self.run_scan(
            'local ws = game:GetService("Workspace")\n'
            'local bad = ws:CurrentCamera()\n'
        )
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("ws:CurrentCamera 是 Property, 不是方法", result.stdout)

    def test_table_field_names_do_not_pollute_variable_types(self):
        result = self.run_scan(
            'local config = { p = mk("Part") }\n'
            'local p = game:GetService("Workspace")\n'
            'local bad = p.Size\n'
        )
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("p (Workspace) 没有成员 Size", result.stdout)

    def test_conflicting_reassignments_disable_member_type_inference(self):
        result = self.run_scan(
            'local p = mk("Part")\n'
            'p = game:GetService("Workspace")\n'
            'local camera = p.CurrentCamera\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_multi_variable_declaration_does_not_copy_first_rhs_type(self):
        result = self.run_scan(
            'local a, b = mk("Part"), game:GetService("Workspace")\n'
            'local camera = b.CurrentCamera\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("b (Part) 没有成员 CurrentCamera", result.stdout)

    def test_multi_target_reassignment_invalidates_all_previous_types(self):
        result = self.run_scan(
            'local p = mk("Part")\n'
            'local q = mk("Part")\n'
            'p, q = game:GetService("Workspace"), nil\n'
            'local camera = p.CurrentCamera\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_duplicate_local_name_disables_cross_scope_inference(self):
        result = self.run_scan(
            'local p = mk("Part")\\n'
            'do local p = game:GetService("Workspace") end\\n'
            'local camera = p.CurrentCamera\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_function_parameter_shadows_outer_typed_name(self):
        result = self.run_scan(
            'local p = mk("Part")\\n'
            'local function read(p) return p.CurrentCamera end\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_loop_variable_shadows_outer_typed_name(self):
        result = self.run_scan(
            'local p = mk("Part")\\n'
            'for p in pairs({}) do print(p.CurrentCamera) end\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_shadowed_game_does_not_get_treated_as_datamodel(self):
        result = self.run_scan(
            'local game = mk("Part")\\n'
            'local ws = game:GetService("Workspace")\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("GetService", result.stdout)

    def test_local_function_declaration_shadows_outer_typed_name(self):
        result = self.run_scan(
            'local p = mk("Part")\\n'
            'do local function p() return nil end end\\n'
            'local camera = p.CurrentCamera\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_named_function_declaration_invalidates_same_name(self):
        result = self.run_scan(
            'local p = mk("Part")\\n'
            'function p() return nil end\\n'
            'local camera = p.CurrentCamera\\n'
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertNotIn("p (Part) 没有成员 CurrentCamera", result.stdout)

    def test_truncated_member_expression_does_not_raise_index_error(self):
        result = self.run_scan("local ws = game:GetService(")
        self.assertNotIn("IndexError", result.stdout + result.stderr)
        self.assertNotIn("Traceback", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
