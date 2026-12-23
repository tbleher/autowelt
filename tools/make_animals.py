"""Prepares the models of Quaternius' Ultimate Animated Animal Pack and Animated Dinosaur Pack (GLB).

Usage: python3 tools/make_animals.py <folder with the .glb files>

The files contain every animation twice and some that the game does not use.
Keeping only the needed ones makes the files much smaller. The materials become matt.
"""
import json
import pathlib
import struct
import sys

TARGET = pathlib.Path(__file__).resolve().parent.parent / "nature/animals/models"
KEEP = {"Walk", "Gallop", "Idle", "Idle_2", "Eating", "Idle_HitReact_Left", "Attack_Headbutt"}
# What the dinosaurs' animations are called here, after "Armature|TRex_".
DINOSAURS = {"Walk": "Walk", "Run": "Gallop", "Idle": "Idle", "Attack": "Attack_Headbutt"}


def convert(path):
    data = path.read_bytes()
    size = struct.unpack_from("<I", data, 12)[0]
    gltf = json.loads(data[20:20 + size])
    old = data[28 + size:]
    for animation in gltf["animations"]:
        if animation["name"].startswith("Armature|"):
            animation["name"] = DINOSAURS.get(animation["name"].rsplit("_", 1)[1])
    gltf["animations"] = [a for a in gltf["animations"] if a["name"] in KEEP]

    for material in gltf["materials"]:  # fur does not shine
        material.setdefault("pbrMetallicRoughness", {}).update(metallicFactor=0.0, roughnessFactor=1.0)

    # Collect every place that refers to an accessor.
    users = []
    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            users += [(primitive["attributes"], key) for key in primitive["attributes"]]
            users.append((primitive, "indices"))
            for target in primitive.get("targets", []):
                users += [(target, key) for key in target]
    users += [(skin, "inverseBindMatrices") for skin in gltf.get("skins", [])]
    for animation in gltf["animations"]:
        for sampler in animation["samplers"]:
            users += [(sampler, "input"), (sampler, "output")]

    used = sorted({holder[key] for holder, key in users})
    views = sorted({gltf["accessors"][i]["bufferView"] for i in used})
    new = bytearray()
    for i in views:
        view = gltf["bufferViews"][i]
        start = view.get("byteOffset", 0)
        new += b"\0" * (-len(new) % 4)
        view["byteOffset"] = len(new)
        new += old[start:start + view["byteLength"]]
    for holder, key in users:
        holder[key] = used.index(holder[key])
    gltf["accessors"] = [gltf["accessors"][i] for i in used]
    for accessor in gltf["accessors"]:
        assert "sparse" not in accessor
        accessor["bufferView"] = views.index(accessor["bufferView"])
    gltf["bufferViews"] = [gltf["bufferViews"][i] for i in views]
    new += b"\0" * (-len(new) % 4)
    gltf["buffers"] = [{"byteLength": len(new)}]

    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    name = path.stem.lower().replace(" ", "_").replace("-", "_") + ".glb"
    with open(TARGET / name, "wb") as file:
        file.write(struct.pack("<4sII", b"glTF", 2, 28 + len(text) + len(new)))
        file.write(struct.pack("<I4s", len(text), b"JSON") + text)
        file.write(struct.pack("<I4s", len(new), b"BIN\0") + bytes(new))


TARGET.mkdir(parents=True, exist_ok=True)
for source in sorted(pathlib.Path(sys.argv[1]).glob("*.glb")):
    convert(source)
