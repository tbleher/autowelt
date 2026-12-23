#!/usr/bin/env python3
"""Makes the purple and white cow from the brown one of the same pack.

    python3 tools/make_purple_cow.py        then --import

The patches are cut into the mesh along the edges of a shape described below, so the model
needs no texture, and skeleton and animations stay those of the cow (also nature/animals/sleep/).
"""
import json
import math
import os
import struct

import numpy as np

FOLDER = os.path.join(os.path.dirname(__file__), "../nature/animals/models/")
PURPLE = "#8e5aaa"
WHITE = "#e9e6df"
MUZZLE = "#e8a3a6"
## Patches as ellipsoids, in the model's units: x left, y towards the tail (nose at -0.05, tail
## at 0.03), z up (back at 0.044). Middle, then radius. The two sides differ on purpose.
PATCHES = [
    ((0.011, 0.000, 0.037), (0.012, 0.0125, 0.0115)),
    ((0.010, 0.0255, 0.036), (0.008, 0.0065, 0.0100)),
    ((-0.011, 0.0085, 0.036), (0.012, 0.0140, 0.0110)),
    ((-0.011, -0.0165, 0.031), (0.008, 0.0065, 0.0075)),
]
## Head and neck are purple in front of this; the edge leans back towards the top.
NECK = -0.0285
NECK_LEAN = 0.45


def linear(color):
    parts = [int(color[i:i + 2], 16) / 255 for i in (1, 3, 5)]
    return [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in parts] + [1.0]


def is_inside(point):
    """Above 0 in a purple patch."""
    x, y, z = point
    # Uneven edges.
    wave = 0.13 * math.sin(520 * y + 300 * z) + 0.10 * math.sin(610 * z - 250 * y + 2.0)
    best = (NECK - y + NECK_LEAN * (z - 0.035)) / 0.010 + wave
    for middle, radius in PATCHES:
        away = math.sqrt(sum(((p - m) / r) ** 2 for p, m, r in zip(point, middle, radius)))
        best = max(best, 1.0 - away + wave)
    return best


def blend(a, b, t):
    """The vertex between two others; at most four bones, as everywhere."""
    weights = {}
    for vertex, share in ((a, 1 - t), (b, t)):
        for joint, weight in zip(vertex["JOINTS_0"], vertex["WEIGHTS_0"]):
            weights[int(joint)] = weights.get(int(joint), 0.0) + float(weight) * share
    top = sorted(weights.items(), key=lambda item: -item[1])[:4]
    top += [(0, 0.0)] * (4 - len(top))
    total = sum(weight for _, weight in top)
    normal = a["NORMAL"] * (1 - t) + b["NORMAL"] * t
    return {"POSITION": a["POSITION"] * (1 - t) + b["POSITION"] * t,
            "NORMAL": normal / max(np.linalg.norm(normal), 1e-9),
            "JOINTS_0": [joint for joint, _ in top], "WEIGHTS_0": [weight / total for _, weight in top]}


def cut(a, b):
    """Where the edge between two vertices crosses a patch's edge. The same from both sides, so
    that no gap opens between two triangles."""
    if tuple(a["POSITION"]) > tuple(b["POSITION"]):
        a, b = b, a
    low, high = 0.0, 1.0
    first = is_inside(a["POSITION"]) > 0
    for _ in range(20):
        t = (low + high) / 2
        if (is_inside(a["POSITION"] * (1 - t) + b["POSITION"] * t) > 0) == first:
            low = t
        else:
            high = t
    return blend(a, b, min(max(low, 0.02), 0.98))


