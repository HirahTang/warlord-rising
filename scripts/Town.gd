extends Node3D
# 走进城里（或村里）：第三人称在街上走，走到铺子前按键办事。
# 办事的界面仍是地图界面右侧那几页（市集、募兵、货栈）：记下要开哪一页，回到那里打开，关掉后再回到街上。

const HS = preload("res://scripts/Humanoid.gd")

var place := ""
var city := ""
var village := false
var world: Node3D
var cam: Camera3D
var yaw := 0.0
var pitch := 0.28
var cam_dist := 5.2
var body: CharacterBody3D
var model
var spots: Array = []       # {pos, name, action}
var npcs: Array = []        # {n, m, way, i, speed, wait}
var streets: Array = []     # 百姓闲逛的路点
var cur = null
var prompt: Label
var note: Label
var note_t := 0.0
var half := 40.0
var st := {}
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	village = Game.in_village()
	city = str(Game.player.city)
	place = str(Game.player.village) if village else city
	rng.seed = hash(place)
	st = _style(Game.culture_of(city))
	world = Node3D.new()
	add_child(world)
	_env()
	if village:
		_build_village()
	else:
		_build_city()
	_spawn_player()
	_spawn_people()
	_hud()
	Sfx.music("map")
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _style(cul: String) -> Dictionary:
	var late: bool = Game.scenario == "suitang" or Game.scenario == "wudai"
	match cul:
		"steppe":
			return {"wall": "#e6dcc4", "roof": "#c8b890", "roofk": "round", "stone": "#8a7250", "ground": "#8a8a52", "pillar": "#6b4a2b"}
		"india", "sea":
			return {"wall": "#d8c4a0", "roof": "#a85a3a", "roofk": "flat", "stone": "#b4654a", "ground": "#7a8a4a", "pillar": "#8a4a2a"}
		"arab", "persia", "xiyu":
			return {"wall": "#e2d4b0", "roof": "#d0c0a0" if not late else "#3f9a9a", "roofk": "flat", "stone": "#c8a878", "ground": "#b8a474", "pillar": "#a8703a"}
		"rome":
			return {"wall": "#e6dcc8", "roof": "#b4553a", "roofk": "gable", "stone": "#d8d0bc", "ground": "#8a9456", "pillar": "#e6e0d0"}
		"north", "tibet":
			return {"wall": "#a89a80", "roof": "#7a6a44", "roofk": "gable", "stone": "#8f8a80", "ground": "#6f8a4a", "pillar": "#5a3a24"}
	return {"wall": "#cfc2a4", "roof": "#3a3a40", "roofk": "gable", "stone": "#8d8576", "ground": "#7a8a4e", "pillar": "#7a3524"}


func _mi(mesh: Mesh, col: Color, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE, shadow := true, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = HS.mat(col)
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	if not shadow:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else world).add_child(mi)
	return mi


func _solid(pos: Vector3, sz: Vector3, rot_y := 0.0) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	sb.add_child(cs)
	sb.position = pos
	sb.rotation.y = rot_y
	world.add_child(sb)


