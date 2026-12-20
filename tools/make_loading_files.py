#!/usr/bin/env python3
"""Makes the pictures for loading from one of make_loading_picture.gd:
tools/pwa/loading.webp for the web page and ui/start_picture.png for the desktop
(Godot only takes PNG there; with few colours it stays small)."""
import pathlib
import sys

from PIL import Image

root = pathlib.Path(__file__).resolve().parent.parent
picture = Image.open(sys.argv[1]).convert("RGB")
picture.save(root / "tools/pwa/loading.webp", quality=76, method=6)
small = picture.resize((1440, 900), Image.Resampling.LANCZOS)
small.quantize(256, dither=Image.Dither.FLOYDSTEINBERG).save(root / "ui/start_picture.png", optimize=True)
