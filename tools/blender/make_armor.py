"""用 Blender 生成原创的甲胄网格（札甲身、裙甲、披膊、铁胄、兵器、马具，各族的盔帽发式与甲），导出给游戏用。全部由本脚本的几何算出来，不含任何外来模型。

用法： blender -b -P tools/blender/make_armor.py
产物： assets/armor/armor.glb（每个网格一个面组；顶点色 = 甲片上下的明暗）

坐标按游戏里零件所在的那个骨骼框架写（Y 朝上，-Z 是身前），和 scripts/Humanoid.gd 里 part() 用的数字一致。
"""
import bpy, bmesh, math, os
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "armor", "armor.glb")


def lerp(a, b, t):
    return a + (b - a) * t


def keyed(keys, y):
    """keys: [(y, a, b…)] 按 y 升序；线性插值。"""
    if y <= keys[0][0]:
        return keys[0][1:]
    for i in range(len(keys) - 1):
        y0, y1 = keys[i][0], keys[i + 1][0]
        if y <= y1:
            t = (y - y0) / (y1 - y0)
            return tuple(lerp(keys[i][k], keys[i + 1][k], t) for k in range(1, len(keys[i])))
    return keys[-1][1:]


class Builder:
    def __init__(self, name):
        self.name = name
        self.faces = []      # [(p0, p1, p2, p3 | None), outward, (c0…)]

    def quad(self, pts, out, cols):
        self.faces.append((pts, out, cols))

    # 一片弧面上铺几排甲片：surf(u, v) -> (点, 朝外的法线)。u 横向 0..1，v 纵向 0（上）..1（下）
    # 每排的下沿往外翘一点压住下一排，甲片中线起一道脊；相邻两排错开半片
    def lamellae(self, surf, rows, cols, step=0.010, ridge=0.004, u0=0.0, u1=1.0, v0=0.0, v1=1.0, closed=False, lip=True, stagger=True):
        for r in range(rows):
            va = lerp(v0, v1, r / rows)
            vb = lerp(v0, v1, (r + 1) / rows)
            off = 0.5 if (r % 2 and stagger) else 0.0
            for c in range(cols):
                ua = lerp(u0, u1, (c + off) / cols)
                ub = lerp(u0, u1, (c + off + 1) / cols)
                if not closed:
                    ua = min(max(ua, u0), u1)
                    ub = min(max(ub, u0), u1)
                    if ub - ua < 1e-6:
                        continue
                um = (ua + ub) * 0.5

                def pt(u, v, d):
                    p, n = surf(u, v)
                    return p + n * d, n
                ta, na = pt(ua, va, 0.0015)
                tm, nm = pt(um, va, 0.0015 + ridge * 0.5)
                tb, nb = pt(ub, va, 0.0015)
                ba, _ = pt(ua, vb, step)
                bm_, _ = pt(um, vb, step + ridge)
                bb, _ = pt(ub, vb, step)
                dark, light = 0.3, 1.0
                e = 0.55      # 甲片两边压暗：片与片之间看得出缝
                self.quad([ta, tm, bm_, ba], nm, [dark * e, dark, light, light * e])
                self.quad([tm, tb, bb, bm_], nm, [dark, dark * e, light * e, light])
                if lip:      # 下沿的厚度：朝下的一条窄面
                    ia, _ = pt(ua, vb, 0.0)
                    im, _ = pt(um, vb, 0.0)
                    ib, _ = pt(ub, vb, 0.0)
                    down = (ia - ta).normalized()
                    self.quad([ba, bm_, im, ia], down, [0.35] * 4)
                    self.quad([bm_, bb, ib, im], down, [0.35] * 4)

    # 光面：一张 nu × nv 的网
    def sheet(self, surf, nu, nv, u0=0.0, u1=1.0, v0=0.0, v1=1.0, shade=None):
        for i in range(nu):
            for j in range(nv):
                ua, ub = lerp(u0, u1, i / nu), lerp(u0, u1, (i + 1) / nu)
                va, vb = lerp(v0, v1, j / nv), lerp(v0, v1, (j + 1) / nv)
                p00, n0 = surf(ua, va)
                p10, _ = surf(ub, va)
                p11, n1 = surf(ub, vb)
                p01, _ = surf(ua, vb)
                ca = shade(va) if shade else 1.0
                cb = shade(vb) if shade else 1.0
                self.quad([p00, p10, p11, p01], (n0 + n1), [ca, ca, cb, cb])

    def build(self):
        me = bpy.data.meshes.new(self.name)
        bm = bmesh.new()
        col = bm.loops.layers.color.new("Col")
        for pts, out, cols in self.faces:
            # 退化的点并掉
            uniq, ucol = [], []
            for p, c in zip(pts, cols):
                if all((p - q).length > 1e-5 for q in uniq):
                    uniq.append(p)
                    ucol.append(c)
            if len(uniq) < 3:
                continue
            n = (uniq[1] - uniq[0]).cross(uniq[2] - uniq[0])
            if n.dot(out) < 0:
                uniq.reverse()
                ucol.reverse()
            # 游戏坐标 (x, y, z) → Blender (x, -z, y)
            vs = [bm.verts.new((p.x, -p.z, p.y)) for p in uniq]
            f = bm.faces.new(vs)
            f.smooth = False
            for lp, c in zip(f.loops, ucol):
                lp[col] = (c, c, c, 1.0)
        bmesh.ops.triangulate(bm, faces=bm.faces[:])
        bm.to_mesh(me)
        bm.free()
        me.color_attributes.active_color = me.color_attributes["Col"]
        me.color_attributes.render_color_index = 0
        ob = bpy.data.objects.new(self.name, me)
        bpy.context.scene.collection.objects.link(ob)
        print("%-16s %5d 面" % (self.name, len(me.polygons)))
        return ob


def ring(rx, rz, th, n=2.5):
    """超椭圆截面：th = 0 在身前（-Z），顺着转一圈。返回 (x, z, 法线x, 法线z)"""
    c, s = math.cos(th), math.sin(th)
    x = rx * math.copysign(abs(s) ** (2.0 / n), s)
    z = -rz * math.copysign(abs(c) ** (2.0 / n), c)
    nx = math.copysign(abs(s) ** (2.0 - 2.0 / n), s) / rx
    nz = -math.copysign(abs(c) ** (2.0 - 2.0 / n), c) / rz
    l = math.hypot(nx, nz) or 1.0
    return x, z, nx / l, nz / l


# ───────────── 札甲身（挂在胸的框架上） ─────────────
TORSO = [(0.07, 0.226, 0.176), (0.20, 0.236, 0.186), (0.34, 0.252, 0.204), (0.45, 0.246, 0.196), (0.53, 0.214, 0.160)]

def backpad(p, y):
    """后背上半截往外垫一点：人的肩胛、后颈根比圆筒鼓，不垫会从甲里顶出来。"""
    if p.z > 0.0:
        t = min(1.0, max(0.0, (y - 0.36) / 0.17))
        p.z += 0.036 * t * t * (3.0 - 2.0 * t) * min(1.0, p.z / 0.10)
    return p


def torso(u, y):
    rx, rz = keyed(TORSO, y)
    x, z, nx, nz = ring(rx, rz, u * math.tau)
    return backpad(Vector((x, y, z)), y), Vector((nx, 0.0, nz))