func _env() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("#4f7fb8")
	sm.sky_horizon_color = Color("#c9d6dc")
	sm.ground_horizon_color = Color("#c9d6dc")
	sm.ground_bottom_color = Color(str(st.ground)).darkened(0.3)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.fog_enabled = true
	env.fog_light_color = Color("#c9d6dc")
	env.fog_density = 0.004
	env.ssao_enabled = true
	env.ssao_radius = 1.2
	env.ssao_intensity = 1.8
	env.glow_enabled = true
	env.glow_intensity = 0.4
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-46, 40, 0)
	sun.light_energy = 1.3
	sun.light_color = Color("#fff1dc")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 70.0
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 66
	cam.far = 600
	add_child(cam)
	cam.make_current()
	# 地面
	var gm := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.03
	var nt := NoiseTexture2D.new()
	nt.noise = noise
	nt.seamless = true
	var grad := Gradient.new()
	grad.set_color(0, Color(str(st.ground)).darkened(0.12))
	grad.set_color(1, Color(str(st.ground)).lightened(0.12))
	nt.color_ramp = grad
	gm.albedo_texture = nt
	gm.uv1_scale = Vector3(40, 40, 1)
	gm.roughness = 1.0
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(600, 600)
	g.mesh = pm
	g.material_override = gm
	world.add_child(g)
	for i in 22:      # 远山
		var a := TAU * i / 22.0 + rng.randf() * 0.2
		var r := rng.randf_range(220, 300)
		var h := rng.randf_range(40, 90)
		_mi(HS.cyl(0.0, h * 1.5, h), Color("#5f7458").lerp(Color("#8a9aa0"), rng.randf() * 0.5), Vector3(cos(a) * r, h / 2 - 2, sin(a) * r), Vector3.ZERO, Vector3.ONE, false)


# 一间屋：墙 + 顶 + 门，带碰撞。朝向 rot（门开在局部 +Z 一面）
func _house(pos: Vector3, rot: float, w: float, d: float, h: float, wall: Color, roof: Color, kind: String) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot
	world.add_child(n)
	_mi(HS.box(Vector3(w, h, d)), wall, Vector3(0, h / 2, 0), Vector3.ZERO, Vector3.ONE, true, n)
	_mi(HS.box(Vector3(1.1, 2.0, 0.1)), Color("#3a2416"), Vector3(0, 1.0, d / 2 + 0.01), Vector3.ZERO, Vector3.ONE, false, n)
	for sx in [-1.0, 1.0]:
		if w > 5.0:
			_mi(HS.box(Vector3(0.9, 0.8, 0.08)), Color("#2a2420"), Vector3(sx * w * 0.3, h * 0.6, d / 2 + 0.01), Vector3.ZERO, Vector3.ONE, false, n)
	match kind:
		"flat":
			_mi(HS.box(Vector3(w + 0.3, 0.3, d + 0.3)), roof, Vector3(0, h + 0.15, 0), Vector3.ZERO, Vector3.ONE, true, n)
			_mi(HS.box(Vector3(w + 0.3, 0.5, 0.2)), wall.darkened(0.08), Vector3(0, h + 0.4, d / 2 + 0.05), Vector3.ZERO, Vector3.ONE, false, n)
		"round":
			_mi(HS.ball(1.0), roof, Vector3(0, h, 0), Vector3.ZERO, Vector3(w * 0.55, h * 0.5, d * 0.55), true, n)
		_:      # 人字顶：一根三棱柱横在屋上，出檐
			_mi(HS.cyl(0.0, 1.0, 1.0, 3), roof, Vector3(0, h + h * 0.28, 0), Vector3(PI / 2, 0, PI / 2), Vector3(d * 0.72, w + 0.8, h * 0.55), true, n)
	_solid(pos + Vector3(0, h / 2, 0), Vector3(w, h, d), rot)


func _sign(text: String, pos: Vector3, col := Color("#ffe9b0")) -> void:
	var l := Label3D.new()
	l.text = Lang.fix(text)
	l.font = Game.font
	l.font_size = 72
	l.outline_size = 16
	l.pixel_size = 0.008
	l.modulate = col
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.position = pos
	world.add_child(l)


func _stall(pos: Vector3, col: Color) -> void:
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_mi(HS.cyl(0.05, 0.05, 2.4, 6), Color("#5a4028"), pos + Vector3(sx * 1.2, 1.2, sz * 0.8), Vector3.ZERO, Vector3.ONE, false)
	_mi(HS.box(Vector3(2.8, 0.08, 2.0)), col, pos + Vector3(0, 2.45, 0), Vector3(0.12, 0, 0))
	_mi(HS.box(Vector3(2.4, 0.8, 1.0)), Color("#7a5a36"), pos + Vector3(0, 0.4, 0))
	for k in 5:
		_mi(HS.ball(0.16), [Color("#c8442e"), Color("#d9b04a"), Color("#6a9a4a"), Color("#e8dcc0")][k % 4], pos + Vector3(-0.9 + k * 0.45, 0.92, rng.randf_range(-0.25, 0.25)), Vector3.ZERO, Vector3.ONE, false)
	_solid(pos + Vector3(0, 0.5, 0), Vector3(2.4, 1.0, 1.0))


