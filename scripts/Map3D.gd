extends Node3D
# 2.5D 大地图：按高度图分块生成的立体地形（山、林、河、海），立体的城池，队伍是带动作的人物模型。
# 镜头斜俯视、正北朝上，滚轮缩放。经纬度 → 地图坐标见 pos3()。

signal city_clicked(city)
signal village_clicked(v)
signal party_clicked(id)
signal ground_clicked(ll)

const HS = preload("res://scripts/Humanoid.gd")
const K := 6.0              # 一度经度 = 多少地图单位
const LAT_K := 1.18         # 纬度方向拉长些（与旧地图一致）
const VS := 1.15            # 高度的夸张倍数
const H_LON0 := -18.0       # 高度图的西北角与分辨率（tools/gen_map.py）
const H_LAT1 := 60.0
const HPX := 16.0
const CHUNK := 8.0          # 一块地形多少度见方
const RES := 0.125          # 网格间距（度）
const FIG := 0.62           # 人物模型缩到多大
const PITCH := 0.9          # 镜头俯角（弧度）
const DIST_MIN := 11.0
const DIST_MAX := 120.0

var targets: Array = []
var selected := ""
var marching := false
var zoom := 1.0:
	set(v):
		zoom = v
		dist = clampf(52.0 / maxf(0.05, v), DIST_MIN, DIST_MAX)
var dist := 60.0
var focus := Vector2(113.0, 34.0)      # 镜头看着的经纬度
var hd: PackedByteArray
var hw := 0
var hh := 0
var chunks := {}            # Vector2i -> Node3D
var queue: Array = []
var cam: Camera3D
var water: MeshInstance3D
var static_root: Node3D     # 道路、城池：换剧本时重建
var city_nodes := {}        # 城名 -> {flag, label, info, f}
var built_for := ""
var rings: Array = []
var party_nodes := {}       # id -> {n, m, label, ring, ll, men}
var me := {}
var me_sig := ""
var you_mark: Node3D
var kai: SystemFont
var clock := 0.0
var dragging := false
var drag_moved := 0.0
var tip: PanelContainer = null      # 光标停在城、村上时的小牌子
var tip_sw: ColorRect
var tip_lb: Label
var tip_key := ""
var block_tip := false      # 有窗口盖着地图时不弹牌子（由主界面设）
var tree_cone: Mesh
var tree_ball: Mesh
var tree_mat: StandardMaterial3D
var terr_mat: StandardMaterial3D
var _mats := {}
const B_STEP := 0.2         # 划地盘用的格子（度）
const B_REACH := 4.0        # 一座城管得到多远（度）；再远就是无主之地
var border_node: MeshInstance3D = null
var border_mat: ShaderMaterial
var border_sig := ""
var bgrid: PackedInt32Array      # 每格归哪座城（-1 无主，-2 水面）
var bnames: Array = []
var bgrid_for := ""
var bx0 := 0.0
var by0 := 0.0
var bw := 0
var bh := 0
var border_segs := 0        # 画了多少段（测试用）
const FILL_NEAR := 38.0     # 镜头比这近：版图不上色
const FILL_FAR := 75.0      # 比这远：颜色最浓
var fill_node: MeshInstance3D = null
var fill_mat: ShaderMaterial
var fill_cells := PackedInt32Array()      # 有主的陆地格子
var fill_verts := PackedVector3Array()
var fill_idx := PackedInt32Array()


func _ready() -> void:
	kai = SystemFont.new()
	kai.font_names = PackedStringArray(["Kaiti SC", "STKaiti", "KaiTi", "Songti SC", "Hiragino Sans GB"])
	hw = World.hw
	hh = World.hh
	hd = World.hd
	_build_env()
	static_root = Node3D.new()
	add_child(static_root)
	_build_rivers()
	queue_redraw()


# ───────────── 坐标与高度 ─────────────

func pos3(lon: float, lat: float, y := 0.0) -> Vector3:
	return Vector3((lon - 60.0) * K, y, -(lat - 34.0) * K * LAT_K)


func ll_of(p: Vector3) -> Vector2:
	return Vector2(p.x / K + 60.0, -p.z / (K * LAT_K) + 34.0)


func _hraw(x: int, y: int) -> float:
	var i := (clampi(y, 0, hh - 1) * hw + clampi(x, 0, hw - 1)) * 4
	return (hd[i] * 256 + hd[i + 1]) / 65535.0 * 5.0 - 1.0


# 某处的地面高度（地图单位，海面为 0；海里为负）
func height(lon: float, lat: float) -> float:
	var fx := (lon - H_LON0) * HPX - 0.5
	var fy := (H_LAT1 - lat) * HPX - 0.5
	var x0 := floori(fx)
	var y0 := floori(fy)
	var tx := fx - x0
	var ty := fy - y0
	var a := lerpf(_hraw(x0, y0), _hraw(x0 + 1, y0), tx)
	var b := lerpf(_hraw(x0, y0 + 1), _hraw(x0 + 1, y0 + 1), tx)
	return lerpf(a, b, ty) * VS


func ground(lon: float, lat: float) -> Vector3:
	return pos3(lon, lat, maxf(0.0, height(lon, lat)))


# 一片占地（半径 r 个地图单位）里最高的地面：房子、城墙立在这个高度上，底下垫土台，坡地也埋不住
func plateau(lon: float, lat: float, r: float) -> Vector3:
	var top := maxf(0.0, height(lon, lat))
	var dl := r / K
	for o in [Vector2(dl, 0), Vector2(-dl, 0), Vector2(0, dl / LAT_K), Vector2(0, -dl / LAT_K), Vector2(dl, dl / LAT_K) * 0.7, Vector2(-dl, dl / LAT_K) * 0.7, Vector2(dl, -dl / LAT_K) * 0.7, Vector2(-dl, -dl / LAT_K) * 0.7]:
		top = maxf(top, height(lon + o.x, lat + o.y))
	return pos3(lon, lat, top + 0.02)


static func mat(c: Color, unshaded := false) -> StandardMaterial3D:
	return HS.mat(c) if not unshaded else _flat(c)


static func _flat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


func _mi(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE, shadow := true) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ───────────── 天光、海面、镜头 ─────────────