def make_cuirass():
    b = Builder("cuirass")
    b.lamellae(lambda u, v: torso(u, lerp(0.53, 0.07, v)), rows=5, cols=12, step=0.017, ridge=0.007, closed=True)
    # 肩上到领口：一圈斜面
    def yoke(u, v):
        y = lerp(0.585, 0.53, v)
        rx = lerp(0.095, 0.214, v ** 0.8)
        rz = lerp(0.085, 0.160, v ** 0.8)
        x, z, nx, nz = ring(rx, rz, u * math.tau)
        return backpad(Vector((x, y, z)), 0.53), Vector((nx * 0.5, 0.86, nz * 0.5))
    b.sheet(yoke, 16, 2, shade=lambda v: lerp(0.7, 0.95, v))
    b.build()
    t = Builder("cuirass_trim")
    def band(y0, y1, d):
        def f(u, v):
            p, n = torso(u, lerp(y0, y1, v))
            return p + n * d, n
        return f
    t.sheet(band(0.125, 0.075, 0.017), 16, 1)                 # 束甲带
    for yy, nn in ((0.125, 1.0), (0.075, -1.0)):             # 带子上下两道窄面
        t.sheet(lambda u, v, yy=yy, nn=nn: ((torso(u, yy)[0] + torso(u, yy)[1] * lerp(0.017, 0.0, v)), Vector((0, nn, 0))), 16, 1, shade=lambda v: 0.5)
    def collar(u, v):
        y = lerp(0.61, 0.582, v)
        x, z, nx, nz = ring(0.098, 0.088, u * math.tau)
        return backpad(Vector((x, y, z)), 0.53), Vector((nx, 0.0, nz))
    t.sheet(collar, 12, 1, shade=lambda v: lerp(1.0, 0.7, v))  # 领缘
    t.build()


# ───────────── 裙甲（挂在胯的框架上；长度 1，用时按长短拉伸） ─────────────
def make_skirt():
    b = Builder("skirt")
    def surf(u, v):
        rx = lerp(0.232, 0.300, v ** 0.9)
        rz = lerp(0.158, 0.222, v ** 0.9)
        x, z, nx, nz = ring(rx, rz, u * math.tau, 2.3)
        return Vector((x, -v, z)), Vector((nx, 0.12, nz)).normalized()
    # 前后各一大片、左右各一片，片与片之间留缝（迈步时腿从缝里出来）
    for a0, a1, cols in ((-0.118, 0.118, 5), (0.142, 0.358, 4), (0.382, 0.618, 5), (0.642, 0.858, 4)):
        b.lamellae(surf, rows=4, cols=cols, step=0.016, ridge=0.006, u0=a0, u1=a1, stagger=False)
    b.build()


# ───────────── 披膊（挂在胸的框架上；左右各一） ─────────────
def make_pauldron(sx, name):
    b = Builder(name)
    S = Vector((sx * 0.205, 0.515, 0.0))
    A = Vector((sx * 0.55, -0.835, 0.0)).normalized()      # 顺着上臂往外、往下
    N = Vector((sx * 0.835, 0.55, 0.0)).normalized()       # 肩头朝外上
    Z = Vector((0.0, 0.0, 1.0))
    def surf(u, v):
        t = v * 0.21
        r = lerp(0.082, 0.098, v)
        ph = lerp(-1.5, 1.5, u)
        n = N * math.cos(ph) + Z * math.sin(ph)
        return S + A * t + n * r, n
    b.lamellae(surf, rows=3, cols=4, step=0.012, ridge=0.005, stagger=False)
    def cap(u, v):      # 肩头封口
        ph = lerp(-1.5, 1.5, u)
        n = N * math.cos(ph) + Z * math.sin(ph)
        return S + n * (0.082 * v) - A * (0.02 * (1.0 - v)), (n - A).normalized()
    b.sheet(cap, 4, 1, shade=lambda v: 0.8)
    b.build()


# ───────────── 铁胄（挂在头的框架上）：圆顶、盔檐、垂到肩的顿项 ─────────────
def make_helm():
    b = Builder("helm")
    C = Vector((0.0, 0.05, 0.01))
    def bowl(u, v):      # v = 0 顶，1 檐
        a = v * math.pi * 0.5
        rr = max(1e-4, math.sin(a) ** 0.85)
        x, z, nx, nz = ring(0.150 * rr, 0.158 * rr, u * math.tau, 2.0)
        y = 0.128 * math.cos(a)
        n = Vector((nx * math.sin(a), math.cos(a) + 0.05, nz * math.sin(a))).normalized()
        return C + Vector((x, y, z)), n
    b.sheet(bowl, 12, 5, shade=lambda v: lerp(1.0, 0.8, v))
    def knob(u, v):
        r = lerp(0.006, 0.024, v)
        return C + Vector((r * math.sin(u * math.tau), lerp(0.172, 0.126, v), -r * math.cos(u * math.tau))), Vector((math.sin(u * math.tau), 0.5, -math.cos(u * math.tau))).normalized()
    b.sheet(knob, 6, 1)
    b.build()
    g = Builder("helm_guard")      # 顿项：甲片缀成的护颈，两鬓绕到脑后
    def guard(u, v):
        th = lerp(0.19, 0.81, u)
        rx = lerp(0.152, 0.196, v)
        rz = lerp(0.160, 0.200, v)
        x, z, nx, nz = ring(rx, rz, th * math.tau, 2.0)
        return C + Vector((x, lerp(0.012, -0.175, v), z)), Vector((nx, 0.15, nz)).normalized()
    g.lamellae(guard, rows=3, cols=9, step=0.011, ridge=0.004, stagger=False)
    g.build()
    t = Builder("helm_trim")
    def brim(u, v):
        x, z, nx, nz = ring(lerp(0.160, 0.166, v), lerp(0.168, 0.174, v), u * math.tau, 2.0)
        return C + Vector((x, lerp(0.030, -0.004, v), z)), Vector((nx, 0.1, nz)).normalized()
    t.sheet(brim, 12, 1)
    def brim_top(u, v):
        x, z, _, _ = ring(lerp(0.150, 0.160, v), lerp(0.158, 0.168, v), u * math.tau, 2.0)
        return C + Vector((x, 0.030, z)), Vector((0, 1, 0))
    t.sheet(brim_top, 12, 1, shade=lambda v: 0.8)
    def peak(u, v):      # 额前的小檐
        th = lerp(-0.13, 0.13, u)
        x, z, nx, nz = ring(lerp(0.164, 0.200, v), lerp(0.172, 0.212, v), th * math.tau, 2.0)
        return C + Vector((x, lerp(0.012, -0.012, v), z)), Vector((0, 1, 0))
    t.sheet(peak, 4, 1, shade=lambda v: 0.9)
    def peak_dn(u, v):
        p, _ = peak(u, v)
        return p - Vector((0, 0.006, 0)), Vector((0, -1, 0))
    t.sheet(peak_dn, 4, 1, shade=lambda v: 0.45)
    t.build()


