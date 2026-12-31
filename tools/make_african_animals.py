#!/usr/bin/env python3
"""Prepares Polyfork's African animals, dinosaurs, the Alpine ibex, the little dragon and the winged horse (CC BY 4.0, https://polyfork.dev), which have the same names of bones.

    python3 -I tools/make_african_animals.py <folder with elephant.glb, giraffe.glb, ...>    then --import

"Run" becomes "Gallop", as the game calls it, and the animations that the models lack are added by
turning the bones ("Run" also gets a wider stride): "Eating" (the zebra grazes, the elephant puts its trunk to its mouth, the giraffe
chews high up) and "Attack_Headbutt" (the lion strikes, the crocodile snaps, the buffalo tosses its horns). The coats become matt.
The buffalo is Polyfork's Asian water buffalo (https://polyfork.dev/asset/water-buffalo-base, here buffalo.glb), made into
an African one: dark brown, and with horns that meet on the forehead, hang down and turn up at the ends.
The winged horse (https://polyfork.dev/asset/winged-horse-337975, here winged_horse.glb) gets a warmer coat and golden tips.
Tracks that move nothing are left out, which makes the files much smaller.
"""
import json
import os
import struct
import sys

import numpy as np

TARGET = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../nature/animals/models")
# Bones, nest and geyser of the same kit (https://polyfork.dev/kit/prehistoric-valley-8638dc), here with these names.
RELICS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../world/savanna/relics")
RELIC_NAMES = ["nest", "hatching_egg", "ribcage", "skull", "geyser"]
# The savanna's sun bleaches light browns: the kit's colours get this much darker and more saturated.
DARKER = 0.55
STRONGER = 1.45
# Clear height under the spine of the ribcage, unscaled; the scene makes it 4 times as big.
SPINE_HEIGHT = 1.0
DEEPENED = ["brachiosaurus", "ankylosaurus", "pteranodon"]
# The same, but less: more saturated by the first number, and darker by the second.
DEEPENED_LESS = {"ibex": (1.4, 0.7), "dragon": (1.15, 0.75)}
# When in "Fly" the wings are stretched out level, for "Glide".
GLIDE_AT = {"pteranodon": 0.3, "winged_horse": 0.2}
# "Fly fast" for models without one: "Fly", so much faster.
FLY_FASTER = {"winged_horse": 1.35}
# Of these models' animations only every so many keys are kept: 30 instead of 120 per second.
FEWER_KEYS = {"winged_horse": 4}
# Of the winged horse (linear).
GOLD = np.array([0.80, 0.50, 0.14])
CREAM = np.array([1.0, 0.93, 0.82])

