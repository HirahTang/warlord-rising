"""用 Blender 生成原创的甲胄网格（札甲身、裙甲、披膊、铁胄），导出给游戏用。全部由本脚本的几何算出来，不含任何外来模型。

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

def torso(u, y):
    rx, rz = keyed(TORSO, y)
    x, z, nx, nz = ring(rx, rz, u * math.tau)
    return Vector((x, y, z)), Vector((nx, 0.0, nz))

def make_cuirass():
    b = Builder("cuirass")
    b.lamellae(lambda u, v: torso(u, lerp(0.53, 0.07, v)), rows=5, cols=12, step=0.017, ridge=0.007, closed=True)
    # 肩上到领口：一圈斜面
    def yoke(u, v):
        y = lerp(0.585, 0.53, v)
        rx = lerp(0.095, 0.214, v ** 0.8)
        rz = lerp(0.085, 0.160, v ** 0.8)
        x, z, nx, nz = ring(rx, rz, u * math.tau)
        return Vector((x, y, z)), Vector((nx * 0.5, 0.86, nz * 0.5))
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
        return Vector((x, y, z)), Vector((nx, 0.0, nz))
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


bpy.ops.wm.read_factory_settings(use_empty=True)
make_helm_g()
make_limb("bracer", 0.05, 0.225, 0.049, 0.037, 2, 8)
make_limb("greave", 0.03, 0.385, 0.064, 0.047, 3, 8)
make_cuirass()
make_skirt()
make_pauldron(1.0, "pauldron_r")
make_pauldron(-1.0, "pauldron_l")
make_helm()
bpy.ops.export_scene.gltf(filepath=os.path.abspath(OUT), export_format="GLB", export_yup=True, export_apply=True,
                          export_normals=True, export_texcoords=False, export_materials="EXPORT", export_animations=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_active_vertex_color_when_no_material=True)
print("写出", os.path.abspath(OUT))