# ───────────── 将盔：盔体高些、顶上起尖，鎏金盔檐与额饰，护颈连着护颊 ─────────────
def make_helm_g():
    b = Builder("helm_g")
    C = Vector((0.0, 0.045, 0.01))
    def bowl(u, v):
        a = v * math.pi * 0.5
        rr = max(1e-4, math.sin(a) ** 0.72)
        x, z, nx, nz = ring(0.153 * rr, 0.161 * rr, u * math.tau, 2.0)
        y = 0.150 * math.cos(a) ** 0.9
        n = Vector((nx * math.sin(a), math.cos(a) + 0.08, nz * math.sin(a))).normalized()
        return C + Vector((x, y, z)), n
    b.sheet(bowl, 12, 5, shade=lambda v: lerp(1.0, 0.8, v))
    b.build()
    g = Builder("helm_g_guard")
    def guard(u, v):
        th = lerp(0.115, 0.885, u)
        rx = lerp(0.155, 0.205, v)
        rz = lerp(0.163, 0.208, v)
        x, z, nx, nz = ring(rx, rz, th * math.tau, 2.0)
        return C + Vector((x, lerp(0.012, -0.19, v), z)), Vector((nx, 0.15, nz)).normalized()
    g.lamellae(guard, rows=3, cols=11, step=0.011, ridge=0.004, stagger=False)
    g.build()
    t = Builder("helm_g_trim")
    def brim(u, v):
        x, z, nx, nz = ring(lerp(0.163, 0.170, v), lerp(0.171, 0.178, v), u * math.tau, 2.0)
        return C + Vector((x, lerp(0.040, -0.006, v), z)), Vector((nx, 0.1, nz)).normalized()
    t.sheet(brim, 12, 1)
    def brim_top(u, v):
        x, z, _, _ = ring(lerp(0.153, 0.163, v), lerp(0.161, 0.171, v), u * math.tau, 2.0)
        return C + Vector((x, 0.040, z)), Vector((0, 1, 0))
    t.sheet(brim_top, 12, 1, shade=lambda v: 0.8)
    def plaque(u, v):      # 额前一块上宽下窄的饰牌
        w = lerp(0.050, 0.020, v)
        x = lerp(-w, w, u)
        y = lerp(0.125, 0.030, v)
        z = -(0.176 - (0.125 - y) * -0.10 - x * x * 2.0) - 0.004
        zz = -0.150 - (0.125 - y) * 0.26 - 0.006 + x * x * 2.0
        return C + Vector((x, y, zz)), Vector((0, 0.3, -1)).normalized()
    t.sheet(plaque, 2, 2, shade=lambda v: lerp(1.0, 0.75, v))
    def ridge(u, v):      # 盔顶到脑后的一道脊
        a = lerp(0.02, 0.5, v) * math.pi
        hw = 0.008
        x = lerp(-hw, hw, u)
        r = 0.006
        y = (0.150 + r) * math.cos(a * 0.5) ** 0.9 if False else 0.150 * math.cos(min(a, math.pi * 0.5)) ** 0.9 + r
        z = 0.161 * max(1e-4, math.sin(min(a, math.pi * 0.5)) ** 0.72) + r
        return C + Vector((x, y, z)), Vector((0, math.cos(a) + 0.2, math.sin(a))).normalized()
    t.sheet(ridge, 1, 5)
    def spike(u, v):
        r = lerp(0.004, 0.026, v ** 1.5)
        return C + Vector((r * math.sin(u * math.tau), lerp(0.250, 0.142, v), -r * math.cos(u * math.tau))), Vector((math.sin(u * math.tau), 0.4, -math.cos(u * math.tau))).normalized()
    t.sheet(spike, 6, 2)
    t.build()
    p = Builder("plume")      # 盔缨：一束往后飘的缨
    def tuft(u, v):
        r = 0.045 * math.sin(max(0.02, v) * math.pi) ** 0.7 * lerp(1.0, 0.55, v)
        c = C + Vector((0.0, lerp(0.245, 0.235, v) + 0.10 * math.sin(v * math.pi * 0.9), 0.01 + 0.20 * v ** 1.3))
        return c + Vector((r * 0.6 * math.sin(u * math.tau), r * math.cos(u * math.tau), 0.0)), Vector((math.sin(u * math.tau), math.cos(u * math.tau), 0.0))
    p.sheet(tuft, 6, 5, shade=lambda v: lerp(0.75, 1.0, v))
    p.build()


# ───────────── 臂鞲、胫甲：挂在前臂、小腿的骨头上（骨头的 Y 轴顺着骨头走） ─────────────
def make_limb(name, y0, y1, r0, r1, rows, cols):
    b = Builder(name)
    def surf(u, v):
        y = lerp(y0, y1, v)
        r = lerp(r0, r1, v)
        a = u * math.tau
        n = Vector((math.sin(a), 0.0, math.cos(a)))
        return Vector((0.0, y, 0.0)) + n * r, n
    b.lamellae(surf, rows=rows, cols=cols, step=0.005, ridge=0.003, closed=True, stagger=False)
    b.build()


# ───────────── 兵器与盾（挂在手上的框架里：刃尖朝 -Z，刀背朝 +Y；盾面朝 -X） ─────────────
def blade(b, secs, thick, mid=0.5):
    """单刃的刀身。secs: [(z, 刀背 y, 刀刃 y)]。刀背厚、往刃口收成一线；每侧一道平面、一道斜面。"""
    h = thick * 0.5
    for i in range(len(secs) - 1):
        (z0, s0, e0), (z1, s1, e1) = secs[i], secs[i + 1]
        m0, m1 = lerp(s0, e0, mid), lerp(s1, e1, mid)
        up = Vector((0, 1.0 if s0 >= e0 else -1.0, 0))
        b.quad([Vector((-h, s0, z0)), Vector((h, s0, z0)), Vector((h, s1, z1)), Vector((-h, s1, z1))], up, [0.75] * 4)      # 刀背
        for sx in (-1.0, 1.0):
            out = Vector((sx, 0, 0))
            b.quad([Vector((sx * h, s0, z0)), Vector((sx * h, s1, z1)), Vector((sx * h, m1, z1)), Vector((sx * h, m0, z0))], out, [0.88] * 4)
            b.quad([Vector((sx * h, m0, z0)), Vector((sx * h, m1, z1)), Vector((0, e1, z1)), Vector((0, e0, z0))], out - up * 0.4, [1.0] * 4)
    z0, s0, e0 = secs[0]      # 根部封口
    m0 = lerp(s0, e0, mid)
    b.quad([Vector((-h, s0, z0)), Vector((h, s0, z0)), Vector((h, m0, z0)), Vector((-h, m0, z0))], Vector((0, 0, 1)), [0.5] * 4)
    b.quad([Vector((-h, m0, z0)), Vector((h, m0, z0)), Vector((0, e0, z0)), Vector((0, e0, z0))], Vector((0, 0, 1)), [0.5] * 4)


def diamond(b, secs):
    """两面开刃的矛头。secs: [(z, 半宽 y, 半厚 x)]，截面是菱形。"""
    for i in range(len(secs) - 1):
        (z0, w0, t0), (z1, w1, t1) = secs[i], secs[i + 1]
        for sx in (-1.0, 1.0):
            for sy in (-1.0, 1.0):
                b.quad([Vector((sx * t0, 0, z0)), Vector((sx * t1, 0, z1)), Vector((0, sy * w1, z1)), Vector((0, sy * w0, z0))],
                       Vector((sx, sy * 0.4, 0)), [0.7, 0.7, 1.0, 1.0])


def lathe_z(b, prof, segs, sx=1.0, sy=1.0, shade=None, cy=0.0):
    """绕 Z 轴转出来的回转体。prof: [(z, r)]"""
    for i in range(len(prof) - 1):
        (z0, r0), (z1, r1) = prof[i], prof[i + 1]
        for j in range(segs):
            a0, a1 = j / segs * math.tau, (j + 1) / segs * math.tau
            def p(a, r, z):
                return Vector((sx * r * math.cos(a), cy + sy * r * math.sin(a), z))
            am = (a0 + a1) * 0.5
            out = Vector((math.cos(am), math.sin(am), (r0 - r1) / max(1e-6, abs(z1 - z0)) * (1 if z1 > z0 else -1) * 0.0))
            if abs(z1 - z0) < 1e-6:      # 端面
                out = Vector((0, 0, 1.0 if r1 < r0 else -1.0)) if i > 0 else Vector((0, 0, -1.0 if r1 > r0 else 1.0))
            c0 = shade(i) if shade else 1.0
            c1 = shade(i + 1) if shade else 1.0
            b.quad([p(a0, r0, z0), p(a1, r0, z0), p(a1, r1, z1), p(a0, r1, z1)], out, [c0, c0, c1, c1])