# New animations: length in seconds, then per bone its turns in degrees around the animal's
# left-right axis (positive = nose down, trunk towards the mouth) at evenly spread times. "Tail:y" turns to the side.
NEW = {
    "zebra": {"Eating": (3.0, {"Chest": [8, 8], "LeftFrontUpLeg": [-8, -8], "RightFrontUpLeg": [-8, -8],
                                 "Neck": [75, 72, 76, 73, 75], "Head": [-20, -20], "Jaw": [0, 9, 0, 9, 0, 9, 0, 9, 0]})},
    "giraffe": {"Eating": (4.0, {"Neck": [-8, -5, -8], "Head": [-14, -20, -14], "Jaw": [0, 9, 0, 9, 0, 9, 0, 9, 0]})},
    "elephant": {"Eating": (6.0, {"Trunk": [0, 14, 20, 0, -12, -12, 0], "TrunkMid": [0, 0, 10, 45, 75, 75, 0],
                                  "TrunkTip": [0, -15, 35, 60, 80, 70, 0], "Jaw": [0, 0, 0, 0, 14, 8, 0]})},
    "lion": {"Attack_Headbutt": (1.0, {"Chest": [0, -16, 6, 0, 0], "Neck": [0, -18, 22, 6, 0], "Head": [0, -10, 0, 0, 0],
                                       "Jaw": [0, 34, 30, 4, 0]})},
    "crocodile": {"Attack_Headbutt": (0.9, {"Neck": [0, -14, 4, 0, 0], "Head": [0, -18, 6, 0, 0], "Jaw": [0, 42, 0, 0, 0]})},
    "brachiosaurus": {"Eating": (6.0, {"Neck2": [0, 6, 8, 6, 0], "Neck4": [0, 8, 12, 9, 0], "Neck6": [0, 8, 12, 9, 0],
                                         "Head": [0, 8, 4, 10, 0], "Jaw": [0, 0, 12, 2, 12, 2, 12, 0, 0]})},
    "ankylosaurus": {"Eating": (4.0, {"Neck": [22, 20, 23, 21, 22], "Head": [22, 24, 22], "Jaw": [0, 10, 0, 10, 0, 10, 0, 10, 0]}),
                     "Attack_Tail": (1.3, {"Spine:y": [0, 6, -8, 0, 0], "Tail:y": [0, 48, -55, -12, 0], "TailTip:y": [0, 32, -48, -10, 0]})},
    "pteranodon": {},
    "dragon": {},
    "winged_horse": {"Eating": (3.5, {"Chest": [8, 8], "LeftFrontUpLeg": [-8, -8], "RightFrontUpLeg": [-8, -8],
                                        "Neck": [116, 113, 117, 114, 116], "Head": [-72, -72], "Jaw": [0, 8, 0, 8, 0, 8, 0, 8, 0]})},
    "ibex": {"Eating": (3.0, {"Chest": [14, 14], "LeftFrontUpLeg": [-14, -14], "RightFrontUpLeg": [-14, -14],
                                "Neck": [88, 85, 89, 86, 88], "Head": [-30, -30], "Jaw": [0, 9, 0, 9, 0, 9, 0, 9, 0]})},
    "buffalo": {"Eating": (3.5, {"Chest": [6, 6], "LeftFrontUpLeg": [-6, -6], "RightFrontUpLeg": [-6, -6],
                                   "Neck": [52, 50, 53, 51, 52], "Head": [-12, -12], "Jaw": [0, 8, 0, 8, 0, 8, 0, 8, 0]}),
                "Attack_Headbutt": (1.0, {"Chest": [0, 6, -8, 0, 0], "Neck": [0, 30, -20, -4, 0], "Head": [0, 16, -22, -4, 0]})},
}

# How much further the upper legs swing in the gallop, as the animals run faster here than their steps are long.
WIDER = {"zebra": 1.5, "giraffe": 1.5, "lion": 1.5, "buffalo": 2.0, "ankylosaurus": 1.5, "ibex": 1.8, "dragon": 2.0}
# The same for the walk.
WIDER_WALK = {"buffalo": 1.7, "ibex": 1.8, "dragon": 1.8}
# How much faster these animations run, for models whose steps are slow.
FASTER = {("dragon", "Run"): 2.2, ("dragon", "Walk"): 1.5}

# The buffalo's coat and horns (linear), and the middle line of its left horn from the forehead to the tip with the
# horn's radius there.
BUFFALO_COAT = np.array([0.075, 0.052, 0.040])
BUFFALO_HORN = np.array([0.150, 0.125, 0.098])
BUFFALO_HORNS = np.array([[0.000, 1.150, 0.690, 0.075], [0.060, 1.165, 0.690, 0.092], [0.150, 1.150, 0.675, 0.088],
                          [0.250, 1.090, 0.645, 0.070], [0.340, 1.030, 0.610, 0.058], [0.420, 1.015, 0.570, 0.049],
                          [0.480, 1.060, 0.535, 0.041], [0.500, 1.130, 0.510, 0.032], [0.480, 1.200, 0.500, 0.022],
                          [0.440, 1.250, 0.500, 0.011], [0.410, 1.270, 0.500, 0.002]])


