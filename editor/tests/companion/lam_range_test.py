# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Run with Companion's voice Python (NumPy only): python lam_range_test.py"""

import importlib.util
from pathlib import Path
import unittest

import numpy as np

SCRIPT = Path(__file__).resolve().parents[2] / "scripts/speech/lam.py"
SPEC = importlib.util.spec_from_file_location("lam", SCRIPT)
lam = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(lam)


class RangeTest(unittest.TestCase):
    def test_an_overdriven_take_is_scaled_not_cut(self):
        w = np.array([[0.6, 0.2], [1.5, 0.4], [1.2, 0.1]], np.float32)
        out = lam.fit_range(w.copy())
        self.assertAlmostEqual(float(out.max()), 1.0, places=6)
        # Every weight keeps its proportion to the peak, so the two loud frames stay distinct.
        np.testing.assert_allclose(out, w / 1.5, rtol=1e-6)
        self.assertLess(out[2, 0], out[1, 0])
        # Control: cutting at 1 makes those two frames the same.
        cut = np.clip(w, 0, 1)
        self.assertEqual(cut[1, 0], cut[2, 0])

    def test_a_take_within_range_is_unchanged(self):
        w = np.array([[0.3, 0.9], [0.0, 1.0]], np.float32)
        np.testing.assert_array_equal(lam.fit_range(w.copy()), w)

    def test_smoothing_keeps_overshoot_for_the_scale_and_cuts_undershoot(self):
        w = np.zeros((9, 1), np.float32)
        w[4] = 1.0
        w[3] = w[5] = 1.0
        s = lam.savgol5(w)
        self.assertGreater(float(s.max()), 1.0)
        self.assertGreaterEqual(float(s.min()), 0.0)
        self.assertAlmostEqual(float(lam.fit_range(s).max()), 1.0, places=6)


if __name__ == "__main__":
    unittest.main()
