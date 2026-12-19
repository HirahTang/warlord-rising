extends Node
# 大地图上的实时世界：游走的部队（山贼、巡境的将领、出征的大军）与玩家队伍的行军、遭遇。
# 位置一律用经纬度；时间单位是“天”。

const DAY_SEC := 1.2        # 行军时现实一秒走过的天数的倒数：1.2 秒 = 1 天
const CONTACT := 0.24       # 两支队伍碰上的距离（度）
const ENTER_R := 0.42        # 离城多近可以进城
const SIGHT := 2.8          # 部队看得见你的距离
const BUBBLE := 10.0        # 只在你周围这么远的范围内生成山贼与巡逻队
const FAR := 17.0           # 离你超过这么远的小股部队自行消散

var parties: Array = []     # {id, kind, f, name, lon, lat, men, gens, vet, home, tx, ty, cool, think, mounted, b, tag}
var next_id := 1
var encounter = null        # 撞上了、等玩家决断的那支部队
var rested := {}            # 城名 -> 哪天之前不再派巡逻队
var clock := 0.0            # 累计天数
var _spawn_t := 0.0
var land: PackedVector2Array
var isles: Array = []
var lakes: Array = []
var rng := RandomNumberGenerator.new()
var _threats: Array = []     # 这一步里会截路的队伍（山贼、敌军）
var _convoys: Array = []     # 这一步里你麾下在路上的队伍（给山贼、敌军巡逻队找目标用）
# 高度图（tools/gen_map.py 生成）：每像素 1/16 度，R、G 合成高度，B 林木，A 干旱
const H_LON0 := -18.0
const H_LAT1 := 60.0
const HPX := 16.0
var hd: PackedByteArray
var hw := 0
var hh := 0


func _ready() -> void:
	rng.randomize()
	land = _flat(DB.LAND)
	for isl in DB.ISLANDS:
		isles.append(_flat(isl))
	for lk in DB.LAKES:
		lakes.append(_flat(lk))
	var img := Image.load_from_file("res://assets/map/height.png")
	if img != null:
		img.convert(Image.FORMAT_RGBA8)
		hw = img.get_width()
		hh = img.get_height()
		hd = img.get_data()


func hraw(x: int, y: int) -> float:
	if hw == 0:
		return 0.1
	var i := (clampi(y, 0, hh - 1) * hw + clampi(x, 0, hw - 1)) * 4
	return (hd[i] * 256 + hd[i + 1]) / 65535.0 * 5.0 - 1.0


# 某处的地势（未乘夸张倍数；海面为 0，山可到 4）
func elevation(lon: float, lat: float) -> float:
	var fx := (lon - H_LON0) * HPX - 0.5
	var fy := (H_LAT1 - lat) * HPX - 0.5
	var x0 := floori(fx)
	var y0 := floori(fy)
	var tx := fx - x0
	var ty := fy - y0
	return lerpf(lerpf(hraw(x0, y0), hraw(x0 + 1, y0), tx), lerpf(hraw(x0, y0 + 1), hraw(x0 + 1, y0 + 1), tx), ty)


# 这块地平不平、高不高：建村子要找平地
func buildable(at: Vector2) -> bool:
	var h := elevation(at.x, at.y)
	if h < 0.04 or h > 0.75:
		return false
	for o in [Vector2(0.12, 0), Vector2(-0.12, 0), Vector2(0, 0.1), Vector2(0, -0.1)]:
		var h2 := elevation(at.x + o.x, at.y + o.y)
		if h2 < 0.03 or absf(h2 - h) > 0.14:
			return false
	return true