class Model:
    def __init__(self, path):
        data = open(path, "rb").read()
        length = struct.unpack_from("<I", data, 12)[0]
        self.gltf = json.loads(data[20:20 + length])
        self.old = data[28 + length:]
        self.new = bytearray()
        self.views = []
        self.accessors = []
        self.moved = {}
        self.bones = {node.get("name"): i for i, node in enumerate(self.gltf["nodes"])}

    def read(self, index):
        accessor = self.gltf["accessors"][index]
        view = self.gltf["bufferViews"][accessor["bufferView"]]
        assert "sparse" not in accessor
        kind = {5120: "i1", 5121: "u1", 5122: "<i2", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[accessor["componentType"]]
        width = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}[accessor["type"]]
        start = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        size = np.dtype(kind).itemsize
        steps = (view.get("byteStride", size * width), size)
        return np.ndarray((accessor["count"], width), kind, self.old, start, steps).copy()

    def write(self, values, like, view_extra=None):
        """Adds an accessor with these values; `like` gives its types."""
        self.new += b"\0" * (-len(self.new) % 4)
        # The vertices' values must begin at multiples of four bytes.
        size = values.shape[1] * values.itemsize
        if view_extra and size % 4:
            step = size + 4 - size % 4
            view_extra = {**view_extra, "byteStride": step}
            values_raw = np.zeros((len(values), step), "u1")
            values_raw[:, :size] = np.frombuffer(values.tobytes(), "u1").reshape(-1, size)
            raw = values_raw.tobytes()
        else:
            raw = values.tobytes()
        self.views.append({"buffer": 0, "byteOffset": len(self.new), "byteLength": len(raw), **(view_extra or {})})
        self.new += raw
        accessor = {k: like[k] for k in ("componentType", "type", "normalized") if k in like}
        accessor.update(bufferView=len(self.views) - 1, count=len(values))
        if "min" in like:
            accessor.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
        self.accessors.append(accessor)
        return len(self.accessors) - 1

    def keep(self, index):
        if index not in self.moved:
            like = self.gltf["accessors"][index]
            view = self.gltf["bufferViews"][like["bufferView"]]
            self.moved[index] = self.write(self.read(index), like, {"target": view["target"]} if "target" in view else None)
        return self.moved[index]


def turn_x(degrees):
    half = np.radians(np.asarray(degrees, float)) / 2
    return np.stack([np.sin(half), np.zeros_like(half), np.zeros_like(half), np.cos(half)], -1)


def turn_y(degrees):
    return turn_x(degrees)[..., [1, 0, 2, 3]]


def times(a, b):
    """Product of quaternions (x, y, z, w)."""
    x1, y1, z1, w1 = np.moveaxis(a, -1, 0)
    x2, y2, z2, w2 = np.moveaxis(b, -1, 0)
    return np.stack([w1 * x2 + x1 * w2 + y1 * z2 - z1 * y2, w1 * y2 - x1 * z2 + y1 * w2 + z1 * x2,
                     w1 * z2 + x1 * y2 - y1 * x2 + z1 * w2, w1 * w2 - x1 * x2 - y1 * y2 - z1 * z2], -1)


def widen(keys, by):
    """Turns `by` times as far."""
    keys = np.where(keys[:, 3:] < 0, -keys, keys).astype(float)
    half = np.arccos(np.clip(keys[:, 3:], -1, 1))
    axis = np.divide(keys[:, :3], np.sin(half), out=np.zeros((len(keys), 3)), where=np.sin(half) > 1e-5)
    return np.hstack([axis * np.sin(half * by), np.cos(half * by)]).astype("<f4")


def smooth(values, count):
    """The values at even times, blended softly, as `count` keys."""
    at = np.linspace(0, len(values) - 1, count)
    low = np.minimum(at.astype(int), len(values) - 2)
    t = at - low
    values = np.asarray(values, float)
    return values[low] + (values[low + 1] - values[low]) * t * t * (3 - 2 * t)


def along(line, share):
    """The place at a share (0 to 1) of a line's points, and the direction there."""
    at = np.clip(share, 0, 1) * (len(line) - 1)
    low = np.minimum(at.astype(int), len(line) - 2)
    step = line[low + 1] - line[low]
    return line[low] + step * (at - low)[:, None], step


def turn_between(a, b, vectors):
    """Turns the vectors as a turns into b."""
    a = a / np.linalg.norm(a, axis=1, keepdims=True)
    b = b / np.linalg.norm(b, axis=1, keepdims=True)
    cross, dot = np.cross(a, b), (a * b).sum(1, keepdims=True)
    return vectors + np.cross(cross, vectors) + np.cross(cross, np.cross(cross, vectors)) / (1 + dot)