func _build_env() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#9fb9cf")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#dfe8f0")
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("#a9c0d4")
	env.fog_density = 0.001
	env.ssao_enabled = true
	env.ssao_radius = 0.8
	env.ssao_intensity = 1.4
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.05
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -38, 0)
	sun.light_energy = 1.3
	sun.light_color = Color("#fff0d8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 38.0
	cam.near = 0.5
	cam.far = 900.0
	add_child(cam)
	cam.make_current()
	# 海面：一大片半透的水，跟着镜头走
	water = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	water.mesh = pm
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled;
uniform sampler2D depth_tex : hint_depth_texture, filter_linear;
void fragment() {
	vec2 p = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xz;
	float w = sin(p.x * 1.7 + TIME * 0.9) * sin(p.y * 2.3 - TIME * 0.7) * 0.5 + sin(p.x * 0.6 - p.y * 0.8 + TIME * 0.5) * 0.5;
	float d = texture(depth_tex, SCREEN_UV).r;
	vec4 up = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, d, 1.0);
	float depth = clamp((VERTEX.z - up.z / up.w) * 0.9, 0.0, 1.0);      // 水有多深：浅处透出沙底
	vec3 shallow = vec3(0.36, 0.66, 0.72);
	vec3 deep = vec3(0.09, 0.27, 0.46);
	ALBEDO = mix(shallow, deep, depth) + w * 0.025;
	ALPHA = mix(0.55, 0.93, depth);
	ROUGHNESS = 0.18;
	METALLIC = 0.2;
	NORMAL_MAP = vec3(0.5 + w * 0.06, 0.5 - w * 0.05, 1.0);
}"""
	var wm := ShaderMaterial.new()
	wm.shader = sh
	water.material_override = wm
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(water)
	terr_mat = StandardMaterial3D.new()
	terr_mat.vertex_color_use_as_albedo = true
	terr_mat.vertex_color_is_srgb = true
	terr_mat.roughness = 0.95
	# 地表的细碎纹理：一张噪声图按世界坐标平铺，乘在顶点色上
	var gn := FastNoiseLite.new()
	gn.frequency = 0.045
	gn.fractal_octaves = 5
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.72, 0.72, 0.72))
	ramp.set_color(1, Color(1.12, 1.12, 1.12))
	var nt := NoiseTexture2D.new()
	nt.noise = gn
	nt.seamless = true
	nt.width = 512
	nt.height = 512
	nt.color_ramp = ramp
	nt.generate_mipmaps = true
	terr_mat.albedo_texture = nt
	terr_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	terr_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tree_cone = HS.cyl(0.0, 0.5, 1.5, 6)
	tree_ball = HS.ball(0.55)
	tree_mat = StandardMaterial3D.new()
	tree_mat.vertex_color_use_as_albedo = true
	tree_mat.vertex_color_is_srgb = true
	tree_mat.roughness = 1.0
	you_mark = Node3D.new()
	add_child(you_mark)
	var tm := TorusMesh.new()
	tm.inner_radius = 1.15
	tm.outer_radius = 1.35
	tm.rings = 28
	tm.ring_segments = 5
	_mi(you_mark, tm, _flat(Color("#ffd24a")), Vector3(0, 0.12, 0), Vector3.ZERO, Vector3.ONE, false)
	var yl := Label3D.new()
	yl.text = Lang.t("你")
	yl.font = Game.font
	yl.font_size = 40
	yl.outline_size = 10
	yl.modulate = Color("#ffd24a")
	yl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	yl.fixed_size = true
	yl.pixel_size = 0.0007
	yl.no_depth_test = true
	yl.position = Vector3(0, 3.2, 0)
	you_mark.add_child(yl)


# 镜头看向某个经纬度
func follow(ll: Vector2) -> void:
	focus = ll


func look_at_ll(ll: Vector2, z: float) -> void:
	focus = ll
	zoom = z


func zoom_by(k: float) -> void:
	dist = clampf(dist / k, DIST_MIN, DIST_MAX)


func _update_cam() -> void:
	focus.x = clampf(focus.x, -15.0, 139.0)
	focus.y = clampf(focus.y, 9.0, 57.0)
	var t := pos3(focus.x, focus.y, maxf(0.0, height(focus.x, focus.y)) * 0.5)
	cam.position = t + Vector3(0, sin(PITCH), cos(PITCH)) * dist
	cam.look_at(t)
	# 右边四分之一是面板：把视野中心左移，让所看之处落在地图区域正中
	var vp := get_viewport().get_visible_rect().size
	cam.h_offset = dist * tan(deg_to_rad(cam.fov) * 0.5) * (vp.x / vp.y) * 0.25
	water.position = Vector3(t.x, 0.0, t.z)
	if border_mat != null:
		border_mat.set_shader_parameter("w", clampf(dist * 0.011, 0.22, 1.1))      # 拉远了线也看得见
	if fill_mat != null:
		var fa := smoothstep(FILL_NEAR, FILL_FAR, dist)      # 拉远了才给版图上色
		fill_node.visible = fa > 0.01
		fill_mat.set_shader_parameter("fade", fa)
	(cam.get_parent().get_child(0) as WorldEnvironment).environment.fog_density = 0.0012 * 30.0 / maxf(30.0, dist)


# ───────────── 地形分块 ─────────────

func _need_chunks() -> void:
	var half := dist * 0.9 / K + 3.0
	var x0 := floori((focus.x - half * 1.25) / CHUNK)
	var x1 := floori((focus.x + half * 1.25) / CHUNK)
	var y0 := floori((focus.y - half * 0.65) / CHUNK)
	var y1 := floori((focus.y + half * 1.3) / CHUNK)
	var want := {}
	for cy in range(y0, y1 + 1):
		for cx in range(x0, x1 + 1):
			if cx * CHUNK > 142.0 or (cx + 1) * CHUNK < -18.0 or cy * CHUNK > 60.0 or (cy + 1) * CHUNK < 6.0:
				continue
			var key := Vector2i(cx, cy)
			want[key] = true
			if not chunks.has(key) and not queue.has(key):
				queue.append(key)
	for key in chunks.keys():
		if not want.has(key) and (absi(key.x - floori(focus.x / CHUNK)) > (x1 - x0) / 2 + 2 or absi(key.y - floori(focus.y / CHUNK)) > (y1 - y0) / 2 + 2):
			chunks[key].queue_free()
			chunks.erase(key)
	queue = queue.filter(func(k): return want.has(k))
	if not queue.is_empty():
		var c := Vector2(focus.x / CHUNK - 0.5, focus.y / CHUNK - 0.5)
		queue.sort_custom(func(a, b): return Vector2(a).distance_squared_to(c) < Vector2(b).distance_squared_to(c))
		var key2: Vector2i = queue.pop_front()
		chunks[key2] = _build_chunk(key2)


func _ground_color(h: float, forest: float, arid: float, lat: float, slope: float) -> Color:
	if h < 0.0:
		return Color(0.78, 0.72, 0.52).lerp(Color(0.2, 0.3, 0.36), clampf(-h * 2.5, 0.0, 1.0))
	var warm := clampf((38.0 - lat) / 22.0, 0.0, 1.0)      # 越往南越润
	var grass := Color(0.36, 0.47, 0.21).lerp(Color(0.24, 0.44, 0.17), warm)
	if lat > 46.0:
		grass = grass.lerp(Color(0.45, 0.5, 0.33), clampf((lat - 46.0) / 8.0, 0.0, 1.0))
	var dry := Color(0.72, 0.6, 0.37).lerp(Color(0.52, 0.5, 0.28), clampf(1.0 - (arid - 0.5) * 2.0, 0.0, 1.0))
	var c := grass.lerp(dry, clampf(arid * 1.25, 0.0, 1.0))
	c = c.lerp(Color(0.2, 0.38, 0.17), forest * 0.6)
	if h < 0.07:
		c = c.lerp(Color(0.82, 0.76, 0.56), clampf(1.0 - h / 0.07, 0.0, 1.0) * 0.8)      # 滩涂
	var rock := clampf((h / VS - 1.0) * 1.3, 0.0, 1.0)
	rock = maxf(rock, clampf((slope - 0.35) * 3.0, 0.0, 1.0))
	c = c.lerp(Color(0.52, 0.47, 0.4), rock * 0.85)
	var snow_line := 3.3 - clampf((lat - 28.0) * 0.035, -0.2, 0.9)
	c = c.lerp(Color(0.95, 0.96, 0.98), clampf((h / VS - snow_line) * 3.0, 0.0, 1.0))
	return c


func _build_chunk(key: Vector2i) -> Node3D:
	var root := Node3D.new()
	add_child(root)
	var n := int(CHUNK / RES)
	var lon0 := key.x * CHUNK
	var lat0 := key.y * CHUNK
	var w := n + 3
	var hs := PackedFloat32Array()
	hs.resize(w * w)
	var px0 := int((lon0 - RES - H_LON0) * HPX)
	var py0 := int((H_LAT1 - (lat0 - RES)) * HPX)
	var stp := int(RES * HPX)
	for j in w:
		for i in w:
			hs[j * w + i] = _hraw(px0 + i * stp, py0 - j * stp) * VS
	var verts := PackedVector3Array()
	var norms := PackedVector3Array()
	var cols := PackedColorArray()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	verts.resize((n + 1) * (n + 1))
	norms.resize(verts.size())
	cols.resize(verts.size())
	uvs.resize(verts.size())
	var dx := 2.0 * RES * K
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var cones: Array = []
	var balls: Array = []
	for j in n + 1:
		var lat := lat0 + j * RES
		for i in n + 1:
			var lon := lon0 + i * RES
			var a := (j + 1) * w + (i + 1)
			var h := hs[a]
			var nx := (hs[a - 1] - hs[a + 1]) / dx
			var nz := (hs[a + w] - hs[a - w]) / (dx * LAT_K)
			var nr := Vector3(nx, 1.0, nz).normalized()
			var pi := ((py0 - (j + 1) * stp) * hw + px0 + (i + 1) * stp) * 4
			var forest := 0.0
			var arid := 0.0
			if pi >= 0 and pi + 3 < hd.size():
				forest = hd[pi + 2] / 255.0
				arid = hd[pi + 3] / 255.0
			var v := (n + 1) * j + i
			verts[v] = pos3(lon, lat, h)
			uvs[v] = Vector2(verts[v].x, verts[v].z) * 0.085
			norms[v] = nr
			cols[v] = _ground_color(h, forest, arid, lat, 1.0 - nr.y) * (0.9 + 0.2 * rng.randf())      # 田野深浅不一
			if forest > 0.12 and h > 0.05 and i < n and j < n and rng.randf() < forest * 1.1:
				var tl := lon + rng.randf() * RES
				var tt := lat + rng.randf() * RES
				var sc := rng.randf_range(0.2, 0.34)
				var tc := Color(0.16, 0.36, 0.16).lerp(Color(0.3, 0.5, 0.2), rng.randf())
				if lat > 44.0 or h > 1.2 * VS:
					tc = tc.lerp(Color(0.12, 0.28, 0.2), 0.6)
				var tp := pos3(tl, tt, maxf(0.0, height(tl, tt)))
				if lat < 27.0:
					balls.append([Transform3D(Basis.from_scale(Vector3(sc, sc * 0.9, sc)), tp + Vector3(0, sc * 0.45, 0)), tc])
				else:
					cones.append([Transform3D(Basis.from_scale(Vector3(sc, sc * rng.randf_range(0.9, 1.3), sc)), tp + Vector3(0, sc * 0.7, 0)), tc])
	for j in n:
		for i in n:
			var v0 := (n + 1) * j + i
			idx.append(v0)
			idx.append(v0 + n + 1)
			idx.append(v0 + 1)
			idx.append(v0 + 1)
			idx.append(v0 + n + 1)
			idx.append(v0 + n + 2)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_NORMAL] = norms
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_INDEX] = idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = terr_mat
	root.add_child(mi)
	# 这一块里的村落：几间茅舍、一圈田
	for v in Game.villages:
		var vd: Dictionary = Game.villages[v]
		if float(vd.lon) < lon0 or float(vd.lon) >= lon0 + CHUNK or float(vd.lat) < lat0 or float(vd.lat) >= lat0 + CHUNK:
			continue
		var vn := Node3D.new()
		root.add_child(vn)
		vn.position = plateau(float(vd.lon), float(vd.lat), 0.85)
		vn.scale = Vector3.ONE * 1.25
		var vr := RandomNumberGenerator.new()
		vr.seed = hash(v)
		_mi(vn, HS.cyl(0.78, 0.95, 1.2, 16), mat(Color("#a89058")), Vector3(0, -0.59, 0), Vector3.ZERO, Vector3(1, 1, 0.8), false)      # 土台
		_mi(vn, HS.cyl(0.75, 0.75, 0.02, 16), mat(Color("#c8b070")), Vector3(0, 0.02, 0), Vector3.ZERO, Vector3(1, 1, 0.8), false)
		for k in 5:
			var hp := Vector3(vr.randf_range(-0.45, 0.45), 0, vr.randf_range(-0.32, 0.32))
			_mi(vn, HS.box(Vector3(0.2, 0.12, 0.15)), mat(Color("#c8b48a")), hp + Vector3(0, 0.06, 0), Vector3(0, vr.randf() * PI, 0), Vector3.ONE, false)
			_mi(vn, HS.cyl(0.0, 0.17, 0.11, 4), mat(Color("#8a7444")), hp + Vector3(0, 0.175, 0), Vector3(0, PI / 4, 0), Vector3(1, 1, 0.8), false)
		var vl := _label(vn, v, 22, Color("#f0e6c8"), 0.0, 30.0)
		vl.position = Vector3(0, 0.1, 0.7)
	for pair in [[cones, tree_cone], [balls, tree_ball]]:
		var list: Array = pair[0]
		if list.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = pair[1]
		mm.instance_count = list.size()
		for t in list.size():
			mm.set_instance_transform(t, list[t][0])
			mm.set_instance_color(t, list[t][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = tree_mat
		root.add_child(mmi)
	return root


# ───────────── 江河、道路 ─────────────

# 贴着地面的一条带子：pts 为经纬度折线
func _ribbon(st: SurfaceTool, pts: Array, width: float, lift: float, col: Color, on_water := false) -> void:
	var path: Array = []
	for k in pts.size() - 1:
		var a: Vector2 = pts[k]
		var b: Vector2 = pts[k + 1]
		var seg := maxi(1, int(a.distance_to(b) / 0.12))
		for s in seg:
			path.append(a.lerp(b, s / float(seg)))
	path.append(pts[pts.size() - 1])
	var prev_l := Vector3.ZERO
	var prev_r := Vector3.ZERO
	for k in path.size():
		var ll: Vector2 = path[k]
		var y := 0.03 if on_water else maxf(0.0, height(ll.x, ll.y)) + lift
		var p := pos3(ll.x, ll.y, y)
		var nx: Vector2 = path[mini(k + 1, path.size() - 1)]
		var pv: Vector2 = path[maxi(k - 1, 0)]
		var d := pos3(nx.x, nx.y) - pos3(pv.x, pv.y)
		var side := Vector3(-d.z, 0, d.x).normalized() * width * 0.5
		var l := p - side
		var r := p + side
		if k > 0 and (not on_water or k % 4 < 2):      # 海路画成虚线
			for v in [prev_l, prev_r, l, prev_r, r, l]:
				st.set_color(col)
				st.set_normal(Vector3.UP)
				st.add_vertex(v)
		prev_l = l
		prev_r = r


func _build_rivers() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r in DB.RIVERS:
		var pts: Array = []
		for i in range(0, r.size(), 2):
			pts.append(Vector2(r[i], r[i + 1]))
		for it in 3:      # 把折线磨圆
			var sm: Array = [pts[0]]
			for i in pts.size() - 1:
				sm.append(pts[i].lerp(pts[i + 1], 0.25))
				sm.append(pts[i].lerp(pts[i + 1], 0.75))
			sm.append(pts[pts.size() - 1])
			pts = sm
		_ribbon(st, pts, 0.22, 0.035, Color(0.36, 0.62, 0.82))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.roughness = 0.2
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_roads() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for e in Game.edges:
		if not Game.cities.has(e[0]) or not Game.cities.has(e[1]):
			continue
		var a := World.city_pos(e[0])
		var b := World.city_pos(e[1])
		var sea := World.is_sea(a.lerp(b, 0.5)) or (World.is_sea(a.lerp(b, 0.35)) and World.is_sea(a.lerp(b, 0.65)))
		if sea:
			_ribbon(st, [a, b], 0.14, 0.0, Color(0.95, 0.97, 1.0), true)
		else:
			_ribbon(st, [a, b], 0.11, 0.05, Color(0.62, 0.5, 0.32))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.vertex_color_is_srgb = true
	m.roughness = 1.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	static_root.add_child(mi)


# ───────────── 城池 ─────────────

func _label(parent: Node3D, text: String, size: int, col: Color, y: float, far: float) -> Label3D:
	var l := Label3D.new()
	l.text = Lang.fix(text)
	l.font = kai
	l.font_size = size
	l.outline_size = 12
	l.outline_modulate = Color(0.08, 0.05, 0.02, 0.9)
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.fixed_size = true
	l.pixel_size = 0.00075
	l.no_depth_test = true
	l.render_priority = 2
	l.position = Vector3(0, y, 0)
	l.visibility_range_end = far
	parent.add_child(l)
	return l


func _city_style(cul: String) -> Dictionary:
	var late: bool = Game.scenario == "suitang" or Game.scenario == "wudai"
	match cul:
		"steppe":
			return {"wall": "#8a7250", "top": "yurt", "roof": "#e6dcc4", "body": "#e6dcc4"}
		"india", "sea":
			return {"wall": "#b4654a", "top": "spire", "roof": "#c8785a", "body": "#d8c4a0"}
		"arab":
			return {"wall": "#d8c8a0", "top": "dome", "roof": "#3f8f5a", "body": "#e6dcc0"}
		"persia", "xiyu":
			return {"wall": "#c8a878", "top": "dome" if late else "keep", "roof": "#3f9a9a", "body": "#d4bc90"}
		"rome":
			return {"wall": "#d8d0bc", "top": "dome" if late else "temple", "roof": "#b4553a", "body": "#e8e0cc"}
		"north", "tibet":
			return {"wall": "#8f8a80" if cul == "north" else "#e6e0d2", "top": "keep", "roof": "#6a2a22", "body": "#b8a888" if cul == "north" else "#ece6d8"}
	return {"wall": "#8d8576", "top": "pagoda", "roof": "#3a3a40", "body": "#b8442e"}


func _build_cities() -> void:
	for c in static_root.get_children():
		c.queue_free()
	city_nodes.clear()
	# 城与城之间不再画连线：现在是自由行军，路线只在规则里用（AI 出兵、调兵看相邻）
	for c in Game.cities:
		var ci: Dictionary = Game.cities[c]
		var sz := int(ci.size)
		var st := _city_style(Game.culture_of(c))
		var n := Node3D.new()
		static_root.add_child(n)
		var w: float = [0.0, 1.0, 1.35, 1.75][clampi(sz, 1, 3)]
		n.position = plateau(float(ci.lon), float(ci.lat), w * 1.35 * 0.75)
		n.scale = Vector3.ONE * 1.35
		var wall := mat(Color(str(st.wall)))
		var body := mat(Color(str(st.body)))
		var roof := mat(Color(str(st.roof)))
		var wh := 0.24
		# 城墙：四面墙 + 四角敌楼 + 南门
		for s in [-1.0, 1.0]:
			_mi(n, HS.box(Vector3(w, wh, 0.09)), wall, Vector3(0, wh / 2, s * w / 2))
			_mi(n, HS.box(Vector3(0.09, wh, w)), wall, Vector3(s * w / 2, wh / 2, 0))
			for t in [-1.0, 1.0]:
				_mi(n, HS.box(Vector3(0.17, wh + 0.1, 0.17)), wall, Vector3(s * w / 2, (wh + 0.1) / 2, t * w / 2))
		_mi(n, HS.box(Vector3(0.2, wh + 0.14, 0.14)), wall, Vector3(0, (wh + 0.14) / 2, w / 2))
		_mi(n, HS.box(Vector3(0.1, 0.17, 0.15)), mat(Color("#2a1c12")), Vector3(0, 0.085, w / 2 + 0.005), Vector3.ZERO, Vector3.ONE, false)
		_mi(n, HS.box(Vector3(w, 0.03, w)), mat(Color("#b8a888")), Vector3(0, 0.015, 0), Vector3.ZERO, Vector3.ONE, false)
		_mi(n, HS.box(Vector3(w + 0.12, 1.4, w + 0.12)), mat(Color(str(st.wall)).darkened(0.22)), Vector3(0, -0.7, 0), Vector3.ZERO, Vector3.ONE, false)      # 城基：坡地上也立得住
		# 城中民居
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(c)
		for k in 2 + sz * 3:
			var hp := Vector3(rng.randf_range(-0.38, 0.38) * w, 0, rng.randf_range(-0.38, 0.38) * w)
			if hp.length() < 0.22 * w:
				continue
			_mi(n, HS.box(Vector3(0.16, 0.1, 0.12)), body.duplicate() if false else mat(Color(str(st.body)).darkened(0.12)), hp + Vector3(0, 0.05, 0), Vector3(0, rng.randf() * PI, 0), Vector3.ONE, false)
			_mi(n, HS.cyl(0.0, 0.13, 0.07, 4), roof, hp + Vector3(0, 0.135, 0), Vector3(0, PI / 4, 0), Vector3(1.0, 1.0, 0.8), false)
		# 城心的楼阁，样式看风土
		var top_y := 0.0
		match str(st.top):
			"pagoda":
				var tw := 0.42
				var y := 0.0
				for t in sz + 1:
					_mi(n, HS.box(Vector3(tw * 0.7, 0.16, tw * 0.7)), body, Vector3(0, y + 0.08, 0))
					_mi(n, HS.cyl(tw * 0.12, tw * 0.78, 0.11, 4), roof, Vector3(0, y + 0.215, 0), Vector3(0, PI / 4, 0))
					y += 0.27
					tw *= 0.8
				top_y = y
			"yurt":
				for k in sz + 1:
					var yp := Vector3((k - sz * 0.5) * 0.3, 0, 0.05 * (k % 2))
					_mi(n, HS.cyl(0.14, 0.16, 0.12, 10), body, yp + Vector3(0, 0.06, 0))
					_mi(n, HS.cyl(0.02, 0.16, 0.1, 10), roof, yp + Vector3(0, 0.17, 0))
				top_y = 0.3
			"dome":
				_mi(n, HS.box(Vector3(0.46, 0.22 + 0.06 * sz, 0.46)), body, Vector3(0, 0.11 + 0.03 * sz, 0))
				_mi(n, HS.ball(0.22), roof, Vector3(0, 0.24 + 0.06 * sz, 0), Vector3.ZERO, Vector3(1, 1.1, 1))
				if sz >= 2:
					for s in [-1.0, 1.0]:
						_mi(n, HS.cyl(0.03, 0.035, 0.55, 6), body, Vector3(s * 0.32, 0.275, 0.2))
				top_y = 0.5 + 0.06 * sz
			"temple":
				_mi(n, HS.box(Vector3(0.56, 0.06, 0.4)), body, Vector3(0, 0.03, 0))
				for k in 4:
					for s in [-1.0, 1.0]:
						_mi(n, HS.cyl(0.025, 0.025, 0.24, 6), body, Vector3(-0.22 + k * 0.147, 0.18, s * 0.15), Vector3.ZERO, Vector3.ONE, false)
				_mi(n, HS.box(Vector3(0.56, 0.05, 0.4)), body, Vector3(0, 0.325, 0))
				_mi(n, HS.cyl(0.0, 0.3, 0.14, 3), roof, Vector3(0, 0.42, 0), Vector3(PI / 2, 0, PI / 2), Vector3(1, 1.3, 1))
				top_y = 0.5
			"spire":
				var sw := 0.4
				var sy := 0.0
				for t in sz + 2:
					_mi(n, HS.box(Vector3(sw, 0.13, sw)), body if t % 2 == 0 else roof, Vector3(0, sy + 0.065, 0))
					sy += 0.13
					sw *= 0.74
				top_y = sy
			_:
				_mi(n, HS.box(Vector3(0.4, 0.3 + 0.1 * sz, 0.4)), body, Vector3(0, 0.15 + 0.05 * sz, 0))
				for k in 4:
					_mi(n, HS.box(Vector3(0.1, 0.07, 0.1)), roof, Vector3((k % 2 - 0.5) * 0.3, 0.335 + 0.1 * sz, (k / 2 - 0.5) * 0.3), Vector3.ZERO, Vector3.ONE, false)
				top_y = 0.4 + 0.1 * sz
		# 城头大旗：归谁就是谁的颜色
		_mi(n, HS.cyl(0.015, 0.02, 0.9, 5), mat(Color("#3a2a1a")), Vector3(0, top_y + 0.45, 0), Vector3.ZERO, Vector3.ONE, false)
		var flag := _mi(n, HS.box(Vector3(0.5, 0.3, 0.012)), _flat(Game.fcolor(ci.f)), Vector3(0.26, top_y + 0.72, 0), Vector3.ZERO, Vector3.ONE, false)
		var star := _mi(n, HS.ball(0.07), _flat(Color("#ffd24a")), Vector3(0, top_y + 0.95, 0), Vector3.ZERO, Vector3.ONE, false)
		var lb := _label(n, c, 44 if sz >= 3 else (38 if sz == 2 else 32), Color("#fff4d8"), -0.25, 150.0 if sz >= 3 else (95.0 if sz == 2 else 60.0))
		lb.position = Vector3(0, 0.1, w / 2 + 0.55)
		var info := _label(n, "", 22, Color("#e8dcc0"), 0.0, 34.0)
		info.position = Vector3(0, 0.1, w / 2 + 0.55)
		info.offset = Vector2(0, -44)
		city_nodes[c] = {"n": n, "flag": flag, "star": star, "info": info, "f": "?", "troops": -1, "w": w}
	built_for = "%s|%d" % [Game.scenario, Game.cities.size()]


# 城池归属、兵力、国都的变化（Main 每次刷新界面时调用）
func queue_redraw() -> void:
	if built_for != "%s|%d" % [Game.scenario, Game.cities.size()]:
		_build_cities()
	for c in city_nodes:
		if not Game.cities.has(c):
			continue
		var cn: Dictionary = city_nodes[c]
		var ci: Dictionary = Game.cities[c]
		if cn.f != str(ci.f):
			cn.f = str(ci.f)
			cn.flag.material_override = _flat(Game.fcolor(ci.f))
		cn.star.visible = Game.is_capital(c)
		if cn.troops != int(ci.troops):
			cn.troops = int(ci.troops)
			cn.info.text = Lang.fix("%s %d" % [Game.fname(ci.f), int(ci.troops)])
	_update_borders()
	# 可选目标与选中的城：地上的光圈
	for r in rings:
		r.queue_free()
	rings.clear()
	var marks: Array = []
	for c in targets:
		marks.append([c, Color("#ffd24a"), true])
	if selected != "" and not targets.has(selected):
		marks.append([selected, Color.WHITE, false])
	for mk in marks:
		if not city_nodes.has(mk[0]):
			continue
		var tm := TorusMesh.new()
		var rw: float = float(city_nodes[mk[0]].w) * 1.25
		tm.inner_radius = rw
		tm.outer_radius = rw + 0.14
		tm.rings = 32
		tm.ring_segments = 5
		var ring := _mi(self, tm, _flat(mk[1]), city_nodes[mk[0]].n.position + Vector3(0, 0.08, 0), Vector3.ZERO, Vector3.ONE, false)
		ring.set_meta("pulse", mk[2])
		rings.append(ring)


# ───────────── 势力分界线 ─────────────

# 每一格地归离它最近的城（太远的算无主之地）；只跟城的位置有关，换剧本才重算
func _border_grid() -> void:
	bnames = Game.cities.keys()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for c in bnames:
		var p := World.city_pos(c)
		lo = lo.min(p)
		hi = hi.max(p)
	bx0 = floorf(lo.x - B_REACH) - B_STEP
	by0 = floorf(lo.y - B_REACH) - B_STEP
	bw = int(ceilf((hi.x + B_REACH - bx0) / B_STEP)) + 2
	bh = int(ceilf((hi.y + B_REACH - by0) / B_STEP)) + 2
	bgrid = PackedInt32Array()
	bgrid.resize(bw * bh)
	bgrid.fill(-1)
	var bd := PackedFloat32Array()
	bd.resize(bw * bh)
	bd.fill(B_REACH * B_REACH)
	var r := int(B_REACH / B_STEP) + 1
	for i in bnames.size():
		var p := World.city_pos(bnames[i])
		var cx := int((p.x - bx0) / B_STEP)
		var cy := int((p.y - by0) / B_STEP)
		for iy in range(maxi(0, cy - r), mini(bh, cy + r + 1)):
			var dy := (by0 + (iy + 0.5) * B_STEP - p.y) * LAT_K
			for ix in range(maxi(0, cx - r), mini(bw, cx + r + 1)):
				var dx := bx0 + (ix + 0.5) * B_STEP - p.x
				var d := dx * dx + dy * dy
				var k := iy * bw + ix
				if d < bd[k]:
					bd[k] = d
					bgrid[k] = i
	for iy in bh:
		for ix in bw:
			var k := iy * bw + ix
			if bgrid[k] >= 0 and World.elevation(bx0 + (ix + 0.5) * B_STEP, by0 + (iy + 0.5) * B_STEP) <= 0.012:
				bgrid[k] = -2
	# 版图上色用的网格：每个有主的陆地格子一块，贴着地势
	fill_cells = PackedInt32Array()
	fill_verts = PackedVector3Array()
	fill_idx = PackedInt32Array()
	for iy in bh:
		for ix in bw:
			var k := iy * bw + ix
			if bgrid[k] < 0:
				continue
			var n := fill_verts.size()
			for o in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var lon: float = bx0 + (ix + int(o.x)) * B_STEP
				var lat: float = by0 + (iy + int(o.y)) * B_STEP
				fill_verts.append(pos3(lon, lat, maxf(0.0, height(lon, lat)) + 0.05))
			for q in [0, 1, 2, 0, 2, 3]:
				fill_idx.append(n + q)
			fill_cells.append(k)
	bgrid_for = "%s|%d" % [Game.scenario, Game.cities.size()]


func _update_fill(cf: PackedInt32Array, fl: Array) -> void:
	if fill_node == null:
		fill_node = MeshInstance3D.new()
		fill_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, depth_test_disabled;
uniform float fade = 0.0;
void fragment() { ALBEDO = pow(COLOR.rgb, vec3(2.2)); ALPHA = COLOR.a * fade; }
"""
		fill_mat.shader = sh
		fill_mat.render_priority = -1
		fill_node.material_override = fill_mat
		fill_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fill_node)
	if fill_cells.is_empty():
		fill_node.mesh = null
		return
	var fcol: Array = []
	for f in fl:
		var c := Game.fcolor(f)
		fcol.append(Color(c.r, c.g, c.b, 0.27 if Game.factions.has(f) else 0.0))
	var cols := PackedColorArray()
	cols.resize(fill_verts.size())
	for i in fill_cells.size():
		var c: Color = fcol[cf[bgrid[fill_cells[i]]]]
		for q in 4:
			cols[i * 4 + q] = c
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = fill_verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = fill_idx
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	fill_node.mesh = am


