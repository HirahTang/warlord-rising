extends Node
# 物品图：每件物品搭一个精细些的三维模型，打光后渲染成一张图（兵器、盾另行建模；盔、甲、靴直接用人物穿戴的模型，
# 所见即所穿；坐骑用战马模型）。一帧只渲染一件，渲染好的存在 user://icons_v*/ 下，下次直接读。

signal icon_ready(id)

const HS = preload("res://scripts/Humanoid.gd")
const VER := "v6"
const SIZE := 192

var tex := {}               # id -> Texture2D
var queue: Array = []
var vp: SubViewport
var cam: Camera3D
var stage: Node3D
var cur := ""
var wait := 0
var enabled := true


func _ready() -> void:
	enabled = DisplayServer.get_name() != "headless"
	if not enabled:
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://icons_" + VER))
	vp = SubViewport.new()
	vp.size = Vector2i(SIZE, SIZE)
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#d8dce8")
	env.ambient_light_energy = 0.85
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	for spec in [[Vector3(-38, 35, 0), 1.5, Color("#fff2dc")], [Vector3(-15, -140, 0), 0.9, Color("#a8c8ff")], [Vector3(40, 60, 0), 0.35, Color("#ffd8b0")]]:
		var l := DirectionalLight3D.new()
		l.rotation_degrees = spec[0]
		l.light_energy = spec[1]
		l.light_color = spec[2]
		vp.add_child(l)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	vp.add_child(cam)
	stage = Node3D.new()
	vp.add_child(stage)
	var all: Array = DB.ITEMS.keys()
	for g in DB.GOODS:
		all.append("g_" + str(g))
	for id in all:
		var path := "user://icons_%s/%s.png" % [VER, id]
		if FileAccess.file_exists(path):
			var img := Image.load_from_file(path)
			if img != null:
				tex[id] = ImageTexture.create_from_image(img)
				continue
		queue.append(id)


func has(id: String) -> bool:
	return tex.has(id)


func get_icon(id: String) -> Texture2D:
	return tex.get(id, null)


func _process(_d: float) -> void:
	if not enabled:
		return
	if cur != "":
		wait -= 1
		for c in stage.get_children():
			if c.has_method("animate"):
				c.animate(0.016, 0.0, "", 0.0, 0.0, false)
		if wait == 1:
			vp.render_target_update_mode = SubViewport.UPDATE_ONCE
		elif wait <= 0:
			var img := vp.get_texture().get_image()
			img.save_png("user://icons_%s/%s.png" % [VER, cur])
			tex[cur] = ImageTexture.create_from_image(img)
			var done := cur
			cur = ""
			for c in stage.get_children():
				c.queue_free()
			icon_ready.emit(done)
		return
	if queue.is_empty():
		return
	cur = queue.pop_front()
	_build(cur)
	wait = 4


# ───────────── 建模的小工具 ─────────────

static func metal(c: Color, m := 0.85, rough := 0.3) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.metallic = m
	mt.roughness = rough
	mt.metallic_specular = 0.7
	return mt


static func plain(c: Color, rough := 0.85) -> StandardMaterial3D:
	var mt := StandardMaterial3D.new()
	mt.albedo_color = c
	mt.roughness = rough
	return mt


