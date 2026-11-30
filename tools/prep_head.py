#!/usr/bin/env python3
"""从 MakeHuman（CC0）的人体网格切出头部，做成游戏用的头：
  - 套上“男、青年、东亚”的基础脸型；
  - 顶点色烘上分区：R 嘴唇 / G 眉 / B 须髯处 / A 头发（发际以内）；
  - 十八组脸型参数（每组一减一增两个形变），供捏脸与士兵的随机长相；
  - 两只眼球单独一块，用 MakeHuman 的眼睛贴图。
用法： python3 tools/prep_head.py <目录>   目录里放 base.obj、eye.obj、brown_eye.png 和 t/*.target
产物： assets/head/head.gltf + head.bin + brown_eye.png"""
import sys, os, json, struct, shutil
import numpy as np

SRC = sys.argv[1]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "head")
SCALE = 0.1 * 1.098          # MakeHuman 一单位 = 1 分米；人物按 1.83 米高
# 每组：[减, 增]，各是一串 target 名
SLIDERS = [
    (["head-scale-horiz-decr"], ["head-scale-horiz-incr"]),
    (["head-scale-vert-decr"], ["head-scale-vert-incr"]),
    (["head-fat-decr"], ["head-fat-incr"]),
    (["head-age-decr"], ["head-age-incr"]),
    (["head-round"], ["head-square"]),
    (["chin-width-decr"], ["chin-width-incr"]),
    (["chin-height-decr"], ["chin-height-incr"]),
    (["chin-prominent-decr"], ["chin-prominent-incr"]),
    (["l-cheek-bones-decr", "r-cheek-bones-decr"], ["l-cheek-bones-incr", "r-cheek-bones-incr"]),
    (["nose-scale-horiz-decr"], ["nose-scale-horiz-incr"]),
    (["nose-scale-depth-decr"], ["nose-scale-depth-incr"]),
    (["nose-scale-vert-decr"], ["nose-scale-vert-incr"]),
    (["l-eye-scale-decr", "r-eye-scale-decr"], ["l-eye-scale-incr", "r-eye-scale-incr"]),
    (["l-eye-corner2-down", "r-eye-corner2-down"], ["l-eye-corner2-up", "r-eye-corner2-up"]),
    (["mouth-scale-horiz-decr"], ["mouth-scale-horiz-incr"]),
    (["mouth-upperlip-volume-decr", "mouth-lowerlip-volume-decr"], ["mouth-upperlip-volume-incr", "mouth-lowerlip-volume-incr"]),
    (["eyebrows-trans-down"], ["eyebrows-trans-up"]),
    (["eyebrows-angle-down"], ["eyebrows-angle-up"]),
]


def read_obj(path, want_group=None):
    v, vt, faces, groups = [], [], [], {}
    cur = None
    for ln in open(path):
        if ln.startswith("v "):
            v.append([float(x) for x in ln.split()[1:4]])
        elif ln.startswith("vt "):
            vt.append([float(x) for x in ln.split()[1:3]])
        elif ln.startswith("g "):
            cur = ln.split()[1]
        elif ln.startswith("f "):
            f = [tuple(int(a) - 1 if a else -1 for a in (t.split("/") + ["", ""])[:2]) for t in ln.split()[1:]]
            groups.setdefault(cur, []).append(f)
    return np.array(v, np.float64), np.array(vt, np.float64) if vt else np.zeros((0, 2)), groups


def target(name, n):
    d = np.zeros((n, 3))
    for ln in open(os.path.join(SRC, "t", name + ".target")):
        if ln.startswith("#") or not ln.strip():
            continue
        p = ln.split()
        d[int(p[0])] = [float(p[1]), float(p[2]), float(p[3])]
    return d


V, VT, G = read_obj(os.path.join(SRC, "base.obj"))
N = len(V)
V = V + target("universal-male-young-averagemuscle-averageweight", N) + target("asian-male-young", N)
body = G["body"]
eye_c = [V[sorted({i for f in G["helper-%s-eye" % s] for i, _ in f})].mean(axis=0) for s in ("l", "r")]
eye_r = np.ptp(V[sorted({i for f in G["helper-l-eye"] for i, _ in f})], axis=0).max() / 2
top = V[[i for f in body for i, _ in f]][:, 1].max()
ycut = eye_c[0][1] - 1.66          # 颈中
keep = [f for f in body if all(V[i][1] > ycut for i, _ in f)]
ids = sorted({i for f in keep for i, _ in f})
remap = {i: k for k, i in enumerate(ids)}
P = V[ids].copy()
# 颈根往里收，好塞进衣领里
tuck = np.clip((eye_c[0][1] - 1.2 - P[:, 1]) / 0.42, 0, 1)
zc = P[P[:, 1] < ycut + 0.15][:, 2].mean()
P[:, 0] *= 1.0 - 0.42 * tuck
P[:, 2] = zc + (P[:, 2] - zc) * (1.0 - 0.42 * tuck)
tris = []
for f in keep:
    q = [remap[i] for i, _ in f]
    for k in range(1, len(q) - 1):
        tris.append([q[0], q[k], q[k + 1]])