func _update_borders() -> void:
	if bgrid_for != "%s|%d" % [Game.scenario, Game.cities.size()]:
		_border_grid()
		border_sig = ""
	var fl: Array = []       # 势力编号
	var fid := {}
	var cf := PackedInt32Array()
	cf.resize(bnames.size())
	var parts := PackedStringArray()
	for i in bnames.size():
		var f := str(Game.cities[bnames[i]].f) if Game.cities.has(bnames[i]) else ""
		if not fid.has(f):
			fid[f] = fl.size()
			fl.append(f)
		cf[i] = fid[f]
		parts.append(f)
	var sig := "|".join(parts)
	for f in fl:
		sig += "#" + Game.fcolor(f).to_html()
	if sig == border_sig:
		return
	border_sig = sig
	_update_fill(cf, fl)
	# 每格归哪个势力
	var own := PackedInt32Array()
	own.resize(bw * bh)
	for k in bw * bh:
		own[k] = cf[bgrid[k]] if bgrid[k] >= 0 else bgrid[k]
	# 相邻两格归属不同，中间那条格边就是界线的一小段。有向：编号大的一方总在前进方向的左手
	var VW := bw + 1
	var e_from := PackedInt32Array()
	var e_to := PackedInt32Array()
	var e_key := PackedInt32Array()
	for iy in bh - 1:
		for ix in bw - 1:
			var a := own[iy * bw + ix]
			if a == -2:
				continue
			for dir in 2:
				var b := own[iy * bw + ix + 1] if dir == 0 else own[(iy + 1) * bw + ix]
				if b == a or b == -2 or (a < 0 and b < 0):
					continue
				var v0: int
				var v1: int
				if dir == 0:      # 东邻：竖边，朝北走时左手是西
					v0 = iy * VW + ix + 1
					v1 = (iy + 1) * VW + ix + 1
					if b > a:
						var t := v0
						v0 = v1
						v1 = t
				else:             # 北邻：横边，朝东走时左手是北
					v0 = (iy + 1) * VW + ix
					v1 = (iy + 1) * VW + ix + 1
					if a > b:
						var t2 := v0
						v0 = v1
						v1 = t2
				e_from.append(v0)
				e_to.append(v1)
				e_key.append(maxi(a, b) * 1024 + mini(a, b) + 1)
	var out := {}
	var indeg := {}
	var VN := VW * (bh + 1)
	for i in e_from.size():
		var k0 := e_key[i] * VN + e_from[i]
		if not out.has(k0):
			out[k0] = []
		out[k0].append(i)
		var k1 := e_key[i] * VN + e_to[i]
		indeg[k1] = int(indeg.get(k1, 0)) + 1
	var used := PackedByteArray()
	used.resize(e_from.size())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	border_segs = 0
	for pass_i in 2:      # 先走有头有尾的线，再走闭合的圈
		for i0 in e_from.size():
			if used[i0] == 1 or (pass_i == 0 and indeg.has(e_key[i0] * VN + e_from[i0])):
				continue
			var key := e_key[i0]
			var pts: Array = []
			if pass_i == 0:
				pts.append(_bvert(e_from[i0], VW))
			var i := i0
			var cur := 0
			while true:
				used[i] = 1
				pts.append((_bvert(e_from[i], VW) + _bvert(e_to[i], VW)) * 0.5)      # 取每段中点：阶梯就成了斜线
				cur = e_to[i]
				var nxt := -1
				for j in out.get(key * VN + cur, []):
					if used[j] == 0:
						nxt = j
						break
				if nxt < 0:
					break
				i = nxt
			if cur == e_from[i0] and pts.size() > 2:
				if pass_i == 0:
					pts.remove_at(0)
				pts.append(pts[0])
			else:
				pts.append(_bvert(cur, VW))
			var sm: Array = [pts[0]]      # 再磨圆一遍
			for k in pts.size() - 1:
				sm.append(pts[k].lerp(pts[k + 1], 0.25))
				sm.append(pts[k].lerp(pts[k + 1], 0.75))
			sm.append(pts[pts.size() - 1])
			var hi_f: int = key / 1024
			var lo_f: int = key % 1024 - 1
			_border_ribbon(st, sm, Game.fcolor(fl[hi_f]), Game.fcolor(fl[lo_f]) if lo_f >= 0 else Color(0, 0, 0, 0))
	if border_node == null:
		border_node = MeshInstance3D.new()
		border_mat = ShaderMaterial.new()
		var sh := Shader.new()
		sh.code = """shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
uniform float w = 0.5;
void vertex() { VERTEX += NORMAL * w; }
void fragment() { ALBEDO = pow(COLOR.rgb, vec3(2.2)); ALPHA = COLOR.a; }
"""
		border_mat.shader = sh
		border_node.material_override = border_mat
		border_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		border_node.extra_cull_margin = 4.0
		add_child(border_node)
	border_node.mesh = st.commit() if border_segs > 0 else null


