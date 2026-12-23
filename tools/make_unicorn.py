#!/usr/bin/env python3
"""Prepares Polyfork's unicorn (CC BY 4.0, https://polyfork.dev/asset/unicorn-base).

    python3 tools/make_unicorn.py <unicorn-base.glb>        then --import

"Run" becomes "Gallop", as the game calls it, with a wider stride, as the unicorn runs fast.
The coat becomes matt and shines a little by itself, as the unicorn is only there at night.
"""
import json
import math
import os
import struct
import sys

import numpy as np

TARGET = os.path.join(os.path.dirname(__file__), "../nature/animals/models/unicorn.glb")
## How much further the upper legs swing in the gallop.
WIDER = 1.6
UPPER_LEGS = {side + part for side in ("Left", "Right") for part in ("FrontUpLeg", "HindUpLeg")}
GLOW = [0.10, 0.075, 0.13]


def main():
    data = bytearray(open(sys.argv[1], "rb").read())
    length = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + length])
    binary = data[28 + length:]
    for animation in gltf["animations"]:
        if animation["name"] != "Run":
            continue
        animation["name"] = "Gallop"
        for channel in animation["channels"]:
            target = channel["target"]
            if target["path"] != "rotation" or gltf["nodes"][target["node"]]["name"] not in UPPER_LEGS:
                continue
            # The bones have no rotation at rest, so the keys are the swing itself.
            assert "rotation" not in gltf["nodes"][target["node"]]
            accessor = gltf["accessors"][animation["samplers"][channel["sampler"]]["output"]]
            view = gltf["bufferViews"][accessor["bufferView"]]
            assert accessor["componentType"] == 5126 and "byteStride" not in view
            keys = np.ndarray((accessor["count"], 4), "<f4", binary, view.get("byteOffset", 0) + accessor.get("byteOffset", 0))
            for key in keys:
                sign = -1.0 if key[3] < 0 else 1.0
                half = math.acos(min(sign * float(key[3]), 1.0))
                if half > 1e-5:
                    axis = sign * key[:3] / math.sin(half)
                    key[:3] = axis * math.sin(half * WIDER)
                    key[3] = math.cos(half * WIDER)
    for material in gltf["materials"]:
        material["pbrMetallicRoughness"]["roughnessFactor"] = 1.0
        material["emissiveFactor"] = GLOW
    gltf["nodes"][0].pop("extras", None)
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    with open(TARGET, "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(binary)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(binary), b"BIN\0") + binary)


if __name__ == "__main__":
    main()