func _flat(flat: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in range(0, flat.size(), 2):
		out.append(Vector2(flat[i], flat[i + 1]))
	return out


func reset() -> void:
	parties.clear()
	rested.clear()
	encounter = null
	next_id = 1
	clock = 0.0
	_spawn_t = 0.0


func is_sea(pt: Vector2) -> bool:
	for lk in lakes:
		if Geometry2D.is_point_in_polygon(pt, lk):
			return true
	if Geometry2D.is_point_in_polygon(pt, land):
		return false
	for ip in isles:
		if Geometry2D.is_point_in_polygon(pt, ip):
			return false
	return true


func city_pos(c: String) -> Vector2:
	return Vector2(float(Game.cities[c].lon), float(Game.cities[c].lat))


func player_pos() -> Vector2:
	var p: Array = Game.player.get("pos", [])
	if p.size() >= 2:
		return Vector2(float(p[0]), float(p[1]))
	if Game.cities.has(str(Game.player.city)):
		return city_pos(str(Game.player.city))
	return Vector2(113.0, 34.0)


func nearest_city(pt: Vector2, max_d := INF) -> String:
	var best := ""
	var best_d := max_d * max_d
	for c in Game.cities:
		var d := pt.distance_squared_to(city_pos(c))
		if d < best_d:
			best_d = d
			best = c
	return best


func nearest_village(pt: Vector2, max_d := INF) -> String:
	var best := ""
	var best_d := max_d * max_d
	for v in Game.villages:
		var d := pt.distance_squared_to(Vector2(float(Game.villages[v].lon), float(Game.villages[v].lat)))
		if d < best_d:
			best_d = d
			best = v
	return best


# 身边最近的一支并非敌对的队伍（可以上前搭话）
func nearest_friendly(pt: Vector2, max_d: float):
	var best = null
	var best_d := max_d
	for p in parties:
		if hostile(p) or p.kind == "escort":      # 随驾的队伍不算“可搭话的路人”
			continue
		var d := pos_of(p).distance_to(pt)
		if d < best_d:
			best_d = d
			best = p
	return best


func find(id: int):
	for p in parties:
		if int(p.id) == id:
			return p
	return null


func remove(p) -> void:
	parties.erase(p)
	p["gone"] = true


# 这支队伍还在不在图上（比 parties.has 快得多：那个要拿整张表逐队比）
func alive(p: Dictionary) -> bool:
	return not p.get("gone", false)
	if encounter == p:
		encounter = null


func pos_of(p: Dictionary) -> Vector2:
	return Vector2(float(p.lon), float(p.lat))


# 战力：人数为主，名将另算
func strength(p: Dictionary) -> float:
	return float(p.men) * (1.0 + 0.06 * float(p.get("vet", 0.0))) + 12.0 * p.get("gens", []).size()


func hostile(p: Dictionary) -> bool:
	if p.kind == "bandit":
		return true
	return Game.hostile(str(p.f))


func label(p: Dictionary) -> String:
	if p.kind == "caravan":
		return Lang.t("%s商队") % Game.fname(str(p.f))
	if p.kind == "convoy":
		var cg := str(p.gens[0])
		if str(p.get("tag", "")) == "tax":
			return Lang.t("%s·收税队") % cg
		return (Lang.t("%s·调兵队") if Game.road_load(p) > 0 else Lang.t("%s一行")) % cg
	if p.kind == "army":
		if str(p.get("legion_name", "")) != "":
			return Lang.t("%s·%s") % [Game.fname(str(p.f)), str(p.legion_name)]
		return Lang.t("%s军") % Game.fname(str(p.f))
	return str(p.name)


func add(kind: String, f: String, name: String, at: Vector2, men: int, extra := {}) -> Dictionary:
	var p := {"id": next_id, "kind": kind, "f": f, "name": name, "lon": at.x, "lat": at.y, "men": men,
		"gens": [], "vet": 0.0, "home": "", "tx": at.x, "ty": at.y, "cool": 0.0, "think": 0.0, "mounted": false, "tag": ""}
	next_id += 1
	p.merge(extra, true)
	parties.append(p)
	return p


# ───────────── 玩家行军 ─────────────

# ───────────── 行军速度：人数、兵种、地形、主将 ─────────────
const BASE_SPEED := 0.56      # 度 / 天

# 脚下这块地走得快不快：水路、山地、密林都慢
func terrain_mult(at: Vector2) -> float:
	if is_sea(at):
		return 0.75
	var h := elevation(at.x, at.y)
	var m := 1.0
	if h > 0.9:
		m = 0.75
	elif h > 0.45:
		m = 0.9
	if forest(at.x, at.y) > 0.45:
		m *= 0.85
	return m


# 这块地是什么地形：sea 水面 / mountain 山地 / hill 丘陵 / forest 密林 / coast 水边 / plain 平地
func terrain_kind(at: Vector2) -> String:
	if is_sea(at):
		return "sea"
	var h := elevation(at.x, at.y)
	if h > 0.9:
		return "mountain"
	if forest(at.x, at.y) > 0.45:
		return "forest"
	if h > 0.45:
		return "hill"
	for o in [Vector2(0.22, 0), Vector2(-0.22, 0), Vector2(0, 0.18), Vector2(0, -0.18)]:
		if is_sea(at + o):
			return "coast"
	return "plain"


func forest(lon: float, lat: float) -> float:
	if hw == 0:
		return 0.0
	var x := clampi(int((lon - H_LON0) * HPX), 0, hw - 1)
	var y := clampi(int((H_LAT1 - lat) * HPX), 0, hh - 1)
	return hd[(y * hw + x) * 4 + 2] / 255.0


# 人越多走得越慢
func size_mult(men: int) -> float:
	return clampf(1.12 - sqrt(float(maxi(1, men))) * 0.022, 0.65, 1.1)


# 一支队伍的行军速度（度 / 天）；terrain = false 时不算脚下的地形（给人看“平地上的脚程”）
func party_speed(p: Dictionary, terrain := true) -> float:
	var sp := BASE_SPEED * size_mult(int(p.men))
	match str(p.kind):
		"caravan":
			sp *= 0.82      # 驮着货
		"army":
			sp *= 0.92 * 1.045      # 辎重拖累；约一成五是骑兵
		"bandit":
			sp *= 1.0
		_:
			sp *= 1.04
	if p.get("mounted", false):
		sp *= 1.15      # 一队轻骑
	var gl: Array = p.get("gens", [])
	if not gl.is_empty() and Game.gens.has(gl[0]):      # 主将的统率
		sp *= 1.0 + (int(Game.gens[gl[0]].lead) - 50) * 0.003
	if terrain:
		sp *= terrain_mult(pos_of(p))
	return sp


func player_speed(terrain := true) -> float:
	var n: int = Game.party_all()
	var sp := BASE_SPEED * 1.1 * size_mult(n)
	# 兵种：骑马的占几成（你自己有马也算一个）
	var riders := 1 if str(Game.player.eq.get("horse", "")) != "" else 0
	for e in Game.player.squad:
		if str(e.k) == "cav":
			riders += 1
	sp *= 1.0 + 0.3 * riders / float(maxi(1, n))
	# 驮的货、押的俘虏都拖脚程
	sp *= 1.0 - 0.12 * clampf(Game.cargo_used() / float(maxi(1, Game.cargo_cap())), 0.0, 1.0)
	sp *= 1.0 - 0.1 * clampf(Game.prisoners_n() / float(maxi(1, Game.prisoner_cap())), 0.0, 1.0)
	sp *= 1.0 + Game.sk("path") * 0.03      # 行军技能
	if Game.morale() < 25:
		sp *= 0.9
	if terrain:
		sp *= terrain_mult(player_pos())
	return sp


# 给人看的速度数字
func speed_text(v: float) -> String:
	return "%.1f" % (v * 10.0)


# 朝 dir（屏幕方向：x 向东，y 向南）走 days 天；返回是否真的挪了地方
func move_player(dir: Vector2, days: float) -> bool:
	if dir.length() < 0.01:
		return false
	var from := player_pos()
	var d := dir.normalized()
	var step := Vector2(d.x, -d.y / 1.18) * player_speed() * days
	var to := from + step
	to.x = clampf(to.x, -16.5, 139.5)
	to.y = clampf(to.y, 6.2, 57.5)      # 南到斯里兰卡南端的村子
	Game.player["pos"] = [to.x, to.y]
	return true


# ───────────── 每一步 ─────────────

func step(st: float) -> void:
	clock += st
	var live: bool = Game.player.started
	var ppos := player_pos()
	var outside: bool = live and not Game.player.get("in_city", false)
	var pstr := float(Game.party_men()) * (1.0 + 0.06 * Game.army_vet())
	_sync_escorts(ppos, outside, st)
	_convoys = parties.filter(func(x): return x.kind == "convoy")
	_threats = parties.filter(func(x): return x.kind != "convoy" and x.kind != "escort" and x.kind != "caravan" and hostile(x))      # 每步只认一次敌我：路上的队伍多了，逐队再问太慢
	for p in parties.duplicate():
		if not alive(p) or p.kind == "escort":
			continue
		p.cool = maxf(0.0, float(p.cool) - st)
		if p.kind == "army":
			_march(p, st)
		elif p.kind == "convoy":
			_convoy_run(p, st)
		elif p.kind == "caravan":
			_trade_run(p, st, ppos, outside, pstr)
		else:
			_roam(p, st, ppos, outside, pstr)
		if outside and encounter == null and Game.pending_battle == null and alive(p) and float(p.cool) <= 0.0 \
				and hostile(p) and pos_of(p).distance_to(ppos) < CONTACT:
			encounter = p
	if live:
		_spawn_t -= st
		if _spawn_t <= 0.0:
			_spawn_t = 1.0
			_populate(ppos)


# 随驾将领各带部曲，自己走自己的路，只是朝着你去：按自己的脚程跟，落远了就赶，到了近旁就歇着。
# 你进城、进村时他们在外头等。不能搭话、不能点选，免得挡着你进村进城。
func _sync_escorts(ppos: Vector2, _outside: bool, st: float) -> void:
	var want: Array = Game.followers(5) if Game.player.started else []
	for p in parties.duplicate():
		if p.kind == "escort" and not want.has(str(p.name)):
			remove(p)
	for g in want:
		var p = null
		for q in parties:
			if q.kind == "escort" and str(q.name) == str(g):
				p = q
				break
		if p == null:
			var a0 := rng.randf() * TAU
			p = add("escort", "player", str(g), ppos + Vector2(cos(a0), sin(a0)) * 0.3, Game.gen_men(str(g)), {"gens": [g], "moving": false})
		p.men = Game.gen_men(str(g))
		p.think = float(p.think) - st
		if float(p.think) <= 0.0:      # 隔一阵换个落脚处：有的靠前，有的落后，不排队形
			p.think = rng.randf_range(1.5, 4.0)
			var a := rng.randf() * TAU
			var r := rng.randf_range(0.16, 0.42)
			p["ox"] = cos(a) * r
			p["oy"] = sin(a) * r
		var slot := ppos + Vector2(float(p.get("ox", 0.2)), float(p.get("oy", 0.2)))
		var d := pos_of(p).distance_to(slot)
		if d > 5.0:      # 你坐船、换了地方：他们随后赶到
			p.lon = slot.x
			p.lat = slot.y
			continue
		if d > 0.3:
			p["moving"] = true
		elif d < 0.06:
			p["moving"] = false
		if p.get("moving", false):
			_toward(p, slot, 1.25 if d > 0.9 else 1.0, st, false)


func _toward(p: Dictionary, t: Vector2, sp: float, st: float, land_only := true) -> bool:
	var at := pos_of(p)
	var d := t - at
	var dist := d.length()
	if dist < 0.02:
		return true
	sp *= party_speed(p)      # sp 是个倍数：追、逃时略快
	var mv := d / dist * minf(dist, sp * st)
	var nxt := at + mv
	if land_only and is_sea(nxt) and not is_sea(at):
		return true      # 前面是水：当作到了，另找去处
	p.lon = nxt.x
	p.lat = nxt.y
	return dist <= sp * st + 0.02


func _march(p: Dictionary, st: float) -> void:
	var to := str(p.b.to)
	if not Game.cities.has(to):
		remove(p)
		return
	# 打你的城：先在城外扎营三四天再攻，你在附近就来得及赶回去守
	if p.has("camp"):
		p.camp = float(p.camp) - st
		if float(p.camp) <= 0.0 or not Game.siege_waits(p):      # 日子到了；或你已进城、城已易手、两家罢兵
			remove(p)
			Game.army_arrive(p)
		return
	if Game.siege_waits(p) and pos_of(p).distance_to(city_pos(to)) < 0.34:
		p["camp"] = Game.rng.randf_range(3.0, 4.0)
		Game.siege_camped(p)
		return
	if _toward(p, city_pos(to), 1.0, st, false) and pos_of(p).distance_to(city_pos(to)) < 0.12:
		remove(p)
		Game.army_arrive(p)


# 你麾下调兵、赴任的队伍：沿己方城池一城一城地走；路上碰着敌军、山贼就得打一场
func _convoy_run(p: Dictionary, st: float) -> void:
	if str(p.get("tag", "")) == "tax":      # 收税的：不走城，直奔村子
		Game.taxman_run(p, st)
	else:
		var hop := str(p.hop)
		if not Game.cities.has(hop) or str(Game.cities[hop].f) != "player":
			Game.road_blocked(p)
			return
		if _toward(p, city_pos(hop), 1.0, st, false) and pos_of(p).distance_to(city_pos(hop)) < 0.12:
			Game.road_reached(p)
	if not alive(p):
		return
	var at := pos_of(p)
	for o in _threats:
		if float(o.cool) <= 0.0 and pos_of(o).distance_to(at) < CONTACT and alive(o):
			Game.road_clash(p, o)
			return


# 商队：沿路走向下一座城；敌对的强队靠近就绕着跑，被山贼截住就没了
func _trade_run(p: Dictionary, st: float, ppos: Vector2, outside: bool, pstr: float) -> void:
	var to := str(p.to)
	if not Game.cities.has(to):
		remove(p)
		return
	var at := pos_of(p)
	if outside and not hostile(p) and at.distance_to(ppos) < 0.4:
		return      # 你走到跟前了：停下等你搭话
	if outside and hostile(p) and at.distance_to(ppos) < SIGHT and strength(p) < pstr * 0.9:
		var away := (at - ppos).normalized()
		_toward(p, at + away * 1.5, 1.08, st)
		return
	if _toward(p, city_pos(to), 1.0, st, false) and pos_of(p).distance_to(city_pos(to)) < 0.15:
		# 到了：歇一歇，再去下一处
		var nxt: Array = Game.adj[to].filter(func(n): return n != str(p.home))
		if nxt.is_empty() or rng.randf() < 0.3:
			remove(p)
			return
		p.home = to
		p.to = nxt[rng.randi() % nxt.size()]
		return
	for o in parties:
		if o.kind == "bandit" and pos_of(o).distance_to(pos_of(p)) < CONTACT and strength(o) > strength(p):
			o.men = maxi(3, int(o.men) - int(int(p.men) * 0.3))
			remove(p)
			return


func _roam(p: Dictionary, st: float, ppos: Vector2, outside: bool, pstr: float) -> void:
	var at := pos_of(p)
	if outside and not hostile(p) and at.distance_to(ppos) < 0.4:
		return      # 你走到跟前了：停下等你搭话
	var sp := 1.0
	p.think = float(p.think) - st
	var chasing := false
	if outside and float(p.cool) <= 0.0 and hostile(p) and at.distance_to(ppos) < SIGHT:
		var ratio := strength(p) / maxf(1.0, pstr)
		if ratio > 1.1:
			p.tx = ppos.x
			p.ty = ppos.y
			chasing = true
		elif ratio < 0.6:
			var away := (at - ppos).normalized()
			p.tx = at.x + away.x * 1.5
			p.ty = at.y + away.y * 1.5
			chasing = true
			sp *= 0.95
	if not chasing and float(p.cool) <= 0.0 and hostile(p):      # 见了你家落单的调兵、赴任队伍，吃得下就扑上去
		for c in _convoys:
			if at.distance_to(pos_of(c)) < SIGHT * 0.7 and strength(p) > strength(c) * 1.1:
				p.tx = c.lon
				p.ty = c.lat
				chasing = true
				break
	if not chasing and float(p.think) <= 0.0:
		p.think = rng.randf_range(2.0, 5.0)
		var anchor := at
		if p.kind == "patrol" and Game.cities.has(str(p.home)):
			# 巡境：在本城与相邻的己方城之间来回
			var opts: Array = [str(p.home)]
			for n in Game.adj[str(p.home)]:
				if Game.cities[n].f == p.f:
					opts.append(n)
			anchor = city_pos(opts[rng.randi() % opts.size()])
		elif Game.cities.has(str(p.home)):
			anchor = city_pos(str(p.home))
		var t := anchor + Vector2(rng.randf_range(-1.2, 1.2), rng.randf_range(-1.0, 1.0))
		if not is_sea(t):
			p.tx = t.x
			p.ty = t.y
	if _toward(p, Vector2(float(p.tx), float(p.ty)), sp, st) and not chasing:
		p.think = minf(float(p.think), 0.6)
	# 巡逻队剿匪：碰上了按强弱了结
	if p.kind == "patrol":
		for o in parties:
			if o.kind == "bandit" and pos_of(o).distance_to(pos_of(p)) < CONTACT:
				if strength(p) >= strength(o):
					p.men = maxi(5, int(p.men) - int(int(o.men) * 0.3))
					remove(o)
				else:
					o.men = maxi(3, int(o.men) - int(int(p.men) * 0.3))
					rested[str(p.home)] = clock + 25.0
					remove(p)
				return


func _bandit_name(cul: String) -> Array:      # [名号, 是否骑马]
	match cul:
		"steppe", "xiyu":
			return ["马贼", true]
		"arab", "persia":
			return ["沙匪", true]
		"sea", "wa":
			return ["海寇", false]
		"north":
			return ["蛮兵", false]
	return [["山贼", "流寇", "山贼", "黄巾余党"][rng.randi() % 4] if Game.scenario == "sanguo" else ["山贼", "流寇"][rng.randi() % 2], false]


func _populate(ppos: Vector2) -> void:
	var near_cities: Array = []
	for c in Game.cities:
		if city_pos(c).distance_to(ppos) < BUBBLE:
			near_cities.append(c)
	var n_bandit := 0
	var n_caravan := 0
	var patrol_home := {}
	for p in parties.duplicate():
		if p.kind == "army" or p.kind == "convoy":
			continue
		if p.kind == "caravan":
			if pos_of(p).distance_to(ppos) > FAR:
				remove(p)
			else:
				n_caravan += 1
			continue
		if pos_of(p).distance_to(ppos) > FAR or (p.kind == "patrol" and not _patrol_valid(p)):
			remove(p)
			continue
		if p.kind == "bandit":
			n_bandit += 1
		else:
			patrol_home[str(p.home)] = true
	if near_cities.is_empty():
		return
	if n_bandit < 6:
		var c: String = near_cities[rng.randi() % near_cities.size()]
		var ang := rng.randf() * TAU
		var at := city_pos(c) + Vector2(cos(ang), sin(ang) * 0.85) * rng.randf_range(0.7, 1.6)
		if not is_sea(at) and at.distance_to(ppos) > 2.2:
			var mine: int = Game.party_men() if not Game.has_army() else Game.squad_size() + 1
			var men := clampi(rng.randi_range(4, 9) + int(mine * rng.randf_range(0.25, 1.0)), 4, 48)
			var nm: Array = _bandit_name(Game.culture_at(at.x, at.y))
			add("bandit", "", str(nm[0]), at, men, {"home": c, "mounted": nm[1], "vet": rng.randf_range(0.0, 1.5)})
	if n_caravan < 4:
		var c3: String = near_cities[rng.randi() % near_cities.size()]
		var f3 := str(Game.cities[c3].f)
		if Game.factions.has(f3) and not Game.adj[c3].is_empty() and city_pos(c3).distance_to(ppos) > 1.5:
			var dest: String = Game.adj[c3][rng.randi() % Game.adj[c3].size()]
			add("caravan", f3, "商队", city_pos(c3), rng.randi_range(10, 24), {"home": c3, "to": dest, "cargo": rng.randi_range(150, 420), "vet": 1.0})
	if patrol_home.size() < 7:
		var c2: String = near_cities[rng.randi() % near_cities.size()]
		var f := str(Game.cities[c2].f)
		if f != "player" and Game.factions.has(f) and not patrol_home.has(c2) and float(rested.get(c2, 0.0)) <= clock:
			var lead := ""
			for g in Game.city_gens(c2):
				if g != Game.lord_of(f):
					lead = g
					break
			if lead != "":
				var men2 := 18 + int(Game.cities[c2].size) * 8 + rng.randi_range(0, 12)
				add("patrol", f, lead, city_pos(c2) + Vector2(0.15, 0.1), men2,
					{"home": c2, "gens": [lead], "vet": Game.vet(c2), "mounted": int(Game.gens[lead].war) >= 80})


func _patrol_valid(p: Dictionary) -> bool:
	var h := str(p.home)
	if not Game.cities.has(h) or Game.cities[h].f != p.f:
		return false
	for g in p.gens:
		if not Game.gens.has(g) or Game.gens[g].f != p.f:
			return false
	return true


# ───────────── 存读 ─────────────

func dump() -> Dictionary:
	return {"parties": parties, "next_id": next_id, "clock": clock, "rested": rested}


func restore(d: Dictionary) -> void:
	reset()
	parties = d.get("parties", [])
	next_id = int(d.get("next_id", 1))
	clock = float(d.get("clock", 0.0))
	rested = d.get("rested", {})
	for p in parties:
		p.id = int(p.id)
		p.men = int(p.men)
		if p.has("b"):
			for k in ["att_troops", "def_troops", "player_side"]:
				if p.b.has(k):
					p.b[k] = int(p.b[k])
