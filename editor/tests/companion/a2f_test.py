# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""Run with Companion's voice Python (NumPy only): python a2f_test.py"""

import importlib.util
from pathlib import Path
import struct
import unittest

import numpy as np

SCRIPT = Path(__file__).resolve().parents[2] / "scripts/speech/a2f.py"
SPEC = importlib.util.spec_from_file_location("a2f", SCRIPT)
a2f = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(a2f)


def shapes():
    """Made-up shapes, prepared as load_shapes does. No model data is needed."""
    names = list(a2f.UNIFIED)
    project = np.random.default_rng(1).standard_normal((len(names), 900))
    gram = project @ project.T
    gram += a2f.RIDGE * np.trace(gram) / len(gram) * np.eye(len(gram))
    return names, project, gram


class SolveTest(unittest.TestCase):
    def test_known_weights_come_back_from_the_shapes(self):
        names, project, gram = shapes()
        w = np.zeros((len(names), 2))
        w[names.index("jawOpen")] = [0.6, 0.2]
        w[names.index("browInnerUp")] = [0.1, 0.7]
        got = a2f.solve(gram, project @ (project.T @ w))
        np.testing.assert_allclose(got, w, atol=0.03)
        # Control: the two frames are told apart.
        jaw = got[names.index("jawOpen")]
        self.assertGreater(jaw[0] - jaw[1], 0.3)

    def test_weights_stay_in_range(self):
        names, project, gram = shapes()
        w = np.zeros((len(names), 1))
        w[names.index("jawOpen")] = 2.5
        got = a2f.solve(gram, project @ (project.T @ w))
        self.assertLessEqual(got.max(), 1)
        self.assertGreaterEqual(got.min(), 0)

    def test_every_performance_has_its_shapes(self):
        actors = {actor for actor, _ in a2f.PERFORMANCES.values()}
        self.assertEqual(actors, set(a2f.SHAPES))
        self.assertNotIn("mouthClose", a2f.UNIFIED)


class TakeTest(unittest.TestCase):
    names = ["eyeBlinkLeft", "eyeBlinkRight", "jawOpen"]

    def test_blinks_shut_both_eyes_and_leave_the_mouth(self):
        w = a2f.blink(self.names, np.zeros((3, 60 * 20)))
        self.assertEqual(w[0].max(), 1)
        np.testing.assert_array_equal(w[0], w[1])
        self.assertEqual(w[2].max(), 0)
        starts = np.flatnonzero(np.diff((w[0] > 0).astype(int)) == 1)
        self.assertTrue(3 <= len(starts) <= 9)
        np.testing.assert_array_equal(w, a2f.blink(self.names, np.zeros((3, 60 * 20))))

    def test_pairs_are_averaged(self):
        w = a2f.mirror(self.names, np.array([[0.2], [0.6], [0.5]]))
        np.testing.assert_allclose(w[:, 0], [0.4, 0.4, 0.5])

    def test_the_record_matches_the_recording(self):
        w = np.linspace(0, 1, 61)[None].repeat(3, 0)
        record = a2f.fac2(*a2f.to_unified(self.names, w, 16000), 16000)
        magic, samples, header, width = struct.unpack_from("<4sIII", record)
        self.assertEqual((magic, samples, width), (b"FAC2", 16000, 3))
        frames = np.frombuffer(record[16 + header :], "<u2").reshape(-1, width)
        self.assertEqual(len(frames), 50)
        np.testing.assert_allclose(frames[25] / 65535, 0.5, atol=1e-4)


if __name__ == "__main__":
    unittest.main()