func _bvert(v: int, vw: int) -> Vector2:
	return Vector2(bx0 + (v % vw) * B_STEP, by0 + (v / vw) * B_STEP)


# 一条界线：左手一色、右手一色，各自由线心向外淡出；宽度由着色器按镜头远近撑开（法线里存的是往哪边撑）
func _border_ribbon(st: SurfaceTool, path: Array, col_l: Color, col_r: Color) -> void:
	var prev_p := Vector3.ZERO
	var prev_s := Vector3.ZERO
	for k in path.size():
		var ll: Vector2 = path[k]
		var p := pos3(ll.x, ll.y, maxf(0.0, height(ll.x, ll.y)) + 0.09)
		var nx: Vector2 = path[mini(k + 1, path.size() - 1)]
		var pv: Vector2 = path[maxi(k - 1, 0)]
		var d := pos3(nx.x, nx.y) - pos3(pv.x, pv.y)
		var side := Vector3(-d.z, 0, d.x).normalized()      # 右手
		if k > 0:
			border_segs += 1
			for sd in 2:
				var col := col_l if sd == 0 else col_r
				if col.a <= 0.0:
					continue
				var sg := -1.0 if sd == 0 else 1.0
				var c_in := Color(col.r, col.g, col.b, 0.95)
				var c_out := Color(col.r, col.g, col.b, 0.0)
				for v in [[prev_p, Vector3.ZERO, c_in], [prev_p, prev_s * sg, c_out], [p, Vector3.ZERO, c_in], [prev_p, prev_s * sg, c_out], [p, side * sg, c_out], [p, Vector3.ZERO, c_in]]:
					st.set_color(v[2])
					st.set_normal(v[1])
					st.add_vertex(v[0])
		prev_p = p
		prev_s = side