def make_weapons():
    # 环首刀：直身单刃，刀尖斜收；缠绳的柄，柄首一个环
    b = Builder("dao_blade")
    blade(b, [(-0.10, 0.027, -0.027), (-0.50, 0.027, -0.028), (-0.80, 0.027, -0.027), (-0.90, 0.028, -0.012), (-0.955, 0.031, 0.024)], 0.013, 0.45)
    b.build()
    b = Builder("dao_grip")
    prof = [(-0.085, 0.0)]
    for k in range(6):
        z = lerp(-0.085, 0.105, k / 5.0)
        prof.append((z, 0.019 if k % 2 == 0 else 0.0165))
    prof.append((0.105, 0.0))
    lathe_z(b, prof, 6, sx=0.8, shade=lambda i: 1.0 if i % 2 else 0.65)
    b.build()
    b = Builder("dao_guard")
    lathe_z(b, [(-0.103, 0.0), (-0.103, 0.045), (-0.086, 0.045), (-0.086, 0.0)], 8, sx=0.45)
    b.build()
    b = Builder("dao_ring")      # 环首：立在柄后的一个环
    R, r = 0.034, 0.0075
    for i in range(10):
        for j in range(5):
            def tp(i, j):
                a, c = i / 10 * math.tau, j / 5 * math.tau
                rr = R + r * math.cos(c)
                return Vector((r * math.sin(c), rr * math.sin(a), 0.105 + R + rr * -math.cos(a) * -1.0 - 0.0)), Vector((math.sin(c), math.cos(c) * math.sin(a), math.cos(c) * math.cos(a)))
            p0, n0 = tp(i, j)
            p1, _ = tp(i + 1, j)
            p2, n2 = tp(i + 1, j + 1)
            p3, _ = tp(i, j + 1)
            b.quad([p0, p1, p2, p3], n0 + n2, [1.0] * 4)
    b.build()

    # 矛：菱形截面的矛头带銎，銎下一圈缨
    b = Builder("spear_head")
    diamond(b, [(-2.14, 0.016, 0.016), (-2.20, 0.040, 0.011), (-2.30, 0.034, 0.009), (-2.47, 0.0, 0.0)])
    lathe_z(b, [(-2.04, 0.024), (-2.15, 0.017)], 6, shade=lambda i: 0.75)
    b.build()
    b = Builder("tassel")
    lathe_z(b, [(-2.085, 0.020), (-2.05, 0.040), (-1.98, 0.046), (-1.92, 0.030), (-1.92, 0.0)], 8, shade=lambda i: [0.6, 0.85, 1.0, 0.8, 0.5][i])
    b.build()

    # 大刀：宽刃、刀头上翘
    b = Builder("glaive_blade")
    blade(b, [(-1.69, 0.045, -0.02), (-1.78, 0.085, -0.055), (-1.98, 0.105, -0.062), (-2.18, 0.130, -0.040), (-2.34, 0.165, 0.030), (-2.47, 0.205, 0.185)], 0.017, 0.5)
    b.build()

    # 戟：矛头旁出一弯月牙刃
    b = Builder("ji_crescent")
    blade(b, [(-1.50, 0.215, 0.228), (-1.56, 0.150, 0.190), (-1.66, 0.118, 0.168), (-1.75, 0.108, 0.160), (-1.84, 0.118, 0.168), (-1.94, 0.150, 0.190), (-2.00, 0.215, 0.228)], 0.014, 0.5)
    b.build()

    # 弓：握把居中，两臂往弦那边弯、梢头略反曲
    b = Builder("bow")
    N = 8
    def path(t):      # t = -1..1
        a = abs(t)
        y = -0.150 * a ** 1.5 + 0.022 * max(0.0, a - 0.8) / 0.2
        return Vector((0.0, y, 0.60 * t))
    for i in range(-N, N):
        t0, t1 = i / N, (i + 1) / N
        p0, p1 = path(t0), path(t1)
        d = (p1 - p0).normalized()
        n = Vector((0.0, d.z, -d.y))      # 面朝握把外侧
        for (ta, pa) in ((t0, p0),):
            pass
        def sec(t, p):
            w = lerp(0.016, 0.007, abs(t))
            h = lerp(0.013, 0.006, abs(t))
            return [p + Vector((-w, 0, 0)) + n * h, p + Vector((w, 0, 0)) + n * h, p + Vector((w, 0, 0)) - n * h, p + Vector((-w, 0, 0)) - n * h]
        a, c = sec(t0, p0), sec(t1, p1)
        outs = [n, Vector((1, 0, 0)), -n, Vector((-1, 0, 0))]
        for k in range(4):
            k2 = (k + 1) % 4
            b.quad([a[k], a[k2], c[k2], c[k]], outs[k], [1.0 if k == 0 else 0.7] * 4)
    b.build()

    # 圆盾：盾面微微鼓起，包一圈铁边，正中一个盾脐
    def lathe_x(b, prof, segs, shade):      # prof: [(r, x)]，朝外是 -X
        for i in range(len(prof) - 1):
            (r0, x0), (r1, x1) = prof[i], prof[i + 1]
            for j in range(segs):
                a0, a1 = j / segs * math.tau, (j + 1) / segs * math.tau
                def p(a, r, x):
                    return Vector((x, r * math.cos(a), r * math.sin(a)))
                am = (a0 + a1) * 0.5
                out = Vector((-1.0, math.cos(am) * 0.3, math.sin(am) * 0.3))
                if isinstance(shade(i), tuple):
                    out = Vector(shade(i)[1:]) if len(shade(i)) == 4 else out
                c0 = shade(i)[0] if isinstance(shade(i), tuple) else shade(i)
                c1 = shade(i + 1)[0] if isinstance(shade(i + 1), tuple) else shade(i + 1)
                b.quad([p(a0, r0, x0), p(a1, r0, x0), p(a1, r1, x1), p(a0, r1, x1)], out, [c0, c0, c1, c1])
    b = Builder("shield_face")
    cols = [1.0, 1.0, 0.55, 0.55, 1.0, 1.0, 0.8]
    lathe_x(b, [(0.0, -0.050), (0.10, -0.046), (0.19, -0.036), (0.215, -0.032), (0.24, -0.027), (0.315, -0.006)], 16, lambda i: cols[min(i, 6)])
    b.build()
    b = Builder("shield_rim")
    lathe_x(b, [(0.305, -0.014), (0.325, -0.016), (0.342, -0.006), (0.342, 0.014)], 16, lambda i: [0.8, 1.0, 0.85, 0.6][min(i, 3)])
    back = [(0.342, 0.014), (0.0, 0.014)]
    for j in range(16):      # 背面
        a0, a1 = j / 16 * math.tau, (j + 1) / 16 * math.tau
        b.quad([Vector((0.014, 0.342 * math.cos(a0), 0.342 * math.sin(a0))), Vector((0.014, 0.342 * math.cos(a1), 0.342 * math.sin(a1))), Vector((0.014, 0, 0)), Vector((0.014, 0, 0))], Vector((1, 0, 0)), [0.5] * 4)
    b.build()
    # 方盾：竖长、横向拱起来包住身子，四边包铁
    def curved(u, v, w, hgt, bulge, d=0.0):      # u -1..1 横向（Z），v -1..1 竖向（Y）
        a = u * 0.62
        return Vector((-bulge * math.cos(a) + bulge * math.cos(0.62) - d, v * hgt, w * math.sin(a) / math.sin(0.62))), Vector((-math.cos(a), 0.0, math.sin(a)))
    b = Builder("shield_rect")
    b.sheet(lambda u, v: curved(u, v, 0.25, 0.42, 0.20), 6, 4, u0=-1, u1=1, v0=-1, v1=1, shade=lambda v: 1.0 if abs(v) < 0.55 else 0.6)
    b.sheet(lambda u, v: (curved(u, v, 0.25, 0.42, 0.20, -0.012)[0], Vector((1, 0, 0))), 6, 1, u0=-1, u1=1, v0=-1, v1=1, shade=lambda v: 0.45)      # 背面
    b.build()
    b = Builder("shield_rect_rim")
    for v0, v1 in ((-1.04, -0.94), (0.94, 1.04)):
        b.sheet(lambda u, v: curved(u, v, 0.265, 0.42, 0.212, 0.008), 6, 1, u0=-1, u1=1, v0=v0, v1=v1)
    for u0, u1 in ((-1.0, -0.9), (0.9, 1.0)):
        b.sheet(lambda u, v: curved(u, v, 0.265, 0.42, 0.212, 0.008), 1, 4, u0=u0, u1=u1, v0=-1.04, v1=1.04)
    b.build()

    # 长木盾：几块竖板拼成，中间起一道脊，上下各一道横档
    b = Builder("shield_long")
    def plank(u, v):
        x = -0.035 * (1.0 - abs(u)) - 0.004
        return Vector((x, v * 0.40, u * 0.17)), Vector((-1.0, 0.0, 0.2 * (1 if u > 0 else -1)))
    for k in range(4):
        u0, u1 = -1 + k * 0.5, -1 + (k + 1) * 0.5
        b.sheet(plank, 1, 3, u0=u0 + 0.02, u1=u1 - 0.02, v0=-1, v1=1, shade=lambda v: 0.85 + 0.15 * math.cos(v * 3.0))
    b.sheet(lambda u, v: (Vector((0.012, v * 0.40, u * 0.17)), Vector((1, 0, 0))), 1, 1, u0=-1, u1=1, v0=-1, v1=1, shade=lambda v: 0.45)
    b.build()
    b = Builder("shield_long_bars")
    for y0 in (-0.27, 0.10):
        def bar(u, v, y0=y0):
            p, n = plank(u, 0.0)
            return Vector((p.x - 0.008, y0 + v * 0.14, p.z)), n
        b.sheet(bar, 4, 1, u0=-1, u1=1, v0=0, v1=1)
    b.build()

    b = Builder("shield_boss")
    lathe_x(b, [(0.0, -0.105), (0.035, -0.098), (0.062, -0.078), (0.074, -0.054), (0.105, -0.049), (0.105, -0.040)], 10, lambda i: [1.0, 1.0, 0.9, 0.75, 0.8, 0.6][min(i, 5)])
    b.build()


