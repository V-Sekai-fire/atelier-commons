# SPDX-FileCopyrightText: 2026 K. S. Ernest (iFire) Lee
# SPDX-License-Identifier: MIT
"""How far apart are two generated models? Symmetric surface distance on sampled
points, as a share of the model's height. usage: compare_meshes.py A.glb B.glb"""
import sys

import numpy as np
from scipy.spatial import cKDTree
import trimesh


def load(path):
    mesh = trimesh.load(path, force="mesh", process=False)
    return mesh, trimesh.sample.sample_surface(mesh, 200000, seed=1)[0]


(a, points_a), (b, points_b) = load(sys.argv[1]), load(sys.argv[2])
there = cKDTree(points_b).query(points_a)[0]
back = cKDTree(points_a).query(points_b)[0]
height = a.extents.max()
mean = 100 * (there.mean() + back.mean()) / 2 / height
worst = 100 * max(np.percentile(there, 99), np.percentile(back, 99)) / height
print(f"vertices {len(a.vertices)} vs {len(b.vertices)}")
print(f"mean surface distance {mean:.3f}% of height, 99th percentile {worst:.3f}%")
