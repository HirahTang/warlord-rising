#!/usr/bin/env python3
"""生成大地图的高度图 assets/map/height.png（由 scripts/Data.gd 里的海岸线、岛屿、湖泊、江河、山脉算出）：
    python3 tools/gen_map.py
每像素 1/16 度。R、G 两个通道合成 16 位高度（-1…4 个地图单位，0 为海面），B 为林木疏密，A 为干旱程度。"""
import re, os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

HERE = os.path.dirname(os.path.abspath(__file__))
PX = 16
LON0, LON1, LAT0, LAT1 = -18.0, 142.0, 6.0, 60.0
W, H = int((LON1 - LON0) * PX), int((LAT1 - LAT0) * PX)
src = open(os.path.join(HERE, "..", "scripts", "Data.gd"), encoding="utf-8").read()


def const(name):
    m = re.search(r"const %s := \[(.*?)\n\]" % name, src, re.S)
    body = re.sub(r"#[^\n]*", "", m.group(1))
    return eval("[" + body + "]")


def px(lon, lat):
    return ((lon - LON0) * PX, (LAT1 - lat) * PX)


def pairs(flat):
    return [px(flat[i], flat[i + 1]) for i in range(0, len(flat), 2)]


LAND, ISLANDS, LAKES, RIVERS, RANGES = const("LAND"), const("ISLANDS"), const("LAKES"), const("RIVERS"), const("RANGES")
rng = np.random.default_rng(190)

# ── 陆地 ──
img = Image.new("L", (W, H), 0)
dr = ImageDraw.Draw(img)
dr.polygon(pairs(LAND), fill=255)
for isl in ISLANDS:
    dr.polygon(pairs(isl), fill=255)
for lk in LAKES:
    dr.polygon(pairs(lk), fill=0)
land = np.asarray(img, dtype=np.float32) / 255.0