def main():
    data = open(FOLDER + "cow.glb", "rb").read()
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    binary = bytearray(data[28 + length:])
    sizes = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}
    kinds = {5126: "<f4", 5123: "<u2", 5125: "<u4", 5121: "u1"}

    def read(index):
        accessor = gltf["accessors"][index]
        view = gltf["bufferViews"][accessor["bufferView"]]
        kind = np.dtype(kinds[accessor["componentType"]])
        width = sizes[accessor["type"]]
        stride = view.get("byteStride") or width * kind.itemsize
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        return np.ndarray((accessor["count"], width), kind, binary, offset, (stride, kind.itemsize)).copy()

    def write(values, kind, component, shape, target):
        values = np.array(values, kind)
        binary.extend(b"\0" * (-len(binary) % 4))
        gltf["bufferViews"].append({"buffer": 0, "byteOffset": len(binary), "byteLength": values.nbytes, "target": target})
        binary.extend(values.tobytes())
        accessor = {"bufferView": len(gltf["bufferViews"]) - 1, "componentType": component, "count": len(values), "type": shape}
        if shape == "VEC3":
            accessor.update(min=values.min(0).tolist(), max=values.max(0).tolist())
        gltf["accessors"].append(accessor)
        return len(gltf["accessors"]) - 1

    names = [material["name"] for material in gltf["materials"]]
    primitives = gltf["meshes"][0]["primitives"]
    main_part = next(p for p in primitives if names[p["material"]] == "Main")
    arrays = {key: read(index) for key, index in main_part["attributes"].items()}
    vertices = [{key: values[i] for key, values in arrays.items()} for i in range(len(arrays["POSITION"]))]
    for vertex in vertices:
        weights = vertex["WEIGHTS_0"].astype(float)
        vertex["WEIGHTS_0"] = weights / weights.sum()

    parts = {True: [], False: []}
    for triangle in read(main_part["indices"]).reshape(-1, 3):
        corners = [vertices[i] for i in triangle]
        shapes = {True: [], False: []}
        for a, b in zip(corners, corners[1:] + corners[:1]):
            inside_a, inside_b = (is_inside(v["POSITION"]) > 0 for v in (a, b))
            shapes[inside_a].append(a)
            if inside_a != inside_b:
                middle = cut(a, b)
                shapes[True].append(middle)
                shapes[False].append(middle)
        for inside, shape in shapes.items():
            for i in range(1, len(shape) - 1):
                parts[inside] += [shape[0], shape[i], shape[i + 1]]

    gltf["materials"].append(json.loads(json.dumps(gltf["materials"][main_part["material"]])))
    gltf["materials"][-1]["name"] = "Patches"
    primitives.remove(main_part)
    for inside, material in ((False, main_part["material"]), (True, len(gltf["materials"]) - 1)):
        # Equal vertices once.
        known, order, indices = {}, [], []
        for vertex in parts[inside]:
            key = tuple(np.round(np.concatenate([vertex["POSITION"] * 1e6, vertex["NORMAL"] * 1e3]), 0))
            if key not in known:
                known[key] = len(order)
                order.append(vertex)
            indices.append(known[key])
        primitives.append({"material": material, "attributes": {
            "POSITION": write([v["POSITION"] for v in order], "<f4", 5126, "VEC3", 34962),
            "NORMAL": write([v["NORMAL"] for v in order], "<f4", 5126, "VEC3", 34962),
            "JOINTS_0": write([v["JOINTS_0"] for v in order], "<u2", 5123, "VEC4", 34962),
            "WEIGHTS_0": write([v["WEIGHTS_0"] for v in order], "<f4", 5126, "VEC4", 34962)},
            "indices": write(indices, "<u2", 5123, "SCALAR", 34963)})
        print("%s: %d triangles" % (gltf["materials"][material]["name"], len(indices) // 3))
    colors = {"Main": WHITE, "Main_Light": WHITE, "Patches": PURPLE, "Muzzle": MUZZLE}
    for material in gltf["materials"]:
        if material["name"] in colors:
            material["pbrMetallicRoughness"]["baseColorFactor"] = linear(colors[material["name"]])

    # The brown cow's body stays in the file's data otherwise: keep only what is used.
    users = [(p["attributes"], key) for p in primitives for key in p["attributes"]]
    users += [(p, "indices") for p in primitives]
    users += [(skin, "inverseBindMatrices") for skin in gltf["skins"]]
    users += [(s, key) for a in gltf["animations"] for s in a["samplers"] for key in ("input", "output")]
    used = sorted({holder[key] for holder, key in users})
    views = sorted({gltf["accessors"][i]["bufferView"] for i in used})
    packed = bytearray()
    for i in views:
        view = gltf["bufferViews"][i]
        begin = view.get("byteOffset", 0)
        packed.extend(b"\0" * (-len(packed) % 4))
        view["byteOffset"] = len(packed)
        packed.extend(binary[begin:begin + view["byteLength"]])
    for holder, key in users:
        holder[key] = used.index(holder[key])
    gltf["accessors"] = [gltf["accessors"][i] for i in used]
    for accessor in gltf["accessors"]:
        accessor["bufferView"] = views.index(accessor["bufferView"])
    gltf["bufferViews"] = [gltf["bufferViews"][i] for i in views]
    packed.extend(b"\0" * (-len(packed) % 4))
    gltf["buffers"] = [{"byteLength": len(packed)}]
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(FOLDER + "purple_cow.glb", "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(packed)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(packed), b"BIN\0") + packed)


if __name__ == "__main__":
    main()
