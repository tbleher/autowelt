#!/usr/bin/env python3
"""Packs Poly Haven textures for Terrain3D: colour + height, and normal + roughness.

    python3 tools/savanna/pack_textures.py FOLDER

FOLDER holds NAME_d, _n (OpenGL), _r and _h at 1024 x 1024. Writes to world/savanna/textures/.
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

TARGET = os.path.join(os.path.dirname(__file__), "..", "..", "world", "savanna", "textures")
IMPORT = os.path.join(TARGET, "..", "..", "textures", "asphalt031_alb_ht.webp.import")


def load(name, mode):
    path = glob.glob(name + ".*")[0]
    image = Image.open(path)
    if mode == "L" and image.mode.startswith("I"):
        values = np.asarray(image, float)
        return Image.fromarray((values / 257).astype("u1"))
    return image.convert(mode)


# Less red than the original: a mix with its own grey, as the user wished for the tracks.
GREYER = {"red_mud_stones": 0.45}

for path in sorted(glob.glob(os.path.join(sys.argv[1], "*_d.*"))):
    name = os.path.splitext(path)[0][:-2]
    color_map = load(name + "_d", "RGB")
    if os.path.basename(name) in GREYER:
        pixels = np.asarray(color_map, float)
        grey = pixels.mean(axis=2, keepdims=True) * np.array([1.12, 1.0, 0.9])
        pixels += (grey - pixels) * GREYER[os.path.basename(name)]
        color_map = Image.fromarray(np.clip(pixels, 0, 255).astype("u1"))
    height = np.asarray(load(name + "_h", "L"), float)
    low, high = np.percentile(height, [0.5, 99.5])
    height = Image.fromarray(np.clip((height - low) / (high - low) * 255, 0, 255).astype("u1"))
    for kind, color, alpha in [("alb_ht", color_map, height), ("nrm_rgh", load(name + "_n", "RGB"), load(name + "_r", "L"))]:
        assert color.size == (1024, 1024) == alpha.size, name
        color.putalpha(alpha)
        target = os.path.join(TARGET, "%s_%s.webp" % (os.path.basename(name), kind))
        color.save(target, quality=92, alpha_quality=95, method=6, exact=True)
        # The same import settings for all, as Terrain3D needs.
        parameters = open(IMPORT).read().split("[params]")[1]
        with open(target + ".import", "w") as file:
            file.write('[remap]\n\nimporter="texture"\ntype="CompressedTexture2D"\n\n[deps]\n\n[params]' + parameters)