# ───────────── 队伍 ─────────────

func _figure(col: Color, kind: String, gname: String, mounted: bool, look: String, gear: Dictionary, flags: int, flag_col: Color, big: float, cart := false) -> Dictionary:
	var n := Node3D.new()
	add_child(n)
	var m = HS.new()
	n.add_child(m)
	m.gear = gear
	if kind == "player":
		m.face = Game.player.get("face", [])
	m.build(col, kind, "none" if kind == "civilian" else ("spear" if mounted else "dao"), gname, mounted, Color("#5a3a22"), look)
	m.scale = Vector3.ONE * FIG * big
	if cart:      # 商队：身后跟一辆货车
		_mi(n, HS.box(Vector3(0.5, 0.3, 0.8)), mat(Color("#7a5a36")), Vector3(0, 0.3, 0.9))
		_mi(n, HS.box(Vector3(0.46, 0.2, 0.7)), mat(Color("#d8c8a0")), Vector3(0, 0.55, 0.9), Vector3.ZERO, Vector3.ONE, false)
		for sx in [-1.0, 1.0]:
			_mi(n, HS.cyl(0.2, 0.2, 0.05, 10), mat(Color("#3a2a1a")), Vector3(sx * 0.28, 0.2, 0.9), Vector3(0, 0, PI / 2), Vector3.ONE, false)
	var top := (2.9 if mounted else 2.1) * FIG * big
	for i in flags:
		var fx := (i - (flags - 1) / 2.0) * 0.32 - 0.3
		_mi(n, HS.cyl(0.012, 0.016, top + 0.5, 5), mat(Color("#3a2a1a")), Vector3(fx, (top + 0.5) / 2, 0.25), Vector3.ZERO, Vector3.ONE, false)
		_mi(n, HS.box(Vector3(0.34, 0.2, 0.01)), _flat(flag_col), Vector3(fx + 0.18, top + 0.36, 0.25), Vector3.ZERO, Vector3.ONE, false)
	var boat := Node3D.new()      # 渡海时脚下是一条船
	n.add_child(boat)
	_mi(boat, HS.box(Vector3(0.5, 0.14, 1.2)), mat(Color("#6b4a2b")), Vector3(0, 0.04, 0))
	_mi(boat, HS.cyl(0.015, 0.02, 1.1, 5), mat(Color("#3a2a1a")), Vector3(0, 0.6, -0.1))
	_mi(boat, HS.box(Vector3(0.7, 0.6, 0.01)), mat(Color("#e8dcc0")), Vector3(0, 0.75, -0.12))
	boat.visible = false
	var tm := TorusMesh.new()
	tm.inner_radius = 0.5 * big
	tm.outer_radius = 0.6 * big
	tm.rings = 24
	tm.ring_segments = 4
	var ring := _mi(n, tm, _flat(Color("#e02a1e")), Vector3(0, 0.07, 0), Vector3.ZERO, Vector3.ONE, false)
	ring.visible = false
	var lb := _label(n, "", 26, Color.WHITE, top + 0.85, 70.0)
	return {"n": n, "m": m, "label": lb, "ring": ring, "boat": boat, "ll": Vector2.ZERO, "men": -1, "yaw": 0.0, "top": top, "mounted": mounted}


