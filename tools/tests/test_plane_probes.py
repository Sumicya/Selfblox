#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PlaneProbeStructureTests(unittest.TestCase):
    def test_probes_have_one_explicit_installer_and_stable_order(self):
        probes = (ROOT / "src/features/plane_probes.luau").read_text(encoding="utf-8")
        plane = (ROOT / "src/features/plane.luau").read_text(encoding="utf-8")
        self.assertEqual(probes.count("local function installPlaneProbes(P)"), 1)
        self.assertIn("P.RS, P.ncAdd, P.feature, P.planes, P.liveT, P.get3", probes)
        keys = ["fuelp", "mods", "crash", "probe"]
        positions = []
        for key in keys:
            marker = f'key = "{key}"'
            self.assertEqual(probes.count(marker), 1, key)
            self.assertNotIn(marker, plane, key)
            positions.append(probes.index(marker))
        self.assertEqual(positions, sorted(positions))
        self.assertIn("installPlaneProbes({", plane)
        for dependency in ("RS = RS", "ncAdd = ncAdd", "feature = feature", "planes = planes", "liveT = liveT", "get3 = get3"):
            self.assertIn(dependency, plane)

    def test_probe_installer_precedes_its_caller_in_manifest(self):
        manifest = json.loads((ROOT / "src/manifest.json").read_text(encoding="utf-8"))
        sources = manifest["sources"]
        probe = "src/features/plane_probes.luau"
        caller = "src/features/plane.luau"
        self.assertIn(probe, sources)
        self.assertIn(caller, sources)
        self.assertLess(sources.index(probe), sources.index(caller))


if __name__ == "__main__":
    unittest.main()
