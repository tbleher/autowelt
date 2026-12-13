"""Converts Kenney's Racing Kit (glTF) into the parts in world/race_track/parts.

Usage: python3 tools/make_track_parts.py "<kit>/Models/glTF format"

- One unit of the kit becomes TILE metres.
- The origin moves to the centre of the first tile, so that parts snap to a grid
  of TILE metres and can be turned in steps of 90 degrees. Props get their
  origin at the centre of their base.
- Kerbs and road edges become lower, or the car would jump at every one.
- The kit stores sRGB colours where glTF expects linear ones; without the fix
  everything looks washed out. Grass gets a natural green.
"""
import json
import pathlib
import shutil
import struct
import sys

TILE = 12.0
KERB = 0.0205  # height of the kerbs above the road's base in the kit
KERB_SCALE = 0.25
GRASS = (0.40, 0.56, 0.27)  # sRGB; matches the trees in nature/
TARGET = pathlib.Path(__file__).resolve().parent.parent / "world/race_track/parts"


def to_linear(c):
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def rotate(q, v):
    """Rotates a point by a quaternion given as x, y, z, w."""
    x, y, z, w = q
    t = [2 * (y * v[2] - z * v[1]), 2 * (z * v[0] - x * v[2]), 2 * (x * v[1] - y * v[0])]
    return [v[0] + w * t[0] + y * t[2] - z * t[1], v[1] + w * t[1] + z * t[0] - x * t[2], v[2] + w * t[2] + x * t[1] - y * t[0]]


def convert(path):
    gltf = json.loads(path.read_text())
    data = bytearray((path.parent / gltf["buffers"][0]["uri"].replace("%20", " ")).read_bytes())
    nodes = [n for n in gltf["nodes"] if "mesh" in n]
    assert all(not {"scale", "matrix", "children"} & n.keys() for n in gltf["nodes"]), path

    # Read all positions in the coordinates of the kit.
    places = {}
    turns = {}
    for node in nodes:
        shift = node.get("translation", [0, 0, 0])
        turn = node.get("rotation", [0, 0, 0, 1])
        for primitive in gltf["meshes"][node["mesh"]]["primitives"]:
            index = primitive["attributes"]["POSITION"]
            accessor = gltf["accessors"][index]
            view = gltf["bufferViews"][accessor["bufferView"]]
            start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            stride = view.get("byteStride", 12)
            for i in range(accessor["count"]):
                offset = start + i * stride
                point = struct.unpack_from("<3f", data, offset)
                places[offset] = [p + s for p, s in zip(rotate(turn, point), shift)]
                turns[offset] = turn
        node.pop("translation", None)
    low = [min(p[i] for p in places.values()) for i in range(3)]
    high = [max(p[i] for p in places.values()) for i in range(3)]

    road = path.stem.startswith("road")
    if road or path.stem == "grass":
        origin = [low[0] + 0.5, 0.0, low[2] + 0.5]
        if path.stem == "roadStart":  # its arch is wider than the road
            origin[0] = (low[0] + high[0]) / 2
    else:
        origin = [(low[0] + high[0]) / 2, low[1], (low[2] + high[2]) / 2]

    # Height of the road's base (the grass edge) for each position along it.
    sloped = "Ramp" in path.stem or "Bridge" in path.stem or "Bump" in path.stem
    base = {}
    if road and sloped:
        for p in places.values():
            if p[0] - low[0] < 0.001:
                key = round(p[2], 3)
                base[key] = max(base.get(key, 0.0), p[1])
    for offset, p in places.items():
        point = list(p)
        if road:
            bottom = base.get(round(p[2], 3), 0.0)
            if 0.0 < p[1] - bottom <= KERB:
                point[1] = bottom + (p[1] - bottom) * KERB_SCALE
        # The node keeps its rotation, so take it out of the point again.
        x, y, z, w = turns[offset]
        point = rotate([-x, -y, -z, w], [(a - b) * TILE for a, b in zip(point, origin)])
        struct.pack_into("<3f", data, offset, *point)

    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            accessor = gltf["accessors"][primitive["attributes"]["POSITION"]]
            view = gltf["bufferViews"][accessor["bufferView"]]
            start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
            points = [struct.unpack_from("<3f", data, start + i * view.get("byteStride", 12)) for i in range(accessor["count"])]
            accessor["min"] = [min(p[i] for p in points) for i in range(3)]
            accessor["max"] = [max(p[i] for p in points) for i in range(3)]
    for material in gltf["materials"]:
        if material["name"] == "grass":
            material["pbrMetallicRoughness"]["baseColorFactor"] = [*GRASS, 1.0]
        color = material.get("pbrMetallicRoughness", {}).get("baseColorFactor")
        if color:
            color[:3] = [to_linear(c) for c in color[:3]]

    gltf["buffers"] = [{"byteLength": len(data)}]
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    data += b"\0" * (-len(data) % 4)
    with open(TARGET / (path.stem + ".glb"), "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(data)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(data), b"BIN\0") + bytes(data))


TARGET.mkdir(parents=True, exist_ok=True)
for source in sorted(pathlib.Path(sys.argv[1]).glob("*.gltf")):
    convert(source)
for texture in pathlib.Path(sys.argv[1]).glob("*.png"):
    shutil.copy(texture, TARGET)