# ───────────── 马具（挂在鞍的框架里：马头朝 -Z，鞍面在 y = 1.5 上下） ─────────────
def make_tack():
    # 鞯：搭在马背上的一张毯子，两侧垂下去，后下角收圆，四边压一道深色的缘
    b = Builder("tack_cloth")
    def cloth(u, v):      # u -1..1 从右垂到左；v 0..1 从前到后
        a = u * 1.42
        x = 0.352 * math.sin(a)
        y = 1.665 - 0.56 * (1.0 - math.cos(a))
        hang = max(0.0, abs(u) - 0.55) / 0.45
        z0 = -0.34 + 0.03 * hang
        z1 = 0.46 - 0.13 * hang ** 2
        return Vector((x, y, lerp(z0, z1, v))), Vector((math.sin(a), math.cos(a) + 0.15, 0.0)).normalized()
    NU, NV = 12, 5
    for i in range(NU):
        for j in range(NV):
            ua, ub = lerp(-1, 1, i / NU), lerp(-1, 1, (i + 1) / NU)
            va, vb = j / NV, (j + 1) / NV
            def shade(u, v):
                return 0.5 if (abs(u) > 0.82 or v < 0.1 or v > 0.9) else 1.0
            p00, n = cloth(ua, va)
            p10, _ = cloth(ub, va)
            p11, _ = cloth(ub, vb)
            p01, _ = cloth(ua, vb)
            um, vm = (ua + ub) * 0.5, (va + vb) * 0.5
            c = shade(um, vm)
            b.quad([p00, p10, p11, p01], cloth(um, vm)[1], [c] * 4)
    b.build()

    # 高桥鞍：前后两道鞍桥翘起来，中间是坐的地方
    b = Builder("tack_saddle")
    def seat(u, v):      # u -1..1 横向，v 0..1 从前到后
        z = lerp(-0.25, 0.37, v)
        ridge = 0.035 + 0.125 * math.exp(-((v - 0.03) / 0.085) ** 2) + 0.150 * math.exp(-((v - 0.97) / 0.10) ** 2)
        x = 0.22 * u
        y = 1.665 + ridge * (1.0 - 0.45 * u * u) - 0.075 * u * u
        return Vector((x, y, z)), Vector((u * 0.5, 1.0, 0.0)).normalized()
    b.sheet(seat, 6, 8, u0=-1.0, u1=1.0, shade=lambda v: 0.75 + 0.25 * abs(v - 0.5) * 2.0)
    for v, nz in ((0.0, -1.0), (1.0, 1.0)):      # 鞍桥的前后两个立面
        for i in range(6):
            ua, ub = lerp(-1, 1, i / 6), lerp(-1, 1, (i + 1) / 6)
            pa, _ = seat(ua, v)
            pb, _ = seat(ub, v)
            b.quad([pa, pb, Vector((pb.x, 1.58, pb.z)), Vector((pa.x, 1.58, pa.z))], Vector((0, 0, nz)), [0.7, 0.7, 0.5, 0.5])
    b.build()

    # 攀胸与鞧带：鞍前一条带子兜住马胸，鞍后一条兜住马臀
    def strap(b, path, n, hgt=0.045, d=0.012):
        for i in range(n):
            t0, t1 = i / n, (i + 1) / n
            (p0, o0), (p1, o1) = path(t0), path(t1)
            up = Vector((0, hgt * 0.5, 0))
            b.quad([p0 + o0 * d + up, p1 + o1 * d + up, p1 + o1 * d - up, p0 + o0 * d - up], o0 + o1, [1.0, 1.0, 0.75, 0.75])
            b.quad([p0 + up, p1 + up, p1 + o1 * d + up, p0 + o0 * d + up], Vector((0, 1, 0)), [0.8] * 4)
    b = Builder("tack_straps")
    def breast(t):
        ph = t * math.pi
        return Vector((0.365 * math.cos(ph), 1.40 - 0.10 * math.sin(ph), -0.30 - 0.54 * math.sin(ph) ** 0.7)), Vector((math.cos(ph), 0.0, -math.sin(ph))).normalized()
    def crupper(t):
        ph = t * math.pi
        return Vector((0.415 * math.cos(ph), 1.48 - 0.12 * math.sin(ph), 0.40 + 0.72 * math.sin(ph) ** 0.6)), Vector((math.cos(ph), 0.0, math.sin(ph))).normalized()
    strap(b, breast, 10)
    strap(b, crupper, 10)
    b.build()

    # 攀胸上垂的缨
    b = Builder("tack_tassels")
    for t in (0.3, 0.5, 0.7):
        p, o = breast(t)
        c = p + o * 0.03 + Vector((0, -0.03, 0))
        for i in range(6):
            a0, a1 = i / 6 * math.tau, (i + 1) / 6 * math.tau
            def tp(a, r, y):
                return c + Vector((r * math.cos(a), y, r * math.sin(a)))
            am = (a0 + a1) * 0.5
            out = Vector((math.cos(am), 0.2, math.sin(am)))
            b.quad([tp(a0, 0.008, 0.0), tp(a1, 0.008, 0.0), tp(a1, 0.034, -0.10), tp(a0, 0.034, -0.10)], out, [0.7, 0.7, 1.0, 1.0])
            b.quad([tp(a0, 0.034, -0.10), tp(a1, 0.034, -0.10), tp(a1, 0.0, -0.13), tp(a0, 0.0, -0.13)], out - Vector((0, 1, 0)), [1.0, 1.0, 0.6, 0.6])
    b.build()

    # 马镫：一个带踏板的环（右侧；左侧镜像着用）
    b = Builder("stirrup")
    C = Vector((0.0, 0.0, 0.0))
    N = 8
    def ringp(i, d):      # 立在 YZ 平面里的拱：下面平、上面圆
        a = i / N * math.pi
        return Vector((d, 0.115 * math.sin(a) ** 0.8, 0.062 * math.cos(a)))
    for i in range(N):
        for d0, d1, out in ((-0.012, 0.012, None),):
            pa0, pa1 = ringp(i, -0.012), ringp(i + 1, -0.012)
            pb0, pb1 = ringp(i, 0.012), ringp(i + 1, 0.012)
            mid = (pa0 + pa1) * 0.5
            o = Vector((0, mid.y, mid.z)).normalized() if mid.length > 1e-6 else Vector((0, 1, 0))
            b.quad([pa0, pa1, pb1, pb0], o, [1.0] * 4)
            ia0, ia1 = pa0 * 0.86, pa1 * 0.86
            ib0, ib1 = pb0 * 0.86, pb1 * 0.86
            ia0.x = ia1.x = -0.012
            ib0.x = ib1.x = 0.012
            b.quad([ia0, ia1, ib1, ib0], -o, [0.6] * 4)
            b.quad([pa0, pa1, ia1, ia0], Vector((-1, 0, 0)), [0.8] * 4)
            b.quad([pb0, pb1, ib1, ib0], Vector((1, 0, 0)), [0.8] * 4)
    for sy, o in ((0.0, Vector((0, 1, 0))), (-0.014, Vector((0, -1, 0)))):      # 踏板
        b.quad([Vector((-0.03, sy, -0.062)), Vector((0.03, sy, -0.062)), Vector((0.03, sy, 0.062)), Vector((-0.03, sy, 0.062))], o, [0.9 if sy == 0.0 else 0.5] * 4)
    b.build()


