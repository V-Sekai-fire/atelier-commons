"""How far apart are two generated meshes? Symmetric surface distance on sampled points, as a share of the model's height."""
import sys, numpy as np, trimesh
from scipy.spatial import cKDTree
def load(p):
    m = trimesh.load(p, force="mesh", process=False); pts, _ = trimesh.sample.sample_surface(m, 200000, seed=1); return m, pts
(a, pa), (b, pb) = load(sys.argv[1]), load(sys.argv[2])
da, db = cKDTree(pb).query(pa)[0], cKDTree(pa).query(pb)[0]; h = a.extents.max()
print(f"{sys.argv[3] if len(sys.argv) > 3 else ''}: vertices {len(a.vertices)} vs {len(b.vertices)} | extents {a.extents.round(3).tolist()} vs {b.extents.round(3).tolist()} | mean surface distance {100*(da.mean()+db.mean())/2/h:.3f}% of height, 99th percentile {100*max(np.percentile(da,99),np.percentile(db,99))/h:.3f}%")