func _tree(pos: Vector3) -> void:
	var sc := rng.randf_range(0.9, 1.5)
	_mi(HS.cyl(0.18, 0.26, 2.6), Color("#5a4028"), pos + Vector3(0, 1.3 * sc, 0), Vector3.ZERO, Vector3.ONE * sc)
	_mi(HS.ball(1.9), Color("#3f7a34").lerp(Color("#5f9440"), rng.randf()), pos + Vector3(0, 3.8 * sc, 0), Vector3.ZERO, Vector3(sc, sc * 0.85, sc))


func _build_city() -> void:
	var sz := clampi(int(Game.cities[city].size), 1, 3)
	half = 30.0 + sz * 9.0
	var wall := Color(str(st.wall))
	var roof := Color(str(st.roof))
	var stone := Color(str(st.stone))
	var rk := str(st.roofk)
	# 街面：十字大街
	_mi(HS.box(Vector3(9, 0.06, half * 2)), stone.lightened(0.12), Vector3(0, 0.03, 0), Vector3.ZERO, Vector3.ONE, false)
	_mi(HS.box(Vector3(half * 2, 0.06, 8)), stone.lightened(0.12), Vector3(0, 0.035, 0), Vector3.ZERO, Vector3.ONE, false)
	# 城墙与城门（南门）
	var wh := 8.0
	for s in [-1.0, 1.0]:
		_mi(HS.box(Vector3(3, wh, half * 2 + 3)), stone, Vector3(s * half, wh / 2, 0))
		_solid(Vector3(s * half, wh / 2, 0), Vector3(3, wh, half * 2 + 3))
	_mi(HS.box(Vector3(half * 2 + 3, wh, 3)), stone, Vector3(0, wh / 2, -half))
	_solid(Vector3(0, wh / 2, -half), Vector3(half * 2 + 3, wh, 3))
	for s in [-1.0, 1.0]:
		var seg := half - 4.5
		_mi(HS.box(Vector3(seg, wh, 3)), stone, Vector3(s * (4.5 + seg / 2), wh / 2, half))
		_solid(Vector3(s * (4.5 + seg / 2), wh / 2, half), Vector3(seg, wh, 3))
	_mi(HS.box(Vector3(9, wh - 5.5, 3)), stone, Vector3(0, 5.5 + (wh - 5.5) / 2, half))
	_mi(HS.box(Vector3(14, 3.2, 6)), Color(str(st.pillar)), Vector3(0, wh + 1.6, half))      # 城楼
	_mi(HS.cyl(0.0, 1.0, 1.0, 3), roof, Vector3(0, wh + 4.0, half), Vector3(PI / 2, 0, PI / 2), Vector3(5.0, 16.0, 1.6))
	for i in int(half / 2):
		for s in [-1.0, 1.0]:
			_mi(HS.box(Vector3(1.6, 1.0, 0.8)), stone.lightened(0.08), Vector3(s * (5.0 + i * 4.0), wh + 0.5, half + 1.2), Vector3.ZERO, Vector3.ONE, false)
	_solid(Vector3(0, 2, half + 3.5), Vector3(9, 4, 1))      # 城门外不让走出去
	# 北端的官署
	var hall_z := -half + 11.0
	_mi(HS.box(Vector3(22, 1.0, 12)), stone.lightened(0.05), Vector3(0, 0.5, hall_z))
	_mi(HS.box(Vector3(18, 6.0, 8)), Color(str(st.pillar)), Vector3(0, 4.0, hall_z))
	_mi(HS.cyl(0.0, 1.0, 1.0, 3), roof, Vector3(0, 8.6, hall_z), Vector3(PI / 2, 0, PI / 2), Vector3(7.0, 21.0, 3.2))
	for k in 6:
		_mi(HS.cyl(0.3, 0.32, 6.0, 8), Color(str(st.pillar)).darkened(0.15), Vector3(-8.5 + k * 3.4, 4.0, hall_z + 4.4))
	_solid(Vector3(0, 3.5, hall_z), Vector3(22, 7, 12))
	_sign(Game.hall_name(city), Vector3(0, 9.6, hall_z + 5.0), Color("#ffd98a"))
	# 四家铺子，围着十字街口
	var shops := [
		[Vector3(-13.5, 0, 13), -PI / 2, Lang.t("铁匠铺"), "shop", Lang.t("买兵器、甲胄、战马")],
		[Vector3(13.5, 0, 13), PI / 2, Lang.t("募兵处"), "hire", Lang.t("花钱招募亲兵")],
		[Vector3(-13.5, 0, -13), -PI / 2, Lang.t("货栈"), "trade", Lang.t("买卖各地货物")],
		[Vector3(13.5, 0, -13), PI / 2, Lang.t("酒肆"), "tavern", Lang.t("佣兵、赎金贩子、消息、歇脚")],
	]
	for sh in shops:
		var sp: Vector3 = sh[0]
		_house(sp, float(sh[1]) + PI, 9.0, 7.0, 4.2, wall, roof, rk)
		_sign(str(sh[2]), sp + Vector3(-signf(sp.x) * 3.9, 4.9, 0))
		var front := sp + Vector3(-signf(sp.x) * 5.6, 0, 0)
		spots.append({"pos": front, "name": str(sh[2]), "action": str(sh[3]), "tip": str(sh[4])})
		var keeper := _person(front + Vector3(-signf(sp.x) * -1.2, 0, 1.4), "civilian", Color.from_hsv(rng.randf(), 0.35, 0.6))
		keeper.n.rotation.y = -float(sh[1]) + PI
	# 街口的摊子
	for k in 4:
		_stall(Vector3((-1.0 if k % 2 == 0 else 1.0) * 6.6, 0, (-1.0 if k < 2 else 1.0) * 24.0 + rng.randf_range(-2, 2)), [Color("#b8442e"), Color("#3f6fb8"), Color("#d9b04a"), Color("#6a9a4a")][k])
	# 民居：填满四个街区
	for qx in [-1.0, 1.0]:
		for qz in [-1.0, 1.0]:
			var x := 22.0
			while x < half - 6.0:
				var z := 7.5
				while z < half - 6.0:
					if not (x < 20.0 and absf(z - 13.0) < 7.0):
						var w := rng.randf_range(5.0, 7.5)
						var d := rng.randf_range(4.5, 6.0)
						_house(Vector3(qx * x, 0, qz * z), (PI / 2 if qx < 0 else -PI / 2) + (PI if rng.randf() < 0.3 else 0.0), w, d, rng.randf_range(2.8, 3.6), wall.darkened(rng.randf() * 0.12), roof, rk)
					z += 9.5
				x += 11.0
			_tree(Vector3(qx * rng.randf_range(8, 12), 0, qz * rng.randf_range(32, half - 6.0)))
	spots.append({"pos": Vector3(0, 0, half - 4.0), "name": Lang.t("城门"), "action": "leave", "tip": Lang.t("回到城门口")})
	for z in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		streets.append(Vector3(rng.randf_range(-3, 3), 0, z))
	for x in [-24.0, -12.0, 12.0, 24.0]:
		streets.append(Vector3(x, 0, rng.randf_range(-2.5, 2.5)))
	# 守门的兵
	for s in [-1.0, 1.0]:
		var gd := _person(Vector3(s * 3.6, 0, half - 2.2), "soldier", Game.fcolor(Game.cities[city].f), "spear")
		gd.n.rotation.y = 0.0


