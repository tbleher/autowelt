#!/usr/bin/env python3
"""Prepares Polyfork's African animals (CC BY 4.0, https://polyfork.dev), which all have the same bones.

    python3 -I tools/make_african_animals.py <folder with elephant.glb, giraffe.glb, ...>    then --import

"Run" becomes "Gallop", as the game calls it, and the animations that the models lack are added by
turning the bones ("Run" also gets a wider stride): "Eating" (the zebra grazes, the elephant puts its trunk to its mouth, the giraffe
chews high up) and "Attack_Headbutt" (the lion strikes, the crocodile snaps). The coats become matt.
Tracks that move nothing are left out, which makes the files much smaller.
"""
import json
import os
import struct
import sys

import numpy as np

TARGET = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../nature/animals/models")

# New animations: length in seconds, then per bone its turns in degrees around the animal's
# left-right axis (positive = nose down, trunk towards the mouth) at evenly spread times.
NEW = {
    "zebra": {"Eating": (3.0, {"Chest": [8, 8], "LeftFrontUpLeg": [-8, -8], "RightFrontUpLeg": [-8, -8],
                                 "Neck": [75, 72, 76, 73, 75], "Head": [-20, -20], "Jaw": [0, 9, 0, 9, 0, 9, 0, 9, 0]})},
    "giraffe": {"Eating": (4.0, {"Neck": [-8, -5, -8], "Head": [-14, -20, -14], "Jaw": [0, 9, 0, 9, 0, 9, 0, 9, 0]})},
    "elephant": {"Eating": (6.0, {"Trunk": [0, 14, 20, 0, -12, -12, 0], "TrunkMid": [0, 0, 10, 45, 75, 75, 0],
                                  "TrunkTip": [0, -15, 35, 60, 80, 70, 0], "Jaw": [0, 0, 0, 0, 14, 8, 0]})},
    "lion": {"Attack_Headbutt": (1.0, {"Chest": [0, -16, 6, 0, 0], "Neck": [0, -18, 22, 6, 0], "Head": [0, -10, 0, 0, 0],
                                       "Jaw": [0, 34, 30, 4, 0]})},
    "crocodile": {"Attack_Headbutt": (0.9, {"Neck": [0, -14, 4, 0, 0], "Head": [0, -18, 6, 0, 0], "Jaw": [0, 42, 0, 0, 0]})},
}

# How much further the upper legs swing in the gallop, as the animals run faster here than their steps are long.
WIDER = {"zebra": 1.5, "giraffe": 1.5, "lion": 1.5}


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


def convert(name, path):
    model = Model(path)
    gltf = model.gltf
    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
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
            if animation["name"] == "Run" and name in WIDER and bone.endswith("UpLeg") and target["path"] == "rotation":
                output = model.write(widen(keys, WIDER[name]), {"componentType": 5126, "type": "VEC4"})
            else:
                output = model.keep(sampler["output"])
            samplers.append({"input": model.keep(sampler["input"]), "output": output,
                             "interpolation": sampler.get("interpolation", "LINEAR")})
            channels.append({"sampler": len(samplers) - 1, "target": target})
        animations.append({"name": {"Run": "Gallop"}.get(animation["name"], animation["name"]), "channels": channels, "samplers": samplers})

    idle = next(a for a in original.gltf["animations"] if a["name"] == "Idle")
    for title, (length, turns) in NEW[name].items():
        count = int(length * 15) + 1
        clock = model.write(np.linspace(0, length, count, dtype="<f4").reshape(-1, 1), {"componentType": 5126, "type": "SCALAR", "min": 0})
        channels, samplers = [], []
        for bone, values in turns.items():
            node = model.bones[bone]
            # On top of how "Idle" begins, so that the change between them is small.
            start = np.array([0.0, 0, 0, 1])
            for channel in idle["channels"]:
                if channel["target"] == {"node": node, "path": "rotation"}:
                    start = original.read(idle["samplers"][channel["sampler"]]["output"])[0].astype(float)
            keys = times(turn_x(smooth(values, count)), start).astype("<f4")
            samplers.append({"input": clock, "output": model.write(keys, {"componentType": 5126, "type": "VEC4"}), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": node, "path": "rotation"}})
        animations.append({"name": title, "channels": channels, "samplers": samplers})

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