func _place(d: Dictionary, ll: Vector2, delta: float, moving_hint := -1) -> void:
	var h := height(ll.x, ll.y)
	var at := pos3(ll.x, ll.y, maxf(0.0, h))
	var n: Node3D = d.n
	var moved: Vector2 = ll - d.ll
	var moving := moved.length() > 0.0005 if moving_hint < 0 else moving_hint == 1
	if moved.length() > 0.0005 and d.ll != Vector2.ZERO:
		d.yaw = atan2(-moved.x, moved.y * LAT_K)      # 模型朝 -Z，往北走是 -Z
	if d.ll == Vector2.ZERO or n.position.distance_to(at) > 6.0:
		n.position = at
	else:
		n.position = n.position.lerp(at, minf(1.0, delta * 12.0))
	d.ll = ll
	n.rotation.y = lerp_angle(n.rotation.y, d.yaw, minf(1.0, delta * 8.0))
	var at_sea := h < -0.02
	d.boat.visible = at_sea
	d.m.position.y = 0.12 if at_sea else 0.0
	d.m.animate(delta, (6.0 if d.mounted else 3.4) if (moving and not at_sea) else 0.0, "", 0.0, 0.0, false)


func _sync_parties(delta: float) -> void:
	var started: bool = Game.player.started
	var ppos: Vector2 = World.player_pos()
	var seen := {}
	if started:
		for p in World.parties:
			var ll := Vector2(float(p.lon), float(p.lat))
			if ll.distance_to(ppos) > (10.0 if p.kind == "army" or p.kind == "convoy" else 7.0):
				continue
			var id := int(p.id)
			seen[id] = true
			if not party_nodes.has(id):
				var bandit: bool = p.kind == "bandit"
				var army: bool = p.kind == "army" or (p.kind == "convoy" and int(p.men) >= 100)
				var caravan: bool = p.kind == "caravan"
				var f := str(p.f)
				var look := ("%s:%s" % [Game.culture_at(ll.x, ll.y), Game.scenario]) if bandit else Game.look_of(f, str(p.home))
				var col := Color("#4a3a2a") if bandit else Game.fcolor(f)
				var lead := str(p.gens[0]) if not p.gens.is_empty() else ""
				party_nodes[id] = _figure(col, "bandit" if bandit else ("civilian" if caravan else ("general" if lead != "" else "soldier")), lead, bool(p.mounted) or army,
					look, {}, 3 if army else 1, Color("#2a2420") if bandit else (Color("#e8c060") if caravan else col), 1.25 if army else 1.0, caravan)
			var d: Dictionary = party_nodes[id]
			_place(d, ll, delta)
			var hostile: bool = World.hostile(p)
			d.ring.visible = hostile
			var stx: String = World.speed_text(World.party_speed(p))
			if d.men != int(p.men) or d.get("spd", "") != stx:
				d.men = int(p.men)
				d["spd"] = stx
				d.label.text = Lang.fix(Lang.t("%s %d　速 %s") % [World.label(p), int(p.men), stx])
				d.label.modulate = Color("#ff9a8a") if hostile else Color("#f4ecd8")
	for id in party_nodes.keys():
		if not seen.has(id):
			party_nodes[id].n.queue_free()
			party_nodes.erase(id)
	# 你自己
	var show_me: bool = started and not Game.player.get("in_city", false)
	if started:
		var eq: Dictionary = Game.player.eq
		var sig := "%s|%s|%s|%s|%s|%s|%s" % [eq.get("head", ""), eq.get("armor", ""), eq.get("boots", ""), eq.get("horse", ""), Game.has_army(), Game.player.f, hash(Game.player.get("face", []))]
		if sig != me_sig or me.is_empty():
			me_sig = sig
			if not me.is_empty():
				me.n.queue_free()
			var mounted: bool = str(eq.get("horse", "")) != ""
			var pf := str(Game.player.f)
			me = _figure(Game.fcolor(pf) if pf != "" else Color("#8a8a8a"), "player", str(Game.player.name), mounted,
				Game.look_of(pf, str(Game.player.city)) if pf != "" else "han:" + Game.scenario, Game.player_gear(), 3 if Game.has_army() else 1, Color("#ffd24a"), 1.15)
			me.label.modulate = Color("#ffe08a")
			me.ll = Vector2.ZERO
		me.n.visible = show_me
		if show_me:
			_place(me, ppos, delta, 1 if marching else 0)
			var mst: String = World.speed_text(World.player_speed())
			if me.men != Game.party_men() or me.get("spd", "") != mst:
				me.men = Game.party_men()
				me["spd"] = mst
				me.label.text = Lang.fix(Lang.t("%s %d　速 %s") % [str(Game.player.name), Game.party_men(), mst])
	elif not me.is_empty():
		me.n.visible = false
	var in_c: bool = started and Game.player.get("in_city", false) and city_nodes.has(str(Game.player.city))
	you_mark.visible = in_c
	if in_c:
		you_mark.position = city_nodes[str(Game.player.city)].n.position
		you_mark.scale = Vector3.ONE * (float(city_nodes[str(Game.player.city)].w) * 0.75)