func _build_village() -> void:
	half = 30.0
	var wall := Color("#c8b48a")
	var roof := Color("#8a7444")
	# 村道与晒场
	_mi(HS.box(Vector3(5, 0.05, 60)), Color("#a89468"), Vector3(0, 0.03, 0), Vector3.ZERO, Vector3.ONE, false)
	_mi(HS.cyl(8.0, 8.0, 0.05, 20), Color("#b8a474"), Vector3(0, 0.035, 0), Vector3.ZERO, Vector3.ONE, false)
	# 井与大树
	_mi(HS.cyl(0.9, 0.9, 0.8, 10), Color("#8d8576"), Vector3(3.5, 0.4, 2.0))
	_solid(Vector3(3.5, 0.5, 2.0), Vector3(1.8, 1.0, 1.8))
	_tree(Vector3(-5.0, 0, -3.0))
	# 村长的大屋
	_house(Vector3(0, 0, -16), 0.0, 10.0, 7.0, 3.8, wall, roof, "gable")
	_sign(Lang.t("村长家"), Vector3(0, 5.0, -12.2))
	spots.append({"pos": Vector3(0, 0, -11.0), "name": Lang.t("村长"), "action": "hire", "tip": Lang.t("招募乡勇")})
	_person(Vector3(1.4, 0, -11.6), "civilian", Color("#6a5a48")).n.rotation.y = PI
	# 粮车
	_mi(HS.box(Vector3(1.6, 0.9, 2.6)), Color("#7a5a36"), Vector3(-6.5, 0.75, 8.0))
	_mi(HS.box(Vector3(1.4, 0.6, 2.2)), Color("#d8c8a0"), Vector3(-6.5, 1.4, 8.0))
	_solid(Vector3(-6.5, 0.8, 8.0), Vector3(1.6, 1.6, 2.6))
	_sign(Lang.t("粮贩"), Vector3(-6.5, 2.6, 8.0))
	spots.append({"pos": Vector3(-4.6, 0, 8.0), "name": Lang.t("粮贩"), "action": "trade", "tip": Lang.t("买卖粮食与土产")})
	_person(Vector3(-5.2, 0, 9.4), "civilian", Color("#7a6a4a")).n.rotation.y = -PI / 2
	# 茅舍与田
	for k in 9:
		var a := TAU * k / 9.0 + rng.randf() * 0.3
		var r := rng.randf_range(14.0, 22.0)
		var hp := Vector3(cos(a) * r, 0, sin(a) * r)
		if absf(hp.x) < 4.0 or (absf(hp.x) < 7.0 and hp.z < -8.0):
			continue
		_house(hp, atan2(-hp.x, -hp.z), rng.randf_range(4.5, 6.5), rng.randf_range(4.0, 5.0), rng.randf_range(2.4, 3.0), wall.darkened(rng.randf() * 0.15), roof, "gable")
	for k in 6:
		var fx := (-1.0 if k % 2 == 0 else 1.0) * rng.randf_range(30, 46)
		var fz := -30.0 + k * 11.0
		_mi(HS.box(Vector3(18, 0.05, 9)), [Color("#c8b04a"), Color("#6a9a3a"), Color("#8aa848")][k % 3], Vector3(fx, 0.03, fz), Vector3.ZERO, Vector3.ONE, false)
	for k in 8:
		_tree(Vector3((-1.0 if k % 2 == 0 else 1.0) * rng.randf_range(24, 34), 0, rng.randf_range(-28, 28)))
	spots.append({"pos": Vector3(0, 0, 26.0), "name": Lang.t("村口"), "action": "leave", "tip": Lang.t("回到村口")})
	for z in [-8.0, 0.0, 8.0, 16.0]:
		streets.append(Vector3(rng.randf_range(-2, 2), 0, z))
	streets.append(Vector3(5.0, 0, 0.0))
	streets.append(Vector3(-5.0, 0, 3.0))