def make_african(model, attributes):
    """Turns the water buffalo into an African one. Its triangles share no vertices."""
    accessors = model.gltf["accessors"]
    places = model.read(attributes["POSITION"])
    colors = model.read(attributes["COLOR_0"])
    normals = model.read(attributes["NORMAL"])
    # The horns are tubes of their own, in a colour of their own; ten rings of vertices each.
    horn = np.abs(colors - [0.14, 0.15, 0.17]).max(1) < 0.006
    assert horn.sum() == 768
    old_line = np.array([[0.029, 1.055, 0.690], [0.058, 1.064, 0.697], [0.159, 1.068, 0.680], [0.274, 1.067, 0.631], [0.379, 1.074, 0.573],
                         [0.446, 1.095, 0.519], [0.475, 1.133, 0.479], [0.469, 1.170, 0.447], [0.447, 1.203, 0.420],
                         [0.416, 1.231, 0.399], [0.385, 1.254, 0.383]])
    old_radius = np.array([0.068, 0.068, 0.079, 0.079, 0.066, 0.050, 0.039, 0.031, 0.023, 0.014, 0.005])
    side = np.where(places[horn][:, :1] < 0, -1.0, 1.0)
    points = places[horn] * np.hstack([side, np.ones((768, 2))])
    # Where along the horn each vertex is: the nearest place of its middle line.
    shares = np.linspace(0, 1, 1001)
    middles, _ = along(old_line, shares)
    share = shares[np.linalg.norm(points[:, None] - middles[None], axis=2).argmin(1)]
    old, old_way = along(old_line, share)
    new, new_way = along(BUFFALO_HORNS[:, :3], share)
    grow = np.interp(share, np.linspace(0, 1, 11), BUFFALO_HORNS[:, 3] / old_radius)[:, None]
    points = new + turn_between(old_way, new_way, points - old) * np.minimum(grow, 1.6)
    points[:, 0] = np.maximum(points[:, 0], 0.004)
    places[horn] = points * np.hstack([side, np.ones((768, 2))])
    triangles = places[horn].reshape(-1, 3, 3)
    flat = np.cross(triangles[:, 1] - triangles[:, 0], triangles[:, 2] - triangles[:, 0])
    flat /= np.maximum(np.linalg.norm(flat, axis=1, keepdims=True), 1e-12)
    normals[horn] = np.repeat(flat, 3, axis=0)
    # The coat keeps its lighter and darker parts; eyes and mouth stay as they are.
    coat = ~horn & (colors[:, 2] > 0.1)
    light = colors.mean(1, keepdims=True) / 0.22
    colors[coat] = (light * BUFFALO_COAT)[coat]
    colors[horn] = BUFFALO_HORN
    changed = {"POSITION": places, "COLOR_0": colors, "NORMAL": normals}
    for name, values in changed.items():
        model.moved[attributes[name]] = model.write(values.astype("<f4"), accessors[attributes[name]], {"target": 34962})


def deepen(colors, stronger=STRONGER, darker=DARKER):
    """Darker and stronger, and as screen colours, which look the same in both renderers (see nature/screen_colors.gd)."""
    grey = colors @ np.array([0.2126, 0.7152, 0.0722])
    linear = np.clip(grey[:, None] + (colors - grey[:, None]) * stronger, 0.004, 1) * darker
    return np.where(linear <= 0.0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - 0.055).astype("<f4")


def gild(model, primitive):
    """The winged horse is white all over: a warmer coat, pale gold for mane and tail, and gold at hooves and wing tips."""
    attributes = primitive["attributes"]
    places, colors = model.read(attributes["POSITION"]), model.read(attributes["COLOR_0"])[:, :3].astype(float)
    joints, weights = model.read(attributes["JOINTS_0"]), model.read(attributes["WEIGHTS_0"])
    bones = np.array([model.gltf["nodes"][i]["name"] for i in model.gltf["skins"][0]["joints"]])
    bone = bones[joints[np.arange(len(joints)), weights.argmax(1)]]
    grey = colors.mean(1)
    result = colors * CREAM
    hair = (np.abs(grey - 0.777) < 0.02)
    result[hair] = (grey[:, None] * np.array([1.0, 0.80, 0.50]))[hair]
    hooves = places[:, 1] < 0.09
    result[hooves] = GOLD * 0.75
    # The folded wings point backwards, so the tips are at the back.
    tip = np.char.find(bone, "WingTip") >= 0
    share = np.clip((-0.55 - places[:, 2]) / 0.5, 0, 1)[:, None]
    result[tip] = (result * (1 - share) + GOLD * share)[tip]
    return deepen(result, 1.0, 0.92)


def mark_material(gltf):
    for material in gltf["materials"]:
        material["name"] = "ScreenColors"