def blur(a, r):
    return np.asarray(Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255.0


def noise(scale, seed):
    """双线性放大的随机格点：scale 为格距（像素）"""
    r = np.random.default_rng(seed)
    gw, gh = W // scale + 3, H // scale + 3
    g = Image.fromarray((r.random((gh, gw)) * 255).astype(np.uint8))
    big = g.resize((gw * scale, gh * scale), Image.BICUBIC)
    return np.asarray(big, dtype=np.float32)[:H, :W] / 255.0


def fbm(seed, base=96):
    out = np.zeros((H, W), np.float32)
    amp, tot, sc = 1.0, 0.0, base
    for o in range(5):
        out += noise(max(2, sc), seed + o) * amp
        tot += amp
        amp *= 0.5
        sc //= 2
    return out / tot


coast_near = blur(land, 5)        # 离岸很近处由 0 渐到 1
coast_far = blur(land, 26)        # 内陆深浅
lon = LON0 + (np.arange(W) + 0.5) / PX
lat = LAT1 - (np.arange(H) + 0.5) / PX
LON, LAT = np.meshgrid(lon, lat)
# 让山脉、高原的边线弯弯曲曲：算距离前先把坐标按低频噪声错开
WX = (fbm(11, 44) - 0.5) * 2.0 * 1.5 * PX
WY = (fbm(12, 44) - 0.5) * 2.0 * 1.3 * PX
LON = LON + WX / PX
LAT = LAT - WY / PX


def box(lo0, lo1, la0, la1, soft=2.0):
    """经纬度方框的柔边掩码"""
    def ramp(v, a, b):
        return np.clip((v - a) / soft, 0, 1) * np.clip((b - v) / soft, 0, 1)
    return ramp(LON, lo0, lo1) * ramp(LAT, la0, la1)


# ── 地势 ──
hills = fbm(7)
h = 0.1 + 0.42 * np.clip(hills - 0.28, 0, 1) * coast_far
# 高原与台地
h += 1.25 * box(78, 101, 27.5, 36.5, 2.5) * (0.8 + 0.4 * hills)          # 青藏
h += 0.45 * box(98, 112, 34, 41, 3.0)              # 黄土高原、陇右
h += 0.35 * box(44, 62, 29, 37, 3.0)               # 伊朗高原
h += 0.3 * box(96, 106, 22, 29, 2.5)               # 云贵
h += 0.3 * box(30, 42, 36.5, 40.5, 2.0)            # 小亚细亚
h += 0.25 * box(88, 118, 43, 50, 3.0)              # 蒙古高原
# 山脉：沿走向的一道岭，岭上起伏成峰
ridge = np.zeros((H, W), np.float32)
peak_n = fbm(31, 24)
ridged_n = fbm(41, 20)
for r in RANGES:
    x0, y0 = px(r[0], r[1])
    x1, y1 = px(r[2], r[3])
    ln = math.hypot(x1 - x0, y1 - y0)
    pad = int(2.2 * PX)
    xa, xb = int(max(0, min(x0, x1) - pad)), int(min(W, max(x0, x1) + pad))
    ya, yb = int(max(0, min(y0, y1) - pad)), int(min(H, max(y0, y1) + pad))
    if xb <= xa or yb <= ya:
        continue
    X, Y = np.meshgrid(np.arange(xa, xb), np.arange(ya, yb))
    X = X + WX[ya:yb, xa:xb]
    Y = Y + WY[ya:yb, xa:xb]
    t = np.clip(((X - x0) * (x1 - x0) + (Y - y0) * (y1 - y0)) / max(1.0, ln * ln), 0, 1)
    d = np.hypot(X - (x0 + t * (x1 - x0)), Y - (y0 + t * (y1 - y0))) / PX      # 距离（度）
    width = 0.42 + 0.03 * r[4]
    big = 1.0 if r[4] < 10 else 1.35
    rid = 1.0 - np.abs(2.0 * ridged_n[ya:yb, xa:xb] - 1.0)      # 脊状噪声：一道道山梁与沟谷
    prof = np.exp(-(d / width) ** 2) * (0.3 + 0.6 * peak_n[ya:yb, xa:xb] + 0.75 * rid ** 2) * big
    ridge[ya:yb, xa:xb] = np.maximum(ridge[ya:yb, xa:xb], prof)
h += 1.9 * ridge
h += 0.9 * box(74, 96, 27, 31, 1.5) * (0.3 + peak_n + (1.0 - np.abs(2.0 * ridged_n - 1.0)) ** 2)      # 喜马拉雅再拔高
h *= np.clip(coast_near * 2.0 - 1.0, 0, 1) * 0.85 + 0.15  # 近海渐平
# 江河：沿河道把地面压低，成一道谷
riv = Image.new("L", (W, H), 0)
rd = ImageDraw.Draw(riv)
for r in RIVERS:
    rd.line(pairs(r), fill=255, width=3)
valley = blur(np.asarray(riv, dtype=np.float32) / 255.0, 4)
valley = np.clip(valley * 3.0, 0, 1)
h = h * (1.0 - 0.8 * valley) + 0.05 * valley
# 海：离岸越远越深
sea_depth = -0.08 - 0.9 * np.clip(1.0 - coast_far * 2.0, 0, 1) - 0.25 * np.clip(1.0 - coast_near * 2.0, 0, 1)
h = np.where(land > 0.5, np.maximum(h, 0.035), sea_depth)

# ── 干旱 ──
arid = np.zeros((H, W), np.float32)
arid = np.maximum(arid, 1.0 * box(-18, 34, 14, 31.5, 2.5))                    # 撒哈拉
arid = np.maximum(arid, 1.0 * box(35, 59, 13, 32, 2.0))                       # 阿拉伯
arid = np.maximum(arid, 0.85 * box(49, 68, 27, 44, 3.0))                      # 伊朗、卡拉库姆
arid = np.maximum(arid, 0.95 * box(76, 96, 36.5, 43, 2.0))                    # 塔克拉玛干
arid = np.maximum(arid, 0.9 * box(94, 112, 38.5, 45.5, 2.5))                  # 戈壁
arid = np.maximum(arid, 0.55 * box(46, 122, 43, 51, 3.0))                     # 草原带
arid = np.maximum(arid, 0.5 * box(78, 101, 28, 36, 2.0))                      # 高原
arid = np.maximum(arid, 0.6 * box(66, 76, 23, 31, 2.0))                       # 塔尔
arid *= 1.0 - 0.75 * np.clip(valley * 1.5, 0, 1)                              # 河谷是绿洲
arid = np.clip(arid + (fbm(77, 64) - 0.5) * 0.25 * (arid > 0.05), 0, 1)

# ── 林木 ──
wet = np.clip(1.0 - arid * 1.6, 0, 1)
forest = np.clip((fbm(53, 48) - 0.42) * 3.2, 0, 1) * wet
forest *= np.clip(1.6 - h * 0.7, 0, 1)                    # 高山无林
forest *= np.clip((h - 0.06) * 12.0, 0, 1)                # 河滩、海边少树
forest = np.where(land > 0.5, forest, 0)
forest *= 0.55 + 0.45 * np.clip((LAT - 20) / 25.0, 0, 1) + 0.5 * box(96, 123, 8, 30, 3.0)      # 南方、北地都有密林

v = np.clip((h + 1.0) / 5.0, 0, 1) * 65535.0
v = v.astype(np.uint32)
out = np.zeros((H, W, 4), np.uint8)
out[..., 0] = v >> 8
out[..., 1] = v & 255
out[..., 2] = (forest * 255).astype(np.uint8)
out[..., 3] = (arid * 255).astype(np.uint8)
dst = os.path.join(HERE, "..", "assets", "map", "height.png")
Image.fromarray(out, "RGBA").save(dst, optimize=True)
print("height.png %dx%d  高度 %.2f…%.2f  %.1f MB" % (W, H, h.min(), h.max(), os.path.getsize(dst) / 1e6))