func _person(pos: Vector3, kind: String, col: Color, weapon := "none") -> Dictionary:
	var n := Node3D.new()
	n.position = pos
	world.add_child(n)
	var m = HS.new()
	n.add_child(m)
	m.build(col, kind, weapon, "", false, Color("#6b4a2b"), Game.look_of(str(Game.cities[city].f), city))
	var d := {"n": n, "m": m, "way": -1, "speed": 0.0, "wait": rng.randf_range(0.0, 4.0)}
	npcs.append(d)
	return d


func _spawn_people() -> void:
	var n := 5 if village else 8 + int(Game.cities[city].size) * 3
	for i in n:
		var at: Vector3 = streets[rng.randi() % streets.size()] + Vector3(rng.randf_range(-2, 2), 0, rng.randf_range(-2, 2))
		var d := _person(at, "civilian", Color.from_hsv(rng.randf(), rng.randf_range(0.15, 0.45), rng.randf_range(0.4, 0.75)))
		d.way = rng.randi() % streets.size()
		d.speed = rng.randf_range(1.2, 1.7)


func _spawn_player() -> void:
	body = CharacterBody3D.new()
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.36
	cap.height = 1.8
	cs.shape = cap
	cs.position.y = 0.9
	body.add_child(cs)
	world.add_child(body)
	body.position = Vector3(0, 0, (half - 8.0) if not village else 22.0)
	model = HS.new()
	body.add_child(model)
	model.gear = Game.player_gear()
	model.face = Game.player.get("face", [])
	var pf := str(Game.player.f)
	model.build(Game.fcolor(pf) if pf != "" else Color("#8a8a8a"), "player", "none", str(Game.player.name), false, Color("#6b4a2b"), Game.look_of(pf, city) if pf != "" else Game.look_of(str(Game.cities[city].f), city))
	body.rotation.y = 0.0