# ───────────── 各族的盔、帽、发式与甲 ─────────────
# 头上的挂在头的框架里：头心约 (0, 0.05, 0.01)，脸朝 -Z；th 以圈数计，0 在脸前
HC = Vector((0.0, 0.05, 0.01))
HAIR_C = Vector((0.0, 0.035, 0.02))


def sub(prof, n):
    out = []
    for i in range(len(prof) - 1):
        for k in range(n):
            out.append((lerp(prof[i][0], prof[i + 1][0], k / n), lerp(prof[i][1], prof[i + 1][1], k / n)))
    out.append(prof[-1])
    return out


def lathe_y(b, prof, C=HC, segs=12, rx=1.0, rz=1.05, th0=0.0, th1=1.0, shade=None, fs=None, lean=None, back=None):
    """绕 Y 轴的回转面（截面是椭圆）。prof: [(y, r)] 自上而下。shade(f) 按高度渐变；fs(i, j) 每个面一个明暗；back 给了就再做一层里子。"""
    n = len(prof) - 1
    for i in range(n):
        (y0, r0), (y1, r1) = prof[i], prof[i + 1]
        dr, dy = r1 - r0, y1 - y0
        l = math.hypot(dr, dy) or 1.0
        nr, ny = -dy / l, dr / l
        for j in range(segs):
            ta, tb = lerp(th0, th1, j / segs), lerp(th0, th1, (j + 1) / segs)

            def P(t, y, r):
                r = max(r, 1e-4)
                x, z, _, _ = ring(r * rx, r * rz, t * math.tau, 2.0)
                p = C + Vector((x, y, z))
                return p + lean(y) if lean else p
            _, _, nx, nz = ring(rx, rz, (ta + tb) * 0.5 * math.tau, 2.0)
            out = Vector((nx * nr, ny, nz * nr))
            if fs:
                c0 = c1 = fs(i, j)
            else:
                c0 = shade(i / n) if shade else 1.0
                c1 = shade((i + 1) / n) if shade else 1.0
            pts = [P(ta, y0, r0), P(tb, y0, r0), P(tb, y1, r1), P(ta, y1, r1)]
            b.quad(pts, out, [c0, c0, c1, c1])
            if back is not None:
                b.quad([p - out * 0.004 for p in pts], -out, [back] * 4)


def rib(b, prof, th, C=HC, w=0.008, d=0.003, rx=1.0, rz=1.05, shade=0.75):
    """顺着回转面从顶到檐的一道棱。"""
    for i in range(len(prof) - 1):
        pts = []
        for (y, r), s in ((prof[i], -1), (prof[i], 1), (prof[i + 1], 1), (prof[i + 1], -1)):
            r = max(r, 1e-4)
            x, z, nx, nz = ring(r * rx, r * rz, th * math.tau, 2.0)
            pts.append(C + Vector((x + nx * d + nz * s * w, y, z + nz * d - nx * s * w)))
        _, _, nx, nz = ring(rx, rz, th * math.tau, 2.0)
        b.quad(pts, Vector((nx, 0.5, nz)), [shade] * 4)


def fin(b, a0, a1, ry, rz, hgt, thick=0.011, C=HC, n=8, trans=False, lo=0.6, hi=1.0):
    """盔顶的冠：a 是从头顶往脑后转的角（弧度，朝前为负）；trans 时横着（从左到右）。"""
    def V(y, z, sx):
        return C + (Vector((z, y, sx * thick)) if trans else Vector((sx * thick, y, z)))

    def P(a, add, sx):
        return V((ry + add) * math.cos(a), (rz + add) * math.sin(a), sx)

    def D(y, z):
        return Vector((z, y, 0.0)) if trans else Vector((0.0, y, z))
    for i in range(n):
        aa, ab = lerp(a0, a1, i / n), lerp(a0, a1, (i + 1) / n)
        ha, hb = hgt(i / n), hgt((i + 1) / n)
        for sx in (-1.0, 1.0):
            out = Vector((0, 0, sx)) if trans else Vector((sx, 0, 0))
            b.quad([P(aa, 0, sx), P(ab, 0, sx), P(ab, hb, sx), P(aa, ha, sx)], out, [lo, lo, hi, hi])
        am = (aa + ab) * 0.5
        b.quad([P(aa, ha, -1), P(aa, ha, 1), P(ab, hb, 1), P(ab, hb, -1)], D(math.cos(am), math.sin(am)), [hi] * 4)
    for a, h, sg in ((a0, hgt(0.0), -1.0), (a1, hgt(1.0), 1.0)):
        b.quad([P(a, 0, -1), P(a, 0, 1), P(a, h, 1), P(a, h, -1)], D(-math.sin(a) * sg, math.cos(a) * sg), [lo, lo, hi, hi])


def boxq(b, c, s, shade=1.0):
    c = Vector(c)
    hx, hy, hz = s[0] * 0.5, s[1] * 0.5, s[2] * 0.5
    for ax, (ua, va) in ((0, (1, 2)), (1, (0, 2)), (2, (0, 1))):
        h = (hx, hy, hz)
        for sg in (-1.0, 1.0):
            pts = []
            for su, sv in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                v = [0.0, 0.0, 0.0]
                v[ax] = sg * h[ax]
                v[ua] = su * h[ua]
                v[va] = sv * h[va]
                pts.append(c + Vector(v))
            o = [0.0, 0.0, 0.0]
            o[ax] = sg
            b.quad(pts, Vector(o), [shade * (0.75 if (ax == 1 and sg < 0) else 1.0)] * 4)


def bands(b, surf, rows, nu, step=0.010, u0=0.0, u1=1.0, v0=0.0, v1=1.0, dark=0.5, light=1.0):
    """一圈圈压着的整条甲带（环片甲、皮甲的层）：每条上沿贴身、下沿翘起压住下一条。"""
    for r in range(rows):
        va, vb = lerp(v0, v1, r / rows), lerp(v0, v1, (r + 1) / rows)
        for c in range(nu):
            ua, ub = lerp(u0, u1, c / nu), lerp(u0, u1, (c + 1) / nu)

            def pt(u, v, d):
                p, n = surf(u, v)
                return p + n * d, n
            ta, na = pt(ua, va, 0.0015)
            tb, nb = pt(ub, va, 0.0015)
            ba, _ = pt(ua, vb, step)
            bb, _ = pt(ub, vb, step)
            b.quad([ta, tb, bb, ba], na + nb, [dark, dark, light, light])
            ia, _ = pt(ua, vb, 0.0)
            ib, _ = pt(ub, vb, 0.0)
            b.quad([ba, bb, ib, ia], (ia - ta).normalized(), [0.35] * 4)


BOWL = [(0.128, 0.0), (0.118, 0.055), (0.095, 0.098), (0.06, 0.132), (0.02, 0.150), (0.0, 0.152)]
CONE = [(0.235, 0.004), (0.20, 0.022), (0.15, 0.062), (0.10, 0.105), (0.05, 0.138), (0.0, 0.152)]