def lift_ribs(corners, indices):
    """The spine ran down to the ground at both ends and blocked the way: raises those parts, with
    their ribs, until its underside is SPINE_HEIGHT above the ground everywhere."""
    middle = corners[np.abs(corners[:, 0]) < 0.1]
    ends = np.linspace(corners[:, 2].min(), corners[:, 2].max(), 15)
    centers = (ends[1:] + ends[:-1]) / 2
    low = [middle[np.abs(middle[:, 2] - z) < 0.2][:, 1].min() for z in centers]
    lifted = corners.copy()
    lifted[:, 1] += np.interp(corners[:, 2], centers, np.maximum(0, SPINE_HEIGHT - np.array(low)))
    faces = lifted[indices.reshape(-1, 3)]
    normals = np.zeros_like(lifted)
    np.add.at(normals, indices.reshape(-1), np.repeat(np.cross(faces[:, 1] - faces[:, 0], faces[:, 2] - faces[:, 0]), 3, axis=0))
    normals /= np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-9)
    return lifted.astype("<f4"), normals.astype("<f4")


def convert_relic(name, path):
    """Changes the colours, and the shape of the ribs, in place."""
    model = Model(path)
    data = bytearray(open(path, "rb").read())
    begin = len(data) - len(model.old)
    for mesh in model.gltf["meshes"]:
        for primitive in mesh["primitives"]:
            attributes = primitive["attributes"]
            changed = {"COLOR_0": deepen(model.read(attributes["COLOR_0"]))}
            if name == "ribcage":
                changed["POSITION"], changed["NORMAL"] = lift_ribs(model.read(attributes["POSITION"]), model.read(primitive["indices"]))
            for attribute, values in changed.items():
                accessor = model.gltf["accessors"][attributes[attribute]]
                view = model.gltf["bufferViews"][accessor["bufferView"]]
                assert accessor["componentType"] == 5126 and accessor["type"] == "VEC3" and view.get("byteStride", 12) == 12
                at = begin + view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
                raw = values.tobytes()
                data[at:at + len(raw)] = raw
                if "min" in accessor:
                    accessor.update(min=values.min(axis=0).tolist(), max=values.max(axis=0).tolist())
    mark_material(model.gltf)
    text = json.dumps(model.gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    rest = data[begin - 8:]
    data = struct.pack("<4sII", b"glTF", 2, 20 + len(text) + len(rest)) + struct.pack("<I4s", len(text), b"JSON") + text + rest
    with open(os.path.join(RELICS, name + ".glb"), "wb") as file:
        file.write(data)
    print("%-13s %4d kB" % (name, len(data) // 1024))


def convert(name, path):
    model = Model(path)
    gltf = model.gltf
    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            if name == "buffalo":
                make_african(model, primitive["attributes"])
            if name in DEEPENED or name in DEEPENED_LESS:
                mark_material(gltf)
                index = primitive["attributes"]["COLOR_0"]
                if index not in model.moved:
                    model.moved[index] = model.write(deepen(model.read(index), *DEEPENED_LESS.get(name, ())), gltf["accessors"][index], {"target": 34962})
            if name == "winged_horse":
                mark_material(gltf)
                index = primitive["attributes"]["COLOR_0"]
                model.moved[index] = model.write(gild(model, primitive), gltf["accessors"][index], {"target": 34962})
            primitive["attributes"] = {k: model.keep(v) for k, v in primitive["attributes"].items()}
            if "indices" in primitive:
                primitive["indices"] = model.keep(primitive["indices"])
    # Read before the numbers of the accessors change.
    original = Model(path)
    for skin in gltf["skins"]:
        skin["inverseBindMatrices"] = model.keep(skin["inverseBindMatrices"])
    default = {"translation": [0, 0, 0], "rotation": [0, 0, 0, 1], "scale": [1, 1, 1]}
    animations = []
    for animation in original.gltf["animations"]:
        channels, samplers = [], []
        for channel in animation["channels"]:
            sampler = animation["samplers"][channel["sampler"]]
            target = channel["target"]
            keys = original.read(sampler["output"])
            rest = gltf["nodes"][target["node"]].get(target["path"], default[target["path"]])
            if np.abs(keys - np.asarray(rest)).max() < 1e-4:
                continue
            bone = gltf["nodes"][target["node"]].get("name", "")
            fewer = FEWER_KEYS.get(name, 1)
            wider = {"Run": WIDER, "Walk": WIDER_WALK}.get(animation["name"], {}).get(name)
            if fewer > 1:
                output = model.write(keys[::fewer], original.gltf["accessors"][sampler["output"]])
            elif wider and bone.endswith("UpLeg") and target["path"] == "rotation":
                output = model.write(widen(keys, wider), {"componentType": 5126, "type": "VEC4"})
            else:
                output = model.keep(sampler["output"])
            clock = sampler["input"]
            faster = FASTER.get((name, animation["name"]))
            if fewer > 1:
                clock = model.write(original.read(clock)[::fewer], original.gltf["accessors"][clock])
            elif faster:
                clock = model.write((original.read(clock) / faster).astype("<f4"), original.gltf["accessors"][clock])
            else:
                clock = model.keep(clock)
            samplers.append({"input": clock, "output": output,
                             "interpolation": sampler.get("interpolation", "LINEAR")})
            channels.append({"sampler": len(samplers) - 1, "target": target})
        animations.append({"name": {"Run": "Gallop"}.get(animation["name"], animation["name"]), "channels": channels, "samplers": samplers})

    idle = next(a for a in original.gltf["animations"] if a["name"] == "Idle")
    for title, (length, turns) in NEW[name].items():
        count = int(length * 15) + 1
        clock = model.write(np.linspace(0, length, count, dtype="<f4").reshape(-1, 1), {"componentType": 5126, "type": "SCALAR", "min": 0})
        channels, samplers = [], []
        for bone, values in turns.items():
            bone, _, axis = bone.partition(":")
            node = model.bones[bone]
            # On top of how "Idle" begins, so that the change between them is small.
            start = np.array([0.0, 0, 0, 1])
            for channel in idle["channels"]:
                if channel["target"] == {"node": node, "path": "rotation"}:
                    start = original.read(idle["samplers"][channel["sampler"]]["output"])[0].astype(float)
            keys = times((turn_y if axis else turn_x)(smooth(values, count)), start).astype("<f4")
            samplers.append({"input": clock, "output": model.write(keys, {"componentType": 5126, "type": "VEC4"}), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": node, "path": "rotation"}})
        animations.append({"name": title, "channels": channels, "samplers": samplers})

    fly = next((a for a in original.gltf["animations"] if a["name"] == "Fly"), None)
    if fly:
        clock = model.write(np.array([[0], [1]], "<f4"), {"componentType": 5126, "type": "SCALAR", "min": 0})
        channels, samplers = [], []
        for channel in fly["channels"]:
            sampler = fly["samplers"][channel["sampler"]]
            at = np.abs(original.read(sampler["input"])[:, 0] - GLIDE_AT[name]).argmin()
            key = original.read(sampler["output"])[at]
            samplers.append({"input": clock, "output": model.write(np.stack([key, key]), original.gltf["accessors"][sampler["output"]]), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": channel["target"]})
        animations.append({"name": "Glide", "channels": channels, "samplers": samplers})
    if name in FLY_FASTER:
        channels, samplers = [], []
        for channel in fly["channels"]:
            sampler = fly["samplers"][channel["sampler"]]
            clock, output = original.read(sampler["input"])[::fewer], original.read(sampler["output"])[::fewer]
            samplers.append({"input": model.write((clock / FLY_FASTER[name]).astype("<f4"), original.gltf["accessors"][sampler["input"]]),
                             "output": model.write(output, original.gltf["accessors"][sampler["output"]]), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": channel["target"]})
        animations.append({"name": "Fly fast", "channels": channels, "samplers": samplers})

    gltf["animations"] = animations
    gltf["accessors"] = model.accessors
    gltf["bufferViews"] = model.views
    model.new += b"\0" * (-len(model.new) % 4)
    gltf["buffers"] = [{"byteLength": len(model.new)}]
    for material in gltf["materials"]:
        material["pbrMetallicRoughness"]["roughnessFactor"] = 1.0
    gltf["nodes"][0].pop("extras", None)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(os.path.join(TARGET, name + ".glb"), "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(model.new)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(model.new), b"BIN\0") + bytes(model.new))
    print("%-10s %4d kB, was %4d kB: %s" % (name, (len(text) + len(model.new)) // 1024, os.path.getsize(path) // 1024,
                                           [a["name"] for a in animations]))


if __name__ == "__main__":
    for animal in NEW:
        source = os.path.join(sys.argv[1], animal + ".glb")
        if os.path.exists(source):
            convert(animal, source)
    for relic in RELIC_NAMES:
        source = os.path.join(sys.argv[1], relic + ".glb")
        if os.path.exists(source):
            convert_relic(relic, source)
