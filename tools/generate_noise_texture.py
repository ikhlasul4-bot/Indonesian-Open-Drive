#!/usr/bin/env python3
"""Bakes res://assets/textures/noise.png: a 256x256 tileable RGBA noise
texture used by all world shaders instead of per-pixel procedural noise
(texture fetches are far cheaper than hashing on mobile GPUs).

  R  value noise, 32 lattice cells per tile   -> tn(p)   ~ vnoise(p)
  G  3-octave fbm, base 16 cells per tile      -> tfbm(p) ~ fbm3(p)
  B  value noise, 8 cells per tile             -> large blotches
  A  white noise, one value per texel          -> thash(cell)
"""
import os
import numpy as np
from PIL import Image

SIZE = 256
rng = np.random.default_rng(20251218)


def value_noise(cells: int) -> np.ndarray:
    lattice = rng.random((cells, cells))
    coords = (np.arange(SIZE) + 0.5) * cells / SIZE
    i = np.floor(coords).astype(int)
    f = coords - i
    u = f * f * (3.0 - 2.0 * f)
    i0, i1 = i % cells, (i + 1) % cells
    # rows = y, cols = x
    a = lattice[np.ix_(i0, i0)]
    b = lattice[np.ix_(i0, i1)]
    c = lattice[np.ix_(i1, i0)]
    d = lattice[np.ix_(i1, i1)]
    ux = u[np.newaxis, :]
    uy = u[:, np.newaxis]
    return (a * (1 - ux) + b * ux) * (1 - uy) + (c * (1 - ux) + d * ux) * uy


r = value_noise(32)
g = value_noise(16) * 0.55 + value_noise(32) * 0.30 + value_noise(64) * 0.15
b = value_noise(8)
a = rng.random((SIZE, SIZE))
img = np.stack([r, g, b, a], axis=-1)
img = np.clip(np.round(img * 255.0), 0, 255).astype(np.uint8)
out = os.path.join(os.path.dirname(__file__), "..", "assets", "textures", "noise.png")
Image.fromarray(img, "RGBA").save(out)
print("wrote", os.path.normpath(out))