func _hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var hud := Control.new()
	hud.theme = Game.theme
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mk := func(pos: Vector2, sz: Vector2, fs: int, col: Color) -> Label:
		var l := Label.new()
		l.position = pos
		l.size = sz
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", fs)
		l.add_theme_color_override("font_color", col)
		l.add_theme_color_override("font_outline_color", Color.BLACK)
		l.add_theme_constant_override("outline_size", 6)
		hud.add_child(l)
		return l
	var title: Label = mk.call(Vector2(300, 18), Vector2(1000, 40), 30, Color("#ffe08a"))
	title.text = Lang.fix(Lang.t("%s　%s治下") % [place, Game.fname(Game.cities[city].f)])
	var hint: Label = mk.call(Vector2(200, 852), Vector2(1200, 30), 17, Color.WHITE)
	hint.text = Lang.fix(Lang.t("WASD 走动　鼠标 视角　Shift 快走　E 办事　Esc 回到菜单"))
	if not Input.get_connected_joypads().is_empty():
		hint.text = Lang.fix(Lang.t("左摇杆 走动　右摇杆 视角　A 办事　B 回到菜单"))
	prompt = mk.call(Vector2(300, 700), Vector2(1000, 44), 28, Color("#ffe9b0"))
	note = mk.call(Vector2(300, 120), Vector2(1000, 80), 24, Color("#ffe08a"))


