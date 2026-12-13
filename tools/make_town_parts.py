"""Converts Kenney's City Kits (GLB) into the parts in world/town/parts.

Usage: python3 tools/make_town_parts.py <roads> <suburban> <commercial>
with the unpacked folders of the three kits. Needs Pillow.

- Roads: one unit of the kit becomes 12 m, so parts snap to a 12 m grid. Kerbs
  are halved to 6 cm, or the car would jump at every one. Ramps and bridges are
  left out, because their ends would no longer meet the lower roads.
- Buildings become 10 m per unit, fences get a normal height.
- The kits' bluish greys become neutral and the mint green a natural one. The
  houses share a few palettes, so that not all of them have the same roof.
"""
import colorsys
import json
import pathlib
import struct
import sys

from PIL import Image

TARGET = pathlib.Path(__file__).resolve().parent.parent / "world/town/parts"
ROAD_SCALE = (12.0, 12.0, 12.0)
SURFACE_SCALE = (12.0, 6.0, 12.0)  # flat road parts, halves the kerbs
BUILDING_SCALE = (10.0, 10.0, 10.0)
FENCE_SCALE = (10.0, 4.5, 10.0)
SKIP = ("slant", "bridge", "tile-", "low-detail", "barrier", "driveway-double-", "curve-intersection")

# Cells of the palette texture (column, row) that hold the roof or awning and the
# walls, with the colours (sRGB) for each palette.
ACCENT = (0, 1)
WALL = (3, 2)
GREENS = [(1, 3), (1, 1)]
LEAVES = (0.42, 0.62, 0.28)
PALETTES = {
    "roads": {"colormap": {}},
    "houses": {
        "red": {ACCENT: (0.72, 0.28, 0.20), WALL: (0.97, 0.94, 0.86)},
        "brown": {ACCENT: (0.50, 0.32, 0.24), WALL: (0.96, 0.86, 0.62)},
        "slate": {ACCENT: (0.33, 0.36, 0.41), WALL: (0.95, 0.95, 0.94)},
        "orange": {ACCENT: (0.83, 0.44, 0.25), WALL: (0.90, 0.78, 0.68)},
    },
    "shops": {
        "red": {ACCENT: (0.75, 0.22, 0.20), WALL: (0.94, 0.87, 0.74)},
        "green": {ACCENT: (0.25, 0.52, 0.34), WALL: (0.93, 0.92, 0.89)},
        "blue": {ACCENT: (0.25, 0.42, 0.68), WALL: (0.78, 0.52, 0.42)},
        "yellow": {ACCENT: (0.93, 0.70, 0.22), WALL: (0.72, 0.78, 0.82)},
    },
}


def make_texture(source, target, colors, greens):
    image = Image.open(source).convert("RGB")
    size = image.width // 8
    pixels = image.load()
    for y in range(image.height):
        for x in range(image.width):
            h, l, s = colorsys.rgb_to_hls(*(c / 255 for c in pixels[x, y]))
            r, g, b = colorsys.hls_to_rgb(h, l, s)
            if 0.55 < h < 0.75 and max(r, g, b) - min(r, g, b) < 0.25:
                r, g, b = colorsys.hls_to_rgb(h, l, s * 0.25)
            pixels[x, y] = tuple(round(c * 255) for c in (r, g, b))
    if greens:
        colors = {**{cell: LEAVES for cell in GREENS}, **colors}
    for (column, row), color in colors.items():
        box = [(x, y) for x in range(column * size, (column + 1) * size) for y in range(row * size * 2, (row + 1) * size * 2)]
        brightest = max(sum(pixels[p]) for p in box)
        for p in box:  # keep the gradient of the cell
            shade = 0.45 + 0.55 * sum(pixels[p]) / brightest
            pixels[p] = tuple(round(c * shade * 255) for c in color)
    image.save(target)


def convert(path, target, scale, texture):
    data = path.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + size])
    buffer = bytearray(data[28 + size:])
    # Scaling the nodes would leave a scale in every scene, so scale the points.
    done = set()
    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            index = primitive["attributes"]["POSITION"]
            if index in done:
                continue
            done.add(index)
            accessor = gltf["accessors"][index]
            view = gltf["bufferViews"][accessor["bufferView"]]
            start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            for i in range(accessor["count"]):
                offset = start + i * view.get("byteStride", 12)
                point = struct.unpack_from("<3f", buffer, offset)
                struct.pack_into("<3f", buffer, offset, *(p * s for p, s in zip(point, scale)))
            for key in ("min", "max"):
                accessor[key] = [p * s for p, s in zip(accessor[key], scale)]
    for node in gltf["nodes"]:
        assert not {"scale", "matrix"} & node.keys(), path
        turn = node.get("rotation", [0, 0, 0, 1])
        assert len(set(scale)) == 1 or abs(turn[3]) > 0.999, path
        if "translation" in node:
            node["translation"] = [p * s for p, s in zip(node["translation"], scale)]
    gltf["images"] = [{"uri": "Textures/%s.png" % texture, "name": texture}]
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(target / path.name, "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(buffer)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(buffer), b"BIN\0") + bytes(buffer))


for (name, palettes), kit in zip(PALETTES.items(), sys.argv[1:4]):
    source = pathlib.Path(kit) / "Models/GLB format"
    (TARGET / name / "Textures").mkdir(parents=True, exist_ok=True)
    for palette, colors in palettes.items():
        make_texture(source / "Textures/colormap.png", TARGET / name / "Textures" / (palette + ".png"), colors, name != "roads")
    parts = [p for p in sorted(source.glob("*.glb")) if not any(s in p.stem for s in SKIP)]
    for number, part in enumerate(parts):
        if name == "roads":
            scale = SURFACE_SCALE if part.stem.startswith("road-") and "sign" not in part.stem else ROAD_SCALE
        else:
            scale = FENCE_SCALE if part.stem.startswith("fence") else BUILDING_SCALE
        convert(part, TARGET / name, scale, list(palettes)[number % len(palettes)])