def make_headgear():
    top = lambda f: lerp(1.0, 0.8, f)
    # 尖顶铁盔（波斯、拜占庭、北欧护鼻盔共用）
    b = Builder("h_cone")
    lathe_y(b, CONE, shade=top)
    b.build()
    b = Builder("h_band")      # 盔檐的一道箍（也当抹额用）
    lathe_y(b, [(0.026, 0.150), (0.024, 0.159), (-0.006, 0.161), (-0.008, 0.152)])
    b.build()
    b = Builder("h_ribs")      # 四道盔棱和盔尖
    for k in range(4):
        rib(b, CONE, k / 4.0, shade=1.0)
    lathe_y(b, [(0.285, 0.002), (0.262, 0.012), (0.242, 0.006), (0.230, 0.012)], segs=6)
    b.build()
    b = Builder("h_mail")      # 垂到肩的锁子护颈
    lathe_y(b, sub([(0.0, 0.155), (-0.07, 0.160), (-0.135, 0.180), (-0.19, 0.208)], 3), segs=12, th0=0.15, th1=0.85,
            fs=lambda i, j: 0.55 + 0.35 * ((i + j) % 2), back=0.4)
    b.build()
    b = Builder("h_nasal")     # 护鼻
    boxq(b, (0.0, 0.022, -0.158), (0.024, 0.10, 0.008))
    b.build()

    # 罗马盔：圆顶、额前一道脊、脑后的护颈檐；护颊另算
    b = Builder("h_gallic")
    lathe_y(b, BOWL, shade=top)
    lathe_y(b, [(0.040, 0.153), (0.034, 0.172), (0.026, 0.153)], segs=5, th0=-0.15, th1=0.15)
    lathe_y(b, [(0.0, 0.153), (-0.055, 0.158), (-0.070, 0.222)], segs=6, th0=0.28, th1=0.72, back=0.5)
    b.build()
    b = Builder("h_cheeks")
    for t0, t1 in ((0.085, 0.205), (0.795, 0.915)):
        lathe_y(b, [(0.005, 0.155), (-0.07, 0.152), (-0.13, 0.138)], segs=3, th0=t0, th1=t1, back=0.5, shade=lambda f: lerp(1.0, 0.8, f))
    b.build()

    # 科林斯盔：连面的青铜盔，留出眼和口鼻的缝
    b = Builder("h_corinth")
    CB = [(0.142, 0.0), (0.13, 0.058), (0.104, 0.102), (0.064, 0.134), (0.02, 0.151), (0.0, 0.153)]
    lathe_y(b, CB, shade=top)
    lathe_y(b, [(0.0, 0.153), (-0.035, 0.153)], segs=10, th0=0.10, th1=0.90, back=0.4)
    lathe_y(b, [(-0.035, 0.153), (-0.09, 0.150), (-0.135, 0.142)], segs=12, th0=0.03, th1=0.97, back=0.4, shade=lambda f: lerp(0.95, 0.75, f))
    boxq(b, (0.0, 0.018, -0.153), (0.02, 0.075, 0.008))
    b.build()
    b = Builder("h_crest")      # 纵冠：马鬃从额前拖到脑后
    fin(b, -0.55, 1.75, 0.144, 0.162, lambda t: 0.028 + 0.062 * math.sin(math.pi * min(1.0, t * 1.08)) ** 0.6, n=10)
    b.build()
    b = Builder("h_crest_t")    # 横冠
    fin(b, -1.25, 1.25, 0.130, 0.154, lambda t: 0.035 + 0.075 * math.sin(math.pi * t) ** 0.5, n=10, trans=True, thick=0.012)
    b.build()

    # 草原的毡帽：帽身、一圈毛皮檐、护耳护颈
    b = Builder("h_fur")
    lathe_y(b, [(0.152, 0.0), (0.142, 0.05), (0.116, 0.096), (0.07, 0.132), (0.02, 0.150)], shade=top)
    b.build()
    b = Builder("h_fur_brim")
    lathe_y(b, [(0.085, 0.150), (0.080, 0.176), (0.040, 0.185), (0.008, 0.176), (0.002, 0.156)], segs=14, fs=lambda i, j: 0.82 + 0.18 * ((i + j) % 2))
    b.build()
    b = Builder("h_flaps")
    lathe_y(b, [(0.01, 0.158), (-0.07, 0.163), (-0.145, 0.170)], segs=9, th0=0.13, th1=0.87, back=0.5, shade=lambda f: lerp(1.0, 0.8, f))
    b.build()

    # 尖顶毡帽：帽尖往前弯
    b = Builder("h_felt")
    lathe_y(b, [(0.31, 0.004), (0.26, 0.028), (0.19, 0.066), (0.11, 0.112), (0.04, 0.145), (0.0, 0.153)], segs=10,
            lean=lambda y: Vector((0.0, 0.0, -0.72 * max(0.0, y - 0.12) ** 1.5)), shade=lambda f: lerp(0.85, 1.0, f))
    b.build()

    # 缠头：一圈圈斜着缠上去
    b = Builder("h_turban")
    lathe_y(b, [(0.168, 0.0), (0.163, 0.06), (0.14, 0.115), (0.10, 0.165), (0.06, 0.180), (0.02, 0.168), (0.012, 0.150)], segs=14, rx=1.08, rz=1.12,
            fs=lambda i, j: 0.87 + 0.13 * (1 if ((j + i * 2) % 4) < 2 else 0))
    b.build()
    b = Builder("h_tuft")      # 一撮翎毛（按原点做，用时摆位置）
    lathe_y(b, [(0.12, 0.002), (0.08, 0.022), (0.03, 0.016), (0.0, 0.006)], C=Vector((0, 0, 0)), segs=6, rz=1.0, shade=lambda f: lerp(1.0, 0.7, f))
    b.build()

    # 星兜：矮圆的盔体起八道筋，额前出檐；𩊱另算
    b = Builder("h_kabuto")
    KB = [(0.118, 0.0), (0.11, 0.055), (0.088, 0.10), (0.05, 0.136), (0.012, 0.152)]
    lathe_y(b, KB, shade=top)
    for k in range(8):
        rib(b, KB, k / 8.0, w=0.005, shade=0.6)
    lathe_y(b, [(0.132, 0.002), (0.118, 0.016)], segs=6)
    lathe_y(b, [(0.014, 0.154), (-0.004, 0.205)], segs=5, th0=-0.16, th1=0.16, back=0.5)
    b.build()
    b = Builder("h_shikoro")

    def shik(u, v):
        th = lerp(0.16, 0.84, u)
        x, z, nx, nz = ring(lerp(0.158, 0.262, v), lerp(0.166, 0.262, v), th * math.tau, 2.0)
        return HC + Vector((x, lerp(0.012, -0.105, v), z)), Vector((nx, 0.7, nz)).normalized()
    b.lamellae(shik, rows=3, cols=10, step=0.010, ridge=0.003, stagger=False)
    b.build()
    b = Builder("h_kuwagata")      # 锹形：额前一对金角
    N = 5
    for sx in (-1.0, 1.0):
        def K(t, s):
            w = 0.020 * (1.0 - 0.65 * t)
            return Vector((sx * (0.030 + 0.115 * t ** 1.3) + s * w, 0.075 + 0.245 * t, -0.168 + 0.02 * t))
        for i in range(N):
            ta, tb = i / N, (i + 1) / N
            pts = [K(ta, -1), K(ta, 1), K(tb, 1), K(tb, -1)]
            b.quad(pts, Vector((0, 0, -1)), [0.8, 0.8, 1.0, 1.0])
            b.quad([p + Vector((0, 0, 0.004)) for p in pts], Vector((0, 0, 1)), [0.6] * 4)
    b.build()

    # 范阳笠：小帽顶，一圈宽檐
    b = Builder("h_li")
    lathe_y(b, [(0.170, 0.0), (0.160, 0.045), (0.128, 0.070)], segs=10)
    lathe_y(b, [(0.128, 0.070), (0.078, 0.275)], segs=14, back=0.45, shade=lambda f: lerp(0.85, 1.0, f))
    b.build()

    # 层叠的金冠
    b = Builder("h_crown")
    lathe_y(b, [(0.42, 0.003), (0.33, 0.03), (0.29, 0.05), (0.285, 0.075), (0.24, 0.08), (0.19, 0.098), (0.185, 0.118), (0.14, 0.122), (0.09, 0.148),
                (0.085, 0.158), (0.06, 0.158), (0.055, 0.146)], C=Vector((0.0, 0.0, 0.01)), segs=10, fs=lambda i, j: 0.8 + 0.2 * (i % 2))
    b.build()

    # 头发：贴头的一层、发髻、披到肩的长发
    strand = lambda i, j: 0.84 + 0.16 * (j % 2)
    b = Builder("hair_cap")
    lathe_y(b, [(0.138, 0.0), (0.126, 0.058), (0.097, 0.10), (0.052, 0.130), (0.012, 0.139)], C=HAIR_C, fs=strand)
    lathe_y(b, [(0.012, 0.139), (-0.05, 0.137), (-0.095, 0.118)], C=HAIR_C, segs=8, th0=0.17, th1=0.83, fs=strand)
    b.build()
    b = Builder("hair_nape")      # 只有脑后的那一截：戴盔时露在盔沿下面
    lathe_y(b, [(0.03, 0.139), (-0.05, 0.137), (-0.095, 0.118)], C=HAIR_C, segs=8, th0=0.17, th1=0.83, fs=strand)
    b.build()
    b = Builder("hair_bun")
    lathe_y(b, [(0.045, 0.0), (0.036, 0.030), (0.012, 0.045), (-0.015, 0.040), (-0.035, 0.028)], C=Vector((0.0, 0.185, 0.03)), segs=8, rz=1.0, fs=strand)
    b.build()
    b = Builder("hair_long")
    lathe_y(b, [(0.01, 0.142), (-0.08, 0.152), (-0.17, 0.160), (-0.25, 0.135)], C=HAIR_C, segs=9, th0=0.2, th1=0.8, fs=strand, back=0.6)
    b.build()