func _process(delta: float) -> void:
	var js: Vector2 = Game.joy_stick(1)
	yaw -= js.x * delta * 2.8
	pitch = clampf(pitch + js.y * delta * 1.6, -0.1, 1.1)
	# 走动
	var f := Vector3(-sin(yaw), 0, -cos(yaw))
	var r := Vector3(cos(yaw), 0, -sin(yaw))
	var mv := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		mv += f
	if Input.is_physical_key_pressed(KEY_S):
		mv -= f
	if Input.is_physical_key_pressed(KEY_D):
		mv += r
	if Input.is_physical_key_pressed(KEY_A):
		mv -= r
	var ls: Vector2 = Game.joy_stick(0)
	mv += r * ls.x - f * ls.y
	if mv.length() > 1.0:
		mv = mv.normalized()
	var sp := 2.2 if not (Input.is_physical_key_pressed(KEY_SHIFT) or Game.joy_btn([JOY_BUTTON_LEFT_STICK])) else 5.0
	body.velocity = mv * sp
	body.move_and_slide()
	body.position.y = 0.0
	body.position.x = clampf(body.position.x, -half * 1.6, half * 1.6)
	body.position.z = clampf(body.position.z, -half * 1.6, half * 1.6)
	if mv.length() > 0.05:
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-mv.x, -mv.z), minf(1.0, delta * 10.0))
	model.animate(delta, mv.length() * sp, "", 0.0, 0.0, false)
	# 镜头
	var t := body.position + Vector3(0, 1.6, 0) + r * 0.4
	var p := t + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * cam_dist
	p.y = maxf(p.y, 0.4)
	cam.position = p
	cam.look_at(t + Vector3(0, 0.2, 0))
	# 街上的人
	for d in npcs:
		if int(d.way) < 0:
			d.m.animate(delta, 0.0, "", 0.0, 0.0, false)
			continue
		d.wait = float(d.wait) - delta
		var n: Node3D = d.n
		var goal: Vector3 = streets[int(d.way)]
		var to := goal - n.position
		to.y = 0
		if float(d.wait) > 0.0:
			d.m.animate(delta, 0.0, "", 0.0, 0.0, false)
		elif to.length() < 0.6:
			d.way = rng.randi() % streets.size()
			d.wait = rng.randf_range(0.5, 5.0)
		else:
			n.position += to.normalized() * float(d.speed) * delta
			n.rotation.y = lerp_angle(n.rotation.y, atan2(-to.x, -to.z), minf(1.0, delta * 6.0))
			d.m.animate(delta, float(d.speed), "", 0.0, 0.0, false)
	# 走到哪家门口了
	cur = null
	var best := 3.4
	for s in spots:
		var dd: float = body.position.distance_to(s.pos)
		if dd < best:
			best = dd
			cur = s
	var key := "A" if not Input.get_connected_joypads().is_empty() else "E"
	prompt.text = Lang.fix(Lang.t("%s　【%s】%s") % [key, cur.name, cur.tip]) if cur != null else ""
	if note_t > 0.0:
		note_t -= delta
		if note_t <= 0.0:
			note.text = ""


func _input(e: InputEvent) -> void:
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= e.relative.x * 0.004
		pitch = clampf(pitch + e.relative.y * 0.003, -0.1, 1.1)
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = maxf(2.6, cam_dist - 0.5)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = minf(14.0, cam_dist + 0.5)
	elif e is InputEventKey and e.pressed and not e.echo:
		if e.physical_keycode == KEY_ESCAPE:
			_leave("")
		elif e.physical_keycode == KEY_E or e.physical_keycode == KEY_ENTER:
			_act()
	elif e is InputEventJoypadButton and e.pressed:
		if e.button_index == JOY_BUTTON_B:
			_act()
		elif e.button_index == JOY_BUTTON_A or e.button_index == JOY_BUTTON_START:
			_leave("")


func _act() -> void:
	if cur == null:
		return
	match str(cur.action):
		"leave":
			_leave("")
		_:
			_leave(str(cur.action))


# 回到地图界面；goto 不为空时到那里打开对应的一页，关掉后再回街上
func _leave(goto: String) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.town_goto = goto
	Game.town_return = goto != ""
	get_tree().change_scene_to_file("res://scenes/Main.tscn")
