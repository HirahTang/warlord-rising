#!/usr/bin/env python3
"""把 Quaternius Universal Animation Library（CC0）的人体模型处理成游戏用的版本：
按骨骼给每个顶点烘一层分区色（COLOR_0：R 皮肤 / G 上衣 / B 裤 / 其余为靴；A = 0 表示头部，游戏里不画，换成 assets/head 的头），只留用得着的动作。

用法： python3 tools/prep_mannequin.py <AnimationLibrary_Godot_Standard.gltf 所在目录>
产物： assets/mannequin/mannequin.gltf + mannequin.bin
"""
import json, struct, sys, os

KEEP = {"A_TPose", "Idle_Loop", "Walk_Loop", "Jog_Fwd_Loop", "Sprint_Loop", "Death01", "Hit_Chest", "Hit_Head",
        "Roll", "Sword_Idle", "Sword_Attack", "Crouch_Idle_Loop", "Sitting_Idle_Loop", "Jump_Start", "Jump_Land"}
src = sys.argv[1]
out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "mannequin")
d = json.load(open(os.path.join(src, "AnimationLibrary_Godot_Standard.gltf")))
buf = bytearray(open(os.path.join(src, "AnimationLibrary_Godot_Standard.bin"), "rb").read())
names = [d["nodes"][j]["name"] for j in d["skins"][0]["joints"]]

def region(bone):
    b = bone.replace("DEF-", "")
    if b.startswith(("head", "neck", "hand", "f_", "thumb")):
        return (1, 0, 0, 1)      # 皮肤
    if b.startswith(("spine", "hips", "shoulder", "upper_arm", "forearm", "root")):
        return (0, 1, 0, 1)      # 上衣
    if b.startswith("thigh"):
        return (0, 0, 1, 1)      # 裤
    return (0, 0, 0, 1)          # 胫、足：靴

COMP = {5121: ("B", 1), 5123: ("H", 2), 5126: ("f", 4)}
def read(acc_i):
    a = d["accessors"][acc_i]
    bv = d["bufferViews"][a["bufferView"]]
    fmt, sz = COMP[a["componentType"]]
    n = {"VEC4": 4, "VEC3": 3, "VEC2": 2, "SCALAR": 1}[a["type"]]
    stride = bv.get("byteStride", sz * n)
    base = bv.get("byteOffset", 0) + a.get("byteOffset", 0)
    return [struct.unpack_from("<%d%s" % (n, fmt), buf, base + i * stride) for i in range(a["count"])]

for mesh in d["meshes"]:
    for prim in mesh["primitives"]:
        at = prim["attributes"]
        joints = read(at["JOINTS_0"])
        weights = read(at["WEIGHTS_0"])
        cols = bytearray()
        for js, ws in zip(joints, weights):
            c = [0.0, 0.0, 0.0]
            tot = sum(ws) or 1.0
            head_w = 0.0
            for j, w in zip(js, ws):
                r = region(names[j])
                for k in range(3):
                    c[k] += r[k] * w / tot
                if names[j] == "DEF-head":
                    head_w += w / tot
            cols += struct.pack("<4B", *[max(0, min(255, round(x * 255))) for x in c], 0 if head_w > 0.5 else 255)
        while len(buf) % 4:
            buf.append(0)
        d["bufferViews"].append({"buffer": 0, "byteOffset": len(buf), "byteLength": len(cols), "target": 34962})
        buf += cols
        d["accessors"].append({"bufferView": len(d["bufferViews"]) - 1, "componentType": 5121, "normalized": True,
                               "count": len(joints), "type": "VEC4"})
        at["COLOR_0"] = len(d["accessors"]) - 1

d["animations"] = [a for a in d["animations"] if a["name"] in KEEP]
d["buffers"][0] = {"byteLength": len(buf), "uri": "mannequin.bin"}
os.makedirs(out, exist_ok=True)
json.dump(d, open(os.path.join(out, "mannequin.gltf"), "w"), separators=(",", ":"))
open(os.path.join(out, "mannequin.bin"), "wb").write(buf)
print("joints", len(names), "anims", [a["name"] for a in d["animations"]])