tris = np.array(tris, np.uint32)


def normals(pos, tri):
    n = np.zeros_like(pos)
    fn = np.cross(pos[tri[:, 1]] - pos[tri[:, 0]], pos[tri[:, 2]] - pos[tri[:, 0]])
    for k in range(3):
        np.add.at(n, tri[:, k], fn)
    ln = np.linalg.norm(n, axis=1, keepdims=True)
    return n / np.maximum(ln, 1e-9)


def region(names, thresh):
    """某几个 target 动得最厉害的那些顶点 = 这个部位"""
    m = np.zeros(len(ids))
    for nm in names:
        d = np.linalg.norm(target(nm, N)[ids], axis=1)
        m = np.maximum(m, d / max(d.max(), 1e-9))
    return np.clip((m - thresh) / max(1e-6, 1.0 - thresh) * 2.5, 0, 1)


lips = region(["mouth-upperlip-volume-incr", "mouth-lowerlip-volume-incr"], 0.35)
x, y, z = P[:, 0], P[:, 1], P[:, 2]
ey = eye_c[0][1]
ez = eye_c[0][2]
ex = eye_c[0][0]
# 眉：眼上方一道弯弧，眉头低、眉峰高、眉梢略垂
ax = np.abs(x)
u = (ax - (ex - 0.2)) / 0.5                      # 0 眉头 … 1 眉梢
arch = ey + 0.2 + 0.085 * np.sin(np.clip(u, 0, 1) * np.pi * 0.72)
brow = np.clip(1.6 - np.abs(y - arch) / 0.06, 0, 1) * np.clip(u * 6.0, 0, 1) * np.clip((1.05 - u) * 5.0, 0, 1) * (z > ez - 0.35)
# 发际：前额高处起，绕过耳上，到后颈
front = np.clip((z - (ez - 0.75)) / 0.5, 0, 1)                      # 1 = 脸这一面
hair_line = (ey - 0.75) + front * (1.42 - 0.22 * np.clip(1.0 - ax / 0.55, 0, 1))      # 后脑到颈，前额留出，鬓角略低
hair = np.clip((y - hair_line) / 0.07, 0, 1)
ear = np.clip(1.0 - np.hypot(z - (ez - 1.05), y - (ey - 0.12)) / 0.42, 0, 1) * (ax > 0.62)      # 耳朵不长头发
hair *= 1.0 - np.clip(ear * 3.0, 0, 1)
beard = np.clip((ey - 0.62 - y) / 0.25, 0, 1) * np.clip((z - (ez - 0.95)) / 0.3, 0, 1) * (1.0 - lips)
beard = np.maximum(beard, np.clip(1.0 - np.abs(y - (ey - 0.66)) / 0.09, 0, 1) * np.clip(1.0 - np.abs(x) / 0.42, 0, 1) * np.clip((z - (ez - 0.3)) / 0.2, 0, 1) * (1.0 - lips))      # 唇上
col = np.stack([lips, brow, beard, hair], axis=1)

C = np.array([0.0, top - 0.93, 0.28])          # 输出坐标的原点：颅腔正中


def out_pos(p):
    return ((p - C) * SCALE).astype(np.float32)


buf = bytearray()
views, accs = [], []


def add(arr, target_kind=None, comp=5126, typ="VEC3", norm=False, minmax=False):
    global buf
    while len(buf) % 4:
        buf.append(0)
    raw = arr.tobytes()
    v = {"buffer": 0, "byteOffset": len(buf), "byteLength": len(raw)}
    if target_kind:
        v["target"] = target_kind
    views.append(v)
    buf += raw
    a = {"bufferView": len(views) - 1, "componentType": comp, "count": len(arr), "type": typ}
    if norm:
        a["normalized"] = True
    if minmax:
        a["min"] = [float(t) for t in arr.min(axis=0)]
        a["max"] = [float(t) for t in arr.max(axis=0)]
    accs.append(a)
    return len(accs) - 1