def yoke(b):      # 肩上到领口的一圈斜面
    def f(u, v):
        y = lerp(0.585, 0.53, v)
        x, z, nx, nz = ring(lerp(0.095, 0.214, v ** 0.8), lerp(0.085, 0.160, v ** 0.8), u * math.tau)
        return backpad(Vector((x, y, z)), 0.53), Vector((nx * 0.5, 0.86, nz * 0.5))
    b.sheet(f, 16, 2, shade=lambda v: lerp(0.7, 0.95, v))


def make_body_armor():
    # 整片的胸甲：胸前鼓出两块（青铜胸甲、明光铠的底、短甲）
    b = Builder("breast")

    def surf(u, v):
        y = lerp(0.53, 0.07, v)
        p, n = torso(u, y)
        th = (u + 0.5) % 1.0 - 0.5
        d = 0.004 + 0.016 * math.exp(-((abs(th) - 0.075) / 0.06) ** 2 - ((y - 0.40) / 0.075) ** 2)
        if y < 0.47:
            d -= 0.004 * math.exp(-(th / 0.02) ** 2)
        return p + n * d, n
    b.sheet(surf, 20, 7, shade=lambda v: lerp(1.0, 0.8, v))
    yoke(b)
    b.build()
    # 环片甲：六道铁箍
    b = Builder("hoops")
    bands(b, lambda u, v: torso(u, lerp(0.53, 0.07, v)), rows=6, nu=16, step=0.011)
    yoke(b)
    b.build()
    # 皮甲：三层厚皮
    b = Builder("jerkin")
    bands(b, lambda u, v: torso(u, lerp(0.53, 0.07, v)), rows=3, nu=16, step=0.013, dark=0.62)
    yoke(b)
    b.build()
    # 护心镜：一面鼓起的圆镜，朝 -Z，按原点做
    b = Builder("disc")
    prof = [(0.0, 0.078), (-0.010, 0.072), (-0.022, 0.045), (-0.027, 0.0)]
    for i in range(len(prof) - 1):
        (z0, r0), (z1, r1) = prof[i], prof[i + 1]
        for j in range(12):
            a0, a1 = j / 12 * math.tau, (j + 1) / 12 * math.tau
            am = (a0 + a1) * 0.5
            b.quad([Vector((max(r0, 1e-4) * math.cos(a0), max(r0, 1e-4) * math.sin(a0), z0)), Vector((max(r0, 1e-4) * math.cos(a1), max(r0, 1e-4) * math.sin(a1), z0)),
                    Vector((max(r1, 1e-4) * math.cos(a1), max(r1, 1e-4) * math.sin(a1), z1)), Vector((max(r1, 1e-4) * math.cos(a0), max(r1, 1e-4) * math.sin(a0), z1))],
                   Vector((math.cos(am) * 0.4, math.sin(am) * 0.4, -1.0)), [0.7 if i == 0 else 1.0, 0.7 if i == 0 else 1.0, 1.0, 1.0])
    b.build()
    for sx, nm in ((1.0, "r"), (-1.0, "l")):
        # 大袖：肩上垂下的一方甲片
        b = Builder("sode_" + nm)

        def sode(u, v):
            return Vector((sx * (0.295 + 0.05 * v), 0.545 - 0.29 * v, lerp(-0.135, 0.135, u))), Vector((sx, 0.2, 0.0)).normalized()
        b.lamellae(sode, rows=4, cols=3, step=0.010, ridge=0.003, stagger=False)
        b.build()
        # 环片的披膊：三道铁片箍着肩
        b = Builder("spaulder_" + nm)
        S = Vector((sx * 0.205, 0.515, 0.0))
        A = Vector((sx * 0.55, -0.835, 0.0)).normalized()
        NN = Vector((sx * 0.835, 0.55, 0.0)).normalized()
        Z = Vector((0.0, 0.0, 1.0))

        def sp(u, v):
            ph = lerp(-1.5, 1.5, u)
            n = NN * math.cos(ph) + Z * math.sin(ph)
            return S + A * (v * 0.19 - 0.02) + n * lerp(0.086, 0.100, v), n
        bands(b, sp, rows=3, nu=6, step=0.010)
        b.build()


def skirt_surf(u, v):
    x, z, nx, nz = ring(lerp(0.232, 0.300, v ** 0.9), lerp(0.158, 0.222, v ** 0.9), u * math.tau, 2.3)
    return Vector((x, -v, z)), Vector((nx, 0.12, nz)).normalized()


PANELS = ((-0.118, 0.118, 5), (0.142, 0.358, 4), (0.382, 0.618, 5), (0.642, 0.858, 4))


def make_drapes():
    # 布的下裳：四幅打褶的布（长度 1，用时按长短拉伸）
    b = Builder("drape")
    for a0, a1, cols in PANELS:
        n = cols * 2
        for i in range(n):
            for j in range(3):
                pts, cs = [], []
                for (k, vv) in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                    p, nn = skirt_surf(lerp(a0, a1, k / n), vv / 3.0)
                    fold = (1.0 if k % 2 == 0 else -1.0) * 0.006 * (0.3 + 0.7 * vv / 3.0)
                    pts.append(p + nn * fold)
                    cs.append((1.0 if k % 2 == 0 else 0.7) * lerp(0.92, 1.0, vv / 3.0))
                pm, nm = skirt_surf(lerp(a0, a1, (i + 0.5) / n), (j + 0.5) / 3.0)
                b.quad(pts, nm, cs)
                b.quad([p - nm * 0.003 for p in pts], -nm, [0.5] * 4)
    b.build()
    # 皮条裙：两层错开的皮条
    b = Builder("pteruges")
    for a0, a1, cols in PANELS:
        b.lamellae(skirt_surf, rows=2, cols=cols + 1, step=0.009, ridge=0.002, u0=a0, u1=a1, stagger=True)
    b.build()


bpy.ops.wm.read_factory_settings(use_empty=True)
make_tack()
make_weapons()
make_helm_g()
make_limb("bracer", 0.05, 0.225, 0.049, 0.037, 2, 8)
make_limb("greave", 0.03, 0.385, 0.064, 0.047, 3, 8)
make_cuirass()
make_skirt()
make_pauldron(1.0, "pauldron_r")
make_pauldron(-1.0, "pauldron_l")
make_helm()
make_headgear()
make_body_armor()
make_drapes()
bpy.ops.export_scene.gltf(filepath=os.path.abspath(OUT), export_format="GLB", export_yup=True, export_apply=True,
                          export_normals=True, export_texcoords=False, export_materials="EXPORT", export_animations=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True)
print("写出", os.path.abspath(OUT))