func _process(delta: float) -> void:
	clock += delta
	_update_cam()
	_need_chunks()
	_sync_parties(delta)
	var k := 1.0 + 0.08 * sin(clock * 4.0)
	for r in rings:
		if r.get_meta("pulse", false):
			r.scale = Vector3(k, 1.0, k)
	you_mark.rotation.y = clock * 0.8
	_hover()


# 光标停在城池、村落上：亮出名字和所属势力
func _hover() -> void:
	var vp := get_viewport()
	var at := vp.get_mouse_position()
	var spot: Array = ["", ""]
	if not dragging and visible and not block_tip and vp.gui_get_hovered_control() == null and vp.get_visible_rect().has_point(at):
		spot = spot_at(_ray_ll(at))
	if spot[0] == "":
		if tip != null:
			tip.visible = false
		tip_key = ""
		return
	if tip == null:
		var layer := CanvasLayer.new()
		layer.layer = 0
		add_child(layer)
		tip = PanelContainer.new()
		tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.09, 0.07, 0.05, 0.9)
		sb.border_color = Color("#8a7448")
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(4)
		sb.set_content_margin_all(8)
		tip.add_theme_stylebox_override("panel", sb)
		var hb := HBoxContainer.new()
		hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_theme_constant_override("separation", 8)
		tip.add_child(hb)
		tip_sw = ColorRect.new()
		tip_sw.custom_minimum_size = Vector2(8, 0)
		tip_sw.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hb.add_child(tip_sw)
		tip_lb = Label.new()
		tip_lb.add_theme_font_override("font", kai)
		tip_lb.add_theme_font_size_override("font_size", 20)
		tip_lb.add_theme_color_override("font_color", Color("#f4ead0"))
		hb.add_child(tip_lb)
		layer.add_child(tip)
	var f: String = str(Game.cities[spot[1]].f) if spot[0] == "city" else Game.village_f(str(spot[1]))
	var key: String = str(spot[1]) + "|" + f + "|" + str(Game.player.f) + "|" + str(Game.mstamp())
	if key != tip_key:
		tip_key = key
		var head: String = Lang.fix(str(spot[1]))
		if spot[0] == "village":
			head += Lang.t("（%s 辖村）") % Lang.fix(str(Game.villages[spot[1]].city))
		var rel := ""
		if Game.player.started and f != "":
			if f == str(Game.player.f):
				rel = Lang.t("　本方")
			elif Game.allied(f):
				rel = Lang.t("　同盟")
			elif Game.hostile(f):
				rel = Lang.t("　敌对")
		tip_lb.text = head + "\n" + Lang.fix(Game.fname(f)) + rel
		if spot[0] == "village":
			tip_lb.text += "\n" + Lang.fix(Lang.t("领主 %s　繁荣 %d（%s）") % [Game.owner_name(str(spot[1])), Game.pros(str(spot[1])), Game.pros_name(Game.pros(str(spot[1])))])
		else:
			var ws: Array = Game.wars_of(f).map(func(x): return Game.fname(x))
			if not ws.is_empty():
				tip_lb.text += "\n" + Lang.fix(Lang.t("交战：%s") % "、".join(ws.slice(0, 4)))
		tip_sw.color = Game.fcolor(f)
		tip.reset_size()
	tip.visible = true
	var sz := tip.size
	var lim := vp.get_visible_rect().size
	var q := at + Vector2(18, 20)
	if q.x + sz.x > lim.x - 4:
		q.x = at.x - sz.x - 12
	if q.y + sz.y > lim.y - 4:
		q.y = at.y - sz.y - 12
	tip.position = q