hp = out_pos(P)
a_pos = add(hp, 34962, minmax=True)
a_nrm = add(normals(P, tris).astype(np.float32), 34962)
a_col = add((np.clip(col, 0, 1) * 255).astype(np.uint8), 34962, comp=5121, typ="VEC4", norm=True)
a_uv = add(np.stack([(x - x.min()) / np.ptp(x), (y - y.min()) / np.ptp(y)], axis=1).astype(np.float32), 34962, typ="VEC2")
a_idx = add(tris.reshape(-1), 34963, comp=5125, typ="SCALAR")
names, tgt_head = [], []
for i, (dec, inc) in enumerate(SLIDERS):
    for sign, lst in (("n", dec), ("p", inc)):
        d = sum(target(nm, N)[ids] for nm in lst) * SCALE
        tgt_head.append({"POSITION": add(d.astype(np.float32), minmax=True)})
        names.append("s%02d%s" % (i, sign))

# 眼球
EV, EVT, EG = read_obj(os.path.join(SRC, "eye.obj"))
efaces = [f for g in EG.values() for f in g]
pairs = sorted({p for f in efaces for p in f})
emap = {p: k for k, p in enumerate(pairs)}
ep = np.array([EV[i] for i, _ in pairs])
euv = np.array([[EVT[t][0], 1.0 - EVT[t][1]] if t >= 0 else [0, 0] for _, t in pairs], np.float32)
# 原模型两只眼各在一边：按左右分开，各自挪到眼窝处
for side, c in ((1, eye_c[0]), (-1, eye_c[1])):
    sel = ep[:, 0] * side > 0
    if sel.any():
        cen = ep[sel].mean(axis=0)
        r0 = np.ptp(ep[sel], axis=0).max() / 2
        ep[sel] = (ep[sel] - cen) * (eye_r / r0) * 1.0 + c
etris = []
for f in efaces:
    q = [emap[p] for p in f]
    for k in range(1, len(q) - 1):
        etris.append([q[0], q[k], q[k + 1]])
etris = np.array(etris, np.uint32)
e_pos = add(out_pos(ep), 34962, minmax=True)
e_nrm = add(normals(ep, etris).astype(np.float32), 34962)
e_uv = add(euv, 34962, typ="VEC2")
e_idx = add(etris.reshape(-1), 34963, comp=5125, typ="SCALAR")
zero = add(np.zeros((len(ep), 3), np.float32), minmax=True)

gltf = {
    "asset": {"version": "2.0", "generator": "tools/prep_head.py (MakeHuman CC0 base mesh)"},
    "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"name": "Head", "mesh": 0}],
    "meshes": [{"name": "Head", "extras": {"targetNames": names}, "weights": [0.0] * len(names), "primitives": [
        {"attributes": {"POSITION": a_pos, "NORMAL": a_nrm, "COLOR_0": a_col, "TEXCOORD_0": a_uv}, "indices": a_idx, "material": 0, "targets": tgt_head},
        {"attributes": {"POSITION": e_pos, "NORMAL": e_nrm, "TEXCOORD_0": e_uv}, "indices": e_idx, "material": 1, "targets": [{"POSITION": zero}] * len(names)},
    ]}],
    "materials": [{"name": "skin", "pbrMetallicRoughness": {"baseColorFactor": [0.85, 0.68, 0.52, 1], "roughnessFactor": 0.7, "metallicFactor": 0}},
                  {"name": "eye", "pbrMetallicRoughness": {"baseColorTexture": {"index": 0}, "roughnessFactor": 0.25, "metallicFactor": 0}}],
    "textures": [{"source": 0}], "images": [{"uri": "brown_eye.png"}],
    "buffers": [{"byteLength": len(buf), "uri": "head.bin"}], "bufferViews": views, "accessors": accs,
}
os.makedirs(OUT, exist_ok=True)
json.dump(gltf, open(os.path.join(OUT, "head.gltf"), "w"), separators=(",", ":"))
open(os.path.join(OUT, "head.bin"), "wb").write(buf)
shutil.copy(os.path.join(SRC, "brown_eye.png"), os.path.join(OUT, "brown_eye.png"))
ext = hp.max(axis=0) - hp.min(axis=0)
print("头 %d 顶点 %d 三角；眼 %d 顶点；形变 %d；尺寸 %s 米；眼窝 %s；bin %.1f MB" % (len(hp), len(tris), len(ep), len(names), np.round(ext, 3), np.round(out_pos(np.array(eye_c)), 3), len(buf) / 1e6))
print("眼球原始范围", np.round(EV.min(axis=0), 2), np.round(EV.max(axis=0), 2), "发 %.0f%% 眉 %d 唇 %d 须 %d" % (hair.mean() * 100, (brow > 0.5).sum(), (lips > 0.5).sum(), (beard > 0.5).sum()))