# 把一个平面轮廓（x 宽、y 长）拉出厚度，成一块有棱有角的钢片
static func extrude(pts: PackedVector2Array, depth: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tri := Geometry2D.triangulate_polygon(pts)
	var h := depth / 2.0
	for k in range(0, tri.size(), 3):
		for o in [0, 1, 2]:
			st.set_normal(Vector3(0, 0, 1))
			st.add_vertex(Vector3(pts[tri[k + o]].x, pts[tri[k + o]].y, h))
		for o in [2, 1, 0]:
			st.set_normal(Vector3(0, 0, -1))
			st.add_vertex(Vector3(pts[tri[k + o]].x, pts[tri[k + o]].y, -h))
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		var n := Vector3(b.y - a.y, a.x - b.x, 0).normalized()
		for v in [Vector3(a.x, a.y, h), Vector3(b.x, b.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, h), Vector3(b.x, b.y, -h), Vector3(a.x, a.y, -h)]:
			st.set_normal(n)
			st.add_vertex(v)
	return st.commit()


func _mi(parent: Node3D, mesh: Mesh, m: Material, pos := Vector3.ZERO, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi


# 一片刃：轮廓 + 中间一道略厚的脊 + 刃口一线亮边
func _blade(parent: Node3D, outline: Array, steel: Color, ridge := 0.45) -> void:
	var pts := PackedVector2Array(outline)
	_mi(parent, extrude(pts, 0.012), metal(steel))
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= pts.size()
	var inner := PackedVector2Array()
	for p in pts:
		inner.append(c + (p - c) * Vector2(ridge, 0.93))
	_mi(parent, extrude(inner, 0.026), metal(steel.darkened(0.12), 0.9, 0.22))


func _grip(parent: Node3D, y0: float, y1: float, r: float, wrap: Color, rings := 5) -> void:
	_mi(parent, HS.cyl(r, r, y1 - y0, 14), plain(wrap), Vector3(0, (y0 + y1) / 2, 0))
	for k in rings:
		var tm := TorusMesh.new()
		tm.inner_radius = r * 0.85
		tm.outer_radius = r * 1.3
		tm.rings = 14
		tm.ring_segments = 6
		_mi(parent, tm, plain(wrap.darkened(0.35)), Vector3(0, lerpf(y0, y1, (k + 0.5) / rings), 0))


func _tassel(parent: Node3D, at: Vector3, r: float) -> void:
	_mi(parent, HS.cyl(r * 0.25, r, r * 2.6, 12), plain(Color("#c22a22"), 0.9), at + Vector3(0, -r * 1.2, 0))
	_mi(parent, HS.ball(r * 0.45), metal(Color("#d9b04a")), at)


func _frame(center: Vector3, size: float, dir := Vector3(0.25, 0.1, 1.0)) -> void:
	cam.size = size
	cam.look_at_from_position(center + dir.normalized() * 6.0, center)


# ───────────── 各类物品 ─────────────

func _build(id: String) -> void:
	if id.begins_with("g_"):
		var gr := Node3D.new()
		stage.add_child(gr)
		_goods(gr, id.substr(2))
		return
	var it: Dictionary = DB.ITEMS[id]
	var t := int(it.t)
	var steel: Color = [Color("#b9bcc2"), Color("#d2d6dc"), Color("#e2e6ee"), Color("#f0f2f8")][t]
	var gold := Color("#d9b04a")
	var root := Node3D.new()
	stage.add_child(root)
	match str(it.slot):
		"weapon":
			match str(it.w):
				"dao":
					_sword(root, id, t, steel)
				"spear":
					_spear(root, id, t, steel)
				"glaive":
					_glaive(root, id, t, steel)
				"ji":
					_ji(root, id, t, steel)
				_:
					_bow(root, id, t)
		"arrows":
			_arrows(root, id, t, steel)
		"shield":
			_shield(root, id, t, steel)
		"horse":
			root.queue_free()
			var hm = HS.new()
			stage.add_child(hm)
			hm.build_horse_only(Color("#8a2a1e") if t >= 2 else Color("#5a4a3a"), Color(str(it.get("col", "#6b4a2b"))))
			hm.rotation.y = -0.9
			_frame(Vector3(0.0, 1.05, -0.15), 2.3, Vector3(0.0, 0.12, -1.0))
		_:      # 盔、甲、靴：让人物穿上再拍
			root.queue_free()
			var m = HS.new()
			stage.add_child(m)
			var gear := {"helm_g": "none", "chest": "none", "sh": "none", "shin": "cloth"}
			var slot := str(it.slot)
			var cloth_col := Color("#7a6a58")
			if slot == "head":
				gear["helm_g"] = str(it.get("look", "han"))
			elif slot == "armor":
				gear.merge(Game.armor_look(id), true)
			else:
				gear["shin"] = "iron" if int(it.arm) >= 20 else ("leather" if int(it.arm) >= 8 else "cloth")
			if it.has("tint"):
				gear["tint"] = str(it.tint)
			m.gear = gear
			m.face = HS.random_face(hash(id))
			m.build(cloth_col, "player", "none", "", false, Color.BROWN, "han:sanguo")
			m.cape_off()
			m.rotation.y = 0.55
			if slot == "head":
				_frame(Vector3(0, 1.74, 0), 0.52, Vector3(0.0, 0.05, -1.0))
			elif slot == "armor":
				_frame(Vector3(0, 1.22, 0), 0.92, Vector3(0.0, 0.08, -1.0))
			else:
				m.rotation.y = 0.75
				_frame(Vector3(0, 0.3, 0), 0.72, Vector3(0.0, 0.2, -1.0))
			return
	if root.has_meta("flat"):
		root.rotation = Vector3(-0.12, 0.45, 0.0)
		_frame(Vector3(0, 0, 0), _span, Vector3(0.0, 0.0, 1.0))
	elif str(it.slot) != "horse":
		if str(it.slot) == "weapon" and str(it.w) != "bow":
			root.scale = Vector3(1.8, 1.0, 1.8)      # 图上把兵器画得粗壮些，小格子里才看得清
		root.rotation = Vector3(0, 0.35, -PI / 4)      # 斜放，刃尖朝右上
		_frame(Vector3(0, 0, 0), _span, Vector3(0.0, 0.0, 1.0))


var _span := 1.2


func _sword(root: Node3D, id: String, t: int, steel: Color) -> void:
	_span = 1.12
	var jian: bool = ["qinggang", "yitian", "shuanggu"].has(id)      # 剑：双刃、有脊
	var twin: bool = id == "shuanggu"
	for k in (2 if twin else 1):
		var n := Node3D.new()
		root.add_child(n)
		if twin:
			n.rotation.z = 0.32 if k == 0 else -0.32
			n.position.x = -0.1 if k == 0 else 0.1
		n.position.y -= 0.5
		var wide := 0.044 if id == "guding" else 0.036
		if jian:
			_blade(n, [Vector2(-wide, 0.22), Vector2(wide, 0.22), Vector2(wide * 0.8, 0.9), Vector2(0, 1.04), Vector2(-wide * 0.8, 0.9)], steel, 0.3)
		else:      # 环首刀：直身单刃，刀尖斜收
			_blade(n, [Vector2(-wide, 0.22), Vector2(wide, 0.22), Vector2(wide * 1.05, 0.86), Vector2(wide * 0.2, 1.03), Vector2(-wide, 0.98)], steel, 0.5)
		var trim := Color("#d9b04a") if t >= 2 else Color("#4a4a52")
		_mi(n, HS.box(Vector3(0.11 if jian else 0.085, 0.022, 0.03)), metal(trim), Vector3(0, 0.21, 0))
		_grip(n, 0.03, 0.2, 0.014, Color("#6a2a22") if t >= 2 else Color("#4a3322"))
		if jian:
			_mi(n, HS.ball(0.022), metal(trim), Vector3(0, 0.02, 0))
			_tassel(n, Vector3(0, 0.0, 0), 0.016)
		else:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.018
			tm.outer_radius = 0.03
			tm.rings = 18
			tm.ring_segments = 8
			_mi(n, tm, metal(trim), Vector3(0, 0.0, 0), Vector3(PI / 2, 0, 0))
		if id == "qixing":      # 七星
			for s in 7:
				_mi(n, HS.ball(0.006), metal(Color("#ffd24a")), Vector3(0.004, 0.32 + s * 0.085, 0.014))


func _shaft(n: Node3D, y0: float, y1: float, col: Color) -> void:
	_mi(n, HS.cyl(0.015, 0.016, y1 - y0, 14), plain(col, 0.6), Vector3(0, (y0 + y1) / 2, 0))
	_mi(n, HS.cyl(0.0, 0.017, 0.07, 12), metal(Color("#4a4a52")), Vector3(0, y0 - 0.035, 0), Vector3(PI, 0, 0))      # 镦


func _spear(root: Node3D, id: String, t: int, steel: Color) -> void:
	_span = 1.02
	var n := Node3D.new()
	root.add_child(n)
	n.position.y = -0.5
	_shaft(n, 0.0, 0.56, Color("#cfd3da") if id == "liangyin" else Color("#6b4a2b"))
	var y := 0.56
	if id == "shemao":      # 蛇矛：刃身三折
		_blade(n, [Vector2(-0.016, y), Vector2(0.016, y), Vector2(0.034, y + 0.09), Vector2(0.006, y + 0.17), Vector2(0.03, y + 0.25), Vector2(0.004, y + 0.33), Vector2(0.012, y + 0.4), Vector2(0, y + 0.47),
			Vector2(-0.02, y + 0.38), Vector2(-0.034, y + 0.3), Vector2(-0.008, y + 0.22), Vector2(-0.032, y + 0.14), Vector2(-0.006, y + 0.07)], steel, 0.3)
	else:
		var w := 0.03 + 0.004 * t
		_blade(n, [Vector2(-0.012, y), Vector2(0.012, y), Vector2(w, y + 0.11), Vector2(0, y + 0.36), Vector2(-w, y + 0.11)], steel, 0.3)
	_mi(n, HS.cyl(0.02, 0.017, 0.05, 14), metal(Color("#d9b04a") if t >= 2 else Color("#4a4a52")), Vector3(0, y - 0.01, 0))
	if id == "hutou":
		_mi(n, HS.ball(0.032), metal(Color("#d9b04a")), Vector3(0, y - 0.045, 0))
	_tassel(n, Vector3(0, y - 0.05, 0), 0.03)


func _glaive(root: Node3D, id: String, t: int, steel: Color) -> void:
	_span = 1.08
	var n := Node3D.new()
	root.add_child(n)
	n.position.y = -0.52
	_shaft(n, 0.0, 0.5, Color("#5a3a22"))
	var y := 0.5
	if id == "sanjian":      # 三尖两刃
		_blade(n, [Vector2(-0.02, y), Vector2(0.02, y), Vector2(0.055, y + 0.3), Vector2(0.075, y + 0.44), Vector2(0.03, y + 0.4), Vector2(0, y + 0.5), Vector2(-0.03, y + 0.4), Vector2(-0.075, y + 0.44), Vector2(-0.055, y + 0.3)], steel, 0.35)
	else:      # 偃月：刃阔而弯，背上一个回钩
		var w := 0.07 if id == "pu_dao" else 0.085
		_blade(n, [Vector2(-0.018, y), Vector2(0.02, y), Vector2(w, y + 0.12), Vector2(w * 1.15, y + 0.3), Vector2(w * 0.7, y + 0.46), Vector2(-0.01, y + 0.56),
			Vector2(-0.03, y + 0.42), Vector2(-0.075, y + 0.4), Vector2(-0.035, y + 0.33), Vector2(-0.03, y + 0.12)], steel.lerp(Color("#7fc89a"), 0.22) if id == "qinglong" else steel, 0.5)
	_mi(n, HS.cyl(0.03, 0.02, 0.06, 14), metal(Color("#d9b04a") if t >= 1 else Color("#4a4a52")), Vector3(0, y - 0.01, 0))
	if id == "qinglong":      # 龙吞口
		_mi(n, HS.ball(0.036), metal(Color("#d9b04a")), Vector3(0.005, y + 0.02, 0), Vector3.ZERO, Vector3(1, 1.3, 1))
	_tassel(n, Vector3(0, y - 0.05, 0), 0.028)


func _crescent(n: Node3D, y: float, side: float, steel: Color) -> void:
	var outer: Array = []
	var inner: Array = []
	for k in 9:
		var a := -1.15 + k * 2.3 / 8.0
		outer.append(Vector2(side * (0.045 + cos(a) * 0.075), y + 0.14 + sin(a) * 0.15))
		inner.append(Vector2(side * (0.07 + cos(a) * 0.035), y + 0.14 + sin(a) * 0.11))
	inner.reverse()
	var pts: Array = outer + inner
	if side < 0:
		pts.reverse()
	_mi(n, extrude(PackedVector2Array(pts), 0.012), metal(steel))
	for dy in [0.07, 0.21]:
		_mi(n, HS.box(Vector3(0.075, 0.014, 0.012)), metal(steel.darkened(0.15)), Vector3(side * 0.05, y + dy, 0))


func _ji(root: Node3D, id: String, t: int, steel: Color) -> void:
	_span = 1.08
	var twin: bool = id == "shuangji"
	for k in (2 if twin else 1):
		var n := Node3D.new()
		root.add_child(n)
		n.position.y = -0.5 if not twin else -0.42
		if twin:
			n.rotation.z = 0.3 if k == 0 else -0.3
			n.position.x = -0.12 if k == 0 else 0.12
		var top := 0.52 if not twin else 0.4
		_shaft(n, 0.0, top, Color("#5a3a22") if id != "fangtian" else Color("#8a2a1e"))
		_blade(n, [Vector2(-0.012, top), Vector2(0.012, top), Vector2(0.026, top + 0.1), Vector2(0, top + 0.4), Vector2(-0.026, top + 0.1)], steel, 0.3)
		_crescent(n, top + 0.02, 1.0, steel)
		if id == "fangtian":      # 方天画戟：两面月牙
			_crescent(n, top + 0.02, -1.0, steel)
		_mi(n, HS.cyl(0.022, 0.018, 0.05, 14), metal(Color("#d9b04a") if t >= 2 else Color("#4a4a52")), Vector3(0, top - 0.01, 0))
		_tassel(n, Vector3(0, top - 0.05, 0), 0.026)


func _bow(root: Node3D, id: String, t: int) -> void:
	_span = 1.3
	var n := Node3D.new()
	root.add_child(n)
	n.rotation.z = PI / 4 + 0.5
	var wood: Color = [Color("#7a5a36"), Color("#8a5a2a"), Color("#5a2a1e"), Color("#3a2420")][t]
	var outer: Array = []
	var inner: Array = []
	for k in 21:
		var u := k / 20.0 * 2.0 - 1.0      # -1…1 沿弓身
		var y := u * 0.56
		var bend := (1.0 - u * u) * 0.2 - absf(u) * absf(u) * absf(u) * 0.07      # 反曲：梢头回翘
		var th := 0.02 + 0.014 * (1.0 - absf(u))
		outer.append(Vector2(bend + th, y))
		inner.append(Vector2(bend - th, y))
	inner.reverse()
	_mi(n, extrude(PackedVector2Array(outer + inner), 0.03), plain(wood, 0.5))
	_mi(n, HS.cyl(0.003, 0.003, 1.12, 6), plain(Color("#f0e8d8")), Vector3(-0.07, 0, 0))
	_mi(n, HS.cyl(0.03, 0.03, 0.16, 12), plain(Color("#3a2a1e")), Vector3(0.2, 0, 0))
	if t >= 2:
		for sy in [-1.0, 1.0]:
			_mi(n, HS.ball(0.022), metal(Color("#d9b04a")), Vector3(-0.07, sy * 0.56, 0))
			_mi(n, HS.cyl(0.034, 0.034, 0.02, 12), metal(Color("#d9b04a")), Vector3(0.2, sy * 0.09, 0))


func _arrows(root: Node3D, _id: String, t: int, steel: Color) -> void:
	_span = 1.05
	var n := Node3D.new()
	root.add_child(n)
	n.position.y = -0.36
	_mi(n, HS.cyl(0.075, 0.06, 0.55, 16), plain(Color("#5a3e26")), Vector3(0, 0.27, 0))
	for y in [0.08, 0.46]:
		_mi(n, HS.cyl(0.08, 0.08, 0.03, 16), metal(Color("#d9b04a") if t >= 1 else Color("#3a3a40")), Vector3(0, y, 0))
	for k in 6:
		var a := TAU * k / 6.0
		var p := Vector3(cos(a) * 0.035, 0.0, sin(a) * 0.035)
		_mi(n, HS.cyl(0.005, 0.005, 0.5, 6), plain(Color("#c8a878")), p + Vector3(0, 0.62, 0))
		for f in 3:
			_mi(n, HS.box(Vector3(0.002, 0.12, 0.03)), plain([Color("#f0e8d8"), Color("#8a5a2a"), Color("#c22a22")][t]), p + Vector3(0, 0.8, 0), Vector3(0, f * TAU / 3.0, 0))
	for k in 2:      # 抽出两支，看得见箭镞
		var m := Node3D.new()
		n.add_child(m)
		m.position = Vector3(0.2 + k * 0.1, 0.15, 0.0)
		m.rotation.z = -0.25 - k * 0.1
		_mi(m, HS.cyl(0.005, 0.005, 0.62, 6), plain(Color("#c8a878")), Vector3(0, 0.31, 0))
		_blade(m, [Vector2(-0.004, 0.62), Vector2(0.004, 0.62), Vector2(0.016 if t < 2 else 0.008, 0.66), Vector2(0, 0.75), Vector2(-0.016 if t < 2 else -0.008, 0.66)], steel, 0.3)
		for f in 3:
			_mi(m, HS.box(Vector3(0.002, 0.11, 0.028)), plain([Color("#f0e8d8"), Color("#8a5a2a"), Color("#c22a22")][t]), Vector3(0, 0.07, 0), Vector3(0, f * TAU / 3.0, 0))


func _shield(root: Node3D, id: String, t: int, steel: Color) -> void:
	_span = 1.0
	var n := Node3D.new()
	root.add_child(n)
	root.set_meta("flat", true)
	var face: Color = {"wood_shield": Color("#8a623a"), "rattan_shield": Color("#b8924a"), "iron_shield": Color("#6a6e78"), "tiger_shield": Color("#b8442e")}.get(id, Color("#8a623a"))
	_mi(n, HS.cyl(0.4, 0.4, 0.04, 40), plain(face, 0.7) if id != "iron_shield" else metal(face, 0.8, 0.4), Vector3.ZERO, Vector3(PI / 2, 0, 0))
	var rim := TorusMesh.new()
	rim.inner_radius = 0.385
	rim.outer_radius = 0.42
	rim.rings = 40
	rim.ring_segments = 8
	_mi(n, rim, metal(Color("#d9b04a") if t >= 3 else Color("#3a3a40")), Vector3.ZERO, Vector3(PI / 2, 0, 0))
	if id == "rattan_shield":      # 藤牌：一圈圈藤条
		for k in 6:
			var tm := TorusMesh.new()
			tm.inner_radius = 0.05 + k * 0.058
			tm.outer_radius = tm.inner_radius + 0.028
			tm.rings = 36
			tm.ring_segments = 6
			_mi(n, tm, plain(face.darkened(0.08 + 0.05 * (k % 2))), Vector3(0, 0, 0.012), Vector3(PI / 2, 0, 0))
	elif id == "wood_shield":      # 木板拼的，两道铁箍
		for k in 5:
			_mi(n, HS.box(Vector3(0.006, 0.76 - absf(k - 2) * 0.12, 0.005)), plain(face.darkened(0.3)), Vector3(-0.3 + k * 0.15, 0, 0.022))
		for y in [-0.2, 0.2]:
			_mi(n, HS.box(Vector3(0.66, 0.035, 0.008)), metal(Color("#3a3a40")), Vector3(0, y, 0.024))
	elif id == "tiger_shield":     # 虎头：金眉、金睛、王字
		for sx in [-1.0, 1.0]:
			_mi(n, HS.ball(0.05), metal(Color("#ffd24a")), Vector3(sx * 0.13, 0.1, 0.03), Vector3.ZERO, Vector3(1, 0.7, 0.4))
			_mi(n, HS.ball(0.02), plain(Color("#1a1410")), Vector3(sx * 0.13, 0.1, 0.05))
			_mi(n, HS.box(Vector3(0.16, 0.03, 0.01)), plain(Color("#1a1410")), Vector3(sx * 0.14, 0.2, 0.024), Vector3(0, 0, sx * 0.4))
			for k in 3:
				_mi(n, HS.box(Vector3(0.12, 0.022, 0.01)), plain(Color("#1a1410")), Vector3(sx * 0.27, -0.02 - k * 0.07, 0.024), Vector3(0, 0, -sx * 0.5))
		for y in [0.27, 0.32]:
			_mi(n, HS.box(Vector3(0.1, 0.018, 0.01)), plain(Color("#1a1410")), Vector3(0, y, 0.024))
		_mi(n, HS.box(Vector3(0.018, 0.09, 0.01)), plain(Color("#1a1410")), Vector3(0, 0.3, 0.024))
		_mi(n, HS.ball(0.05), metal(Color("#d9b04a")), Vector3(0, -0.1, 0.03), Vector3.ZERO, Vector3(1.2, 0.8, 0.6))
	else:
		for k in 8:
			var a := TAU * k / 8.0
			_mi(n, HS.ball(0.02), metal(steel), Vector3(cos(a) * 0.3, sin(a) * 0.3, 0.024))
	_mi(n, HS.ball(0.085), metal(steel), Vector3(0, 0, 0.03), Vector3.ZERO, Vector3(1, 1, 0.6))


# ───────────── 货物 ─────────────

func _sack(n: Node3D, at: Vector3, col: Color, k := 1.0) -> void:
	_mi(n, HS.ball(0.3), plain(col, 0.95), at + Vector3(0, 0.26 * k, 0), Vector3.ZERO, Vector3(1.0, 0.9, 0.9) * k)
	_mi(n, HS.cyl(0.11, 0.07, 0.12, 12), plain(col.lightened(0.08), 0.95), at + Vector3(0, 0.56 * k, 0), Vector3.ZERO, Vector3.ONE * k)
	var tm := TorusMesh.new()
	tm.inner_radius = 0.06
	tm.outer_radius = 0.085
	tm.rings = 14
	tm.ring_segments = 6
	_mi(n, tm, plain(Color("#5a3e26")), at + Vector3(0, 0.5 * k, 0), Vector3.ZERO, Vector3.ONE * k)


func _jar(n: Node3D, at: Vector3, col: Color, k := 1.0, glossy := 0.25) -> void:
	var m := plain(col, glossy)
	_mi(n, HS.ball(0.24), m, at + Vector3(0, 0.26 * k, 0), Vector3.ZERO, Vector3(1.0, 1.1, 1.0) * k)
	_mi(n, HS.cyl(0.09, 0.13, 0.16, 16), m, at + Vector3(0, 0.56 * k, 0), Vector3.ZERO, Vector3.ONE * k)
	_mi(n, HS.cyl(0.12, 0.09, 0.04, 16), m, at + Vector3(0, 0.66 * k, 0), Vector3.ZERO, Vector3.ONE * k)
	_mi(n, HS.cyl(0.13, 0.15, 0.04, 16), m, at + Vector3(0, 0.02 * k, 0), Vector3.ZERO, Vector3.ONE * k)


func _goods(n: Node3D, g: String) -> void:
	n.rotation.y = 0.5
	var center := Vector3(0, 0.36, 0)
	var size := 1.25
	match g:
		"grain":      # 两袋粮，袋口散出些谷粒
			_sack(n, Vector3(-0.2, 0, 0), Color("#b89a62"))
			_sack(n, Vector3(0.3, 0, -0.12), Color("#a88a56"), 0.85)
			for k in 26:
				_mi(n, HS.ball(0.022), plain(Color("#e0b84a"), 0.6), Vector3(randf_range(-0.1, 0.5), 0.02, randf_range(0.2, 0.45)))
		"salt":       # 木盘里一堆盐
			_mi(n, HS.cyl(0.46, 0.4, 0.12, 20), plain(Color("#7a5a36")), Vector3(0, 0.06, 0))
			_mi(n, HS.cyl(0.02, 0.4, 0.42, 20), plain(Color("#f4f6f8"), 0.5), Vector3(0, 0.32, 0))
			for k in 10:
				_mi(n, HS.box(Vector3(0.07, 0.07, 0.07)), plain(Color("#ffffff"), 0.4), Vector3(randf_range(-0.36, 0.36), 0.15, randf_range(-0.36, 0.36)), Vector3(randf(), randf(), randf()))
			center = Vector3(0, 0.26, 0)
			size = 1.15
		"iron":       # 码成垛的铁锭
			for row in 3:
				for k in 3 - row:
					_mi(n, HS.box(Vector3(0.52, 0.13, 0.2)), metal(Color("#5a5e68"), 0.8, 0.5), Vector3(0, 0.07 + row * 0.14, (k - (2 - row) / 2.0) * 0.23), Vector3(0, 0.04 * (row + k), 0))
			center = Vector3(0, 0.22, 0)
			size = 1.0
		"silk":       # 几匹绸缎
			var cols := [Color("#c8332a"), Color("#2f5fa8"), Color("#e0b84a"), Color("#3f8a5a")]
			for k in 3:
				_mi(n, HS.cyl(0.11, 0.11, 0.7, 20), plain(cols[k], 0.35), Vector3(0, 0.11, (k - 1) * 0.24), Vector3(0, 0, PI / 2))
				_mi(n, HS.cyl(0.035, 0.035, 0.74, 10), plain(Color("#6b4a2b")), Vector3(0, 0.11, (k - 1) * 0.24), Vector3(0, 0, PI / 2))
			_mi(n, HS.cyl(0.11, 0.11, 0.7, 20), plain(cols[3], 0.35), Vector3(0, 0.31, 0.0), Vector3(0, 0.12, PI / 2))
			_mi(n, HS.box(Vector3(0.36, 0.012, 0.5)), plain(cols[0].lightened(0.1), 0.3), Vector3(0.5, 0.02, 0.0), Vector3(0, 0.2, 0))
			center = Vector3(0.1, 0.2, 0)
			size = 1.2
		"pottery":    # 青瓷瓶罐
			_jar(n, Vector3(-0.2, 0, 0), Color("#8fb8a8"), 1.0, 0.15)
			_jar(n, Vector3(0.3, 0, 0.12), Color("#b8c8b0"), 0.7, 0.15)
			_mi(n, HS.cyl(0.2, 0.1, 0.1, 18), plain(Color("#9fc0b0"), 0.15), Vector3(0.22, 0.05, -0.32))
		"horses":
			n.queue_free()
			var hm = HS.new()
			stage.add_child(hm)
			hm.build_horse_only(Color("#5a4a3a"), Color("#7a4e2a"))
			hm.rotation.y = -0.9
			_frame(Vector3(0.0, 1.05, -0.15), 2.3, Vector3(0.0, 0.12, -1.0))
			return
		"furs":       # 卷着的皮子，一张摊开
			for k in 2:
				_mi(n, HS.cyl(0.14, 0.14, 0.62, 16), plain(Color("#6a4628") if k == 0 else Color("#8a6a48"), 1.0), Vector3(0, 0.14 + k * 0.24, (0.5 - k) * 0.12), Vector3(0, 0.1 * k, PI / 2))
				_mi(n, HS.cyl(0.15, 0.15, 0.05, 16), plain(Color("#e8dcc8"), 1.0), Vector3(0.3, 0.14 + k * 0.24, (0.5 - k) * 0.12), Vector3(0, 0.1 * k, PI / 2))
			_mi(n, HS.ball(0.3), plain(Color("#4a3220"), 1.0), Vector3(0.05, 0.03, 0.45), Vector3.ZERO, Vector3(1.4, 0.08, 0.9))
			center = Vector3(0, 0.25, 0.1)
		"spice":      # 几只小钵，各盛一色
			var sc := [Color("#c8442a"), Color("#e0a030"), Color("#7a4a2a"), Color("#d8c040")]
			for k in 4:
				var at := Vector3((k % 2 - 0.5) * 0.46, 0, (k / 2 - 0.5) * 0.4)
				_mi(n, HS.cyl(0.19, 0.12, 0.13, 18), plain(Color("#6b4a2b")), at + Vector3(0, 0.065, 0))
				_mi(n, HS.cyl(0.02, 0.17, 0.13, 18), plain(sc[k], 0.9), at + Vector3(0, 0.19, 0))
			center = Vector3(0, 0.16, 0)
			size = 1.1
		"glass":      # 琉璃瓶盏：半透
			var gm := StandardMaterial3D.new()
			gm.albedo_color = Color(0.45, 0.85, 0.85, 0.62)
			gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			gm.roughness = 0.05
			gm.metallic = 0.3
			gm.rim_enabled = true
			gm.rim = 0.8
			_mi(n, HS.ball(0.22), gm, Vector3(-0.15, 0.24, 0), Vector3.ZERO, Vector3(1, 1.05, 1))
			_mi(n, HS.cyl(0.05, 0.08, 0.3, 16), gm, Vector3(-0.15, 0.58, 0))
			_mi(n, HS.cyl(0.09, 0.05, 0.04, 16), gm, Vector3(-0.15, 0.74, 0))
			var gm2: StandardMaterial3D = gm.duplicate()
			gm2.albedo_color = Color(0.5, 0.6, 0.95, 0.62)
			_mi(n, HS.cyl(0.17, 0.08, 0.2, 18), gm2, Vector3(0.3, 0.14, 0.12))
			_mi(n, HS.cyl(0.09, 0.11, 0.04, 16), gm2, Vector3(0.3, 0.02, 0.12))
		"wine":       # 陶瓮与酒盏
			_jar(n, Vector3(-0.12, 0, 0), Color("#8a4a32"), 1.05, 0.7)
			_mi(n, HS.cyl(0.1, 0.1, 0.05, 14), plain(Color("#5a3e26")), Vector3(-0.12, 0.76, 0))
			_mi(n, HS.cyl(0.12, 0.06, 0.12, 16), plain(Color("#3a2a22"), 0.4), Vector3(0.36, 0.06, 0.2))
			_mi(n, HS.cyl(0.105, 0.105, 0.01, 16), plain(Color("#6a1a2a"), 0.2), Vector3(0.36, 0.115, 0.2))
			center = Vector3(0.05, 0.4, 0)
		"amber":      # 几块琥珀，透着光
			var am := StandardMaterial3D.new()
			am.albedo_color = Color(0.95, 0.6, 0.12, 0.85)
			am.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			am.roughness = 0.1
			am.emission_enabled = true
			am.emission = Color(0.9, 0.45, 0.05)
			am.emission_energy_multiplier = 0.35
			_mi(n, HS.ball(0.48), plain(Color("#3a2a22"), 1.0), Vector3(0, 0.0, 0), Vector3.ZERO, Vector3(1.2, 0.05, 1.0))
			for k in 6:
				_mi(n, HS.ball(0.13), am, Vector3(randf_range(-0.3, 0.3), 0.1, randf_range(-0.25, 0.25)), Vector3(randf(), randf(), randf()), Vector3(randf_range(0.7, 1.4), randf_range(0.6, 1.0), randf_range(0.7, 1.2)))
			center = Vector3(0, 0.12, 0)
			size = 1.0
	_frame(center, size, Vector3(0.0, 0.55, 1.0))