# 这处经纬度上是哪座城、哪个村：[种类, 名字]，都不是则两项皆空
func spot_at(ll: Vector2) -> Array:
	var best := ""
	var best_d := 0.55 + dist * 0.006
	for c in Game.cities:
		var d := Vector2((float(Game.cities[c].lon) - ll.x), (float(Game.cities[c].lat) - ll.y) * LAT_K).length()
		if d < best_d:
			best_d = d
			best = c
	var bv := ""
	var bvd := minf(best_d, 0.4 + dist * 0.006)
	for v in Game.villages:
		var d2 := Vector2((float(Game.villages[v].lon) - ll.x), (float(Game.villages[v].lat) - ll.y) * LAT_K).length()
		if d2 < bvd:
			bvd = d2
			bv = v
	if bv != "":
		return ["village", bv]
	if best != "":
		return ["city", best]
	return ["", ""]


# ───────────── 鼠标 ─────────────

func _ray_ll(at: Vector2) -> Vector2:
	var o := cam.project_ray_origin(at)
	var d := cam.project_ray_normal(at)
	if absf(d.y) < 0.001:
		return focus
	var t := (0.15 - o.y) / d.y
	return ll_of(o + d * t)


func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton:
		if e.pressed and (e.button_index == MOUSE_BUTTON_WHEEL_UP or e.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			zoom_by(1.1 if e.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1)
		elif e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed:
				dragging = true
				drag_moved = 0.0
			else:
				dragging = false
				if drag_moved < 6.0:
					_pick(e.position)
	elif e is InputEventMouseMotion and dragging:
		drag_moved += e.relative.length()
		var per_px := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5) / get_viewport().get_visible_rect().size.y
		focus.x -= e.relative.x * per_px / K
		focus.y += e.relative.y * per_px / (K * LAT_K * sin(PITCH))
	elif e is InputEventMagnifyGesture:
		zoom_by(e.factor)
	elif e is InputEventPanGesture:
		focus.x += e.delta.x * dist * 0.004
		focus.y -= e.delta.y * dist * 0.004


func _pick(at: Vector2) -> void:
	var ll := _ray_ll(at)
	var reach := 0.4 + dist * 0.006
	# 先看点没点在哪支队伍上，再看村子、城，都不是就是点在地上
	if Game.player.started:
		var bp := -1
		var bd := reach
		for p in World.parties:
			var d0 := Vector2((float(p.lon) - ll.x), (float(p.lat) - ll.y) * LAT_K).length()
			if d0 < bd and party_nodes.has(int(p.id)) and p.kind != "escort":
				bd = d0
				bp = int(p.id)
		if bp >= 0:
			party_clicked.emit(bp)
			return
	var spot := spot_at(ll)
	if spot[0] == "village":
		village_clicked.emit(spot[1])
	elif spot[0] == "city":
		city_clicked.emit(spot[1])
	else:
		ground_clicked.emit(ll)


# 行军的去处：地上插一面小旗
var dest_mark: Node3D = null

func set_dest(ll) -> void:
	if ll == null:
		if dest_mark != null:
			dest_mark.visible = false
		return
	if dest_mark == null:
		dest_mark = Node3D.new()
		add_child(dest_mark)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color("#ffd24a")
		_mi(dest_mark, HS.cyl(0.02, 0.02, 0.7, 6), m, Vector3(0, 0.35, 0), Vector3.ZERO, Vector3.ONE, false)
		_mi(dest_mark, HS.box(Vector3(0.3, 0.18, 0.02)), m, Vector3(0.16, 0.6, 0), Vector3.ZERO, Vector3.ONE, false)
		_mi(dest_mark, HS.cyl(0.22, 0.22, 0.02, 14), m, Vector3(0, 0.02, 0), Vector3.ZERO, Vector3.ONE, false)
	dest_mark.visible = true
	dest_mark.position = ground(ll.x, ll.y)