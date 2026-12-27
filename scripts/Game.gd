extends Node
# 全局状态与战略层规则：时间、城池归属、AI 出兵、玩家成长、存档。

signal changed

const LEGACY_SAVE := "user://save.json"
const SLOTS := 6
var save_prefix := "user://save_"     # 自检时改到别处，免得覆盖玩家存档
var slot := 1                         # 当前存档栏位：每月自动存到这里
const SC = preload("res://scripts/Scenarios.gd")

var scenario := "sanguo"   # 当前剧本（年代）
var era := {}
var edges: Array = []      # 道路 [城, 城]
var regions: Array = []    # 地图上的地域名
var year := 190
var month := 1
var day := 1.0            # 月内第几天（1–30，带小数）；大地图上时间连续流逝
var factions := {}   # id -> {name, color}
var cities := {}     # 城名 -> {lon, lat, f, troops, size, cap}
var gens := {}       # 姓名 -> {f, city, war, lead}
var adj := {}        # 城名 -> [相邻城名]
var player := {}
var log_lines: Array = []
var notices: Array = []       # 需要弹窗告知玩家的消息
var pending_battle = null     # 等待玩家亲自上阵的战斗
var last_result = null
var _def_vet := 0.0             # 败退守军的训练度（并入别城时用）
var squad_note := ""             # 最近一战亲兵的伤亡与晋级（给战报用）
var wound_p := -1.0      # 测试用：倒下的人负伤（而不是阵亡）的几率；负数 = 按规则来
var last_losses: Array = [0, 0]   # 最近一战随军的 [阵亡, 负伤]
var last_captured: Array = []   # 最近一战俘获的敌将（给战报用）
var _downed: Array = []        # 本场被玩家亲手击破的敌将
var _border_cache := {}
var villages := {}      # 村名 -> {lon, lat, city, vol}
var trade_caravan := -1  # 正在同哪支商队做买卖（-1 = 没有）
var town_goto := ""      # 在城里走到某处、要打开的界面（走回地图界面时用）
var town_return := false # 关掉那个界面后回到城里
var autopilot := false        # 测试用：玩家由 AI 操控，不存档、不切场景
var rng := RandomNumberGenerator.new()
var font: SystemFont
var theme: Theme


func _ready() -> void:
	rng.randomize()
	font = SystemFont.new()
	font.font_names = PackedStringArray(["Hiragino Sans GB", "Heiti SC", "STHeiti", "Songti SC", "Noto Sans CJK SC", "Microsoft YaHei"])
	theme = Theme.new()
	theme.default_font = font
	theme.default_font_size = 18
	var styles := {
		"normal": [Color(0.2, 0.15, 0.1, 0.95), Color("#7a6238")],
		"hover": [Color(0.32, 0.23, 0.13, 0.98), Color("#d9b96a")],
		"pressed": [Color(0.45, 0.3, 0.14, 1.0), Color("#ffd98a")],
		"disabled": [Color(0.14, 0.12, 0.1, 0.7), Color("#4a4034")],
		"focus": [Color(0, 0, 0, 0), Color("#ffd98a")],
	}
	for k in styles:
		var sb := StyleBoxFlat.new()
		sb.bg_color = styles[k][0]
		sb.border_color = styles[k][1]
		sb.set_border_width_all(2 if k == "focus" else 1)
		sb.border_width_left = 4 if k != "focus" else 2
		sb.set_corner_radius_all(4)
		sb.content_margin_left = 12
		sb.content_margin_right = 10
		sb.content_margin_top = 5
		sb.content_margin_bottom = 5
		if k == "focus":
			sb.draw_center = false
		theme.set_stylebox(k, "Button", sb)
	theme.set_color("font_color", "Button", Color("#f0e6d0"))
	theme.set_color("font_hover_color", "Button", Color("#ffe9b0"))
	theme.set_color("font_pressed_color", "Button", Color.WHITE)
	theme.set_color("font_focus_color", "Button", Color("#ffe9b0"))
	theme.set_color("font_disabled_color", "Button", Color("#7a7062"))
	var sep := StyleBoxLine.new()
	sep.color = Color("#8a6d3b")
	sep.thickness = 1
	theme.set_stylebox("separator", "HSeparator", sep)
	# 滑杆：一条暗槽，走过的一段金色
	var tr := StyleBoxFlat.new()
	tr.bg_color = Color(0.2, 0.16, 0.12)
	tr.set_corner_radius_all(3)
	tr.content_margin_top = 3
	tr.content_margin_bottom = 3
	theme.set_stylebox("slider", "HSlider", tr)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#b08d4a")
	fill.set_corner_radius_all(3)
	theme.set_stylebox("grabber_area", "HSlider", fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", fill)
	_migrate_legacy()
	new_game()


func new_game(sid := "") -> void:
	if sid != "" and SC.ERAS.has(sid):
		scenario = sid
	era = SC.ERAS[scenario]
	year = int(era.year)
	month = int(era.month)
	regions = era.regions
	edges = era.edges.duplicate()
	factions.clear()
	cities.clear()
	gens.clear()
	adj.clear()
	log_lines.clear()
	notices.clear()
	pending_battle = null
	day = 1.0
	_border_cache.clear()
	World.reset()
	for f in era.factions:
		factions[f[0]] = {"name": f[0], "color": f[1], "lord": f[2], "capital": ""}
	for c in era.cities:
		var k := int(c[4])
		var size := 1
		if k >= 16:
			size = 3
		elif k >= 10:
			size = 2
		cities[c[0]] = {"lon": c[1], "lat": c[2], "f": c[3], "troops": k * 20, "size": size, "cap": k * 30 + 120, "vet": 0.6 * (size - 1)}
		adj[c[0]] = []
	for e in edges:
		adj[e[0]].append(e[1])
		adj[e[1]].append(e[0])
	for g in era.generals:
		gens[g[0]] = {"f": g[1], "city": g[2], "war": int(g[3]), "lead": int(g[4])}
	for f in factions:
		_fix_capital(f)
	player = {
		"name": "无名氏", "started": false, "f": "", "city": "", "gov": "",
		"rank": 0, "merit": 0, "war": 30, "hp": 100, "gold": 50, "kills": 0,
		"hegemon": false, "unified": false,
		"items": DB.START_ITEMS.duplicate(), "eq": {"w1": "iron_dao", "w2": "wood_spear", "w3": "wood_shield", "w4": "", "head": "head_wrap", "armor": "", "boots": "straw_shoes", "horse": ""},
		"squad": [], "explored": {}, "diplo": {},
		"pos": [], "in_city": true, "army": {}, "village": "", "goods": {}, "face": [], "lead": 10, "troop_v": 2,
	}
	_make_villages()
	_assign_fiefs()
	_war_init()


# ───────────── 手柄（兼容 Joy-Con 左右分开成两个设备的情况）─────────────

func _is_right_joycon(d: int) -> bool:
	var n := Input.get_joy_name(d)
	return Input.get_connected_joypads().size() > 1 and (n.contains("(R)") or n.contains("Right"))


# stick: 0 = 移动（左摇杆），1 = 视角（右摇杆）
func joy_stick(stick: int) -> Vector2:
	var out := Vector2.ZERO
	for d in Input.get_connected_joypads():
		var l := Vector2(Input.get_joy_axis(d, JOY_AXIS_LEFT_X), Input.get_joy_axis(d, JOY_AXIS_LEFT_Y))
		var r := Vector2(Input.get_joy_axis(d, JOY_AXIS_RIGHT_X), Input.get_joy_axis(d, JOY_AXIS_RIGHT_Y))
		if _is_right_joycon(d):   # 单独的右 Joy-Con：它唯一的摇杆当作视角
			r = r if r.length() > l.length() else l
			l = Vector2.ZERO
		var v := l if stick == 0 else r
		if v.length() > out.length():
			out = v
	return out if out.length() > 0.2 else Vector2.ZERO


func joy_btn(buttons: Array) -> bool:
	for d in Input.get_connected_joypads():
		for bt in buttons:
			if Input.is_joy_button_pressed(d, bt):
				return true
	return false


func joy_trigger(axis: int) -> bool:
	for d in Input.get_connected_joypads():
		if Input.get_joy_axis(d, axis) > 0.4:
			return true
	return false


func joy_names() -> String:
	var a: Array = []
	for d in Input.get_connected_joypads():
		a.append(Input.get_joy_name(d))
	return "、".join(a) if not a.is_empty() else Lang.t("未检测到")


# ───────────── 查询 ─────────────

func fname(f: String) -> String:
	if f == "":
		return Lang.t("在野")
	if factions.has(f):
		return factions[f].name
	return f


# 势力的君主姓名（旧存档里势力名就是君主名）
func lord_of(f: String) -> String:
	if factions.has(f):
		return str(factions[f].get("lord", f))
	return f


# 国都 = 君主所在的城
func capital_of(f: String) -> String:
	if factions.has(f):
		return str(factions[f].get("capital", ""))
	return ""


func is_capital(c: String) -> bool:
	return cities.has(c) and capital_of(str(cities[c].f)) == c


# 可以定都的城：手中规模最大的那一档（只有一座城时就是它）
func capital_choices(f: String) -> Array:
	var top := 0
	for c in faction_cities(f):
		top = maxi(top, int(cities[c].size))
	var out: Array = []
	for c in faction_cities(f):
		if int(cities[c].size) == top:
			out.append(c)
	return out


# 从可定都的城里挑兵力最多的一座
func _best_capital(f: String) -> String:
	var best := ""
	for c in capital_choices(f):
		if best == "" or int(cities[c].troops) > int(cities[best].troops):
			best = c
	return best


# 君主亲自指定国都（迁都）
func act_move_capital(c: String) -> String:
	if not is_lord():
		return Lang.t("只有君主可以定都。")
	if not cities.has(c) or cities[c].f != "player":
		return Lang.t("%s不在你手中。") % c
	if capital_of("player") == c:
		return Lang.t("%s已是国都。") % c
	if not capital_choices("player").has(c):
		return Lang.t("国都只能设在最大的城池里（%s）。") % "、".join(capital_choices("player"))
	var old := capital_of("player")
	factions["player"]["capital"] = c
	player.city = c
	add_log(Lang.t("%s 自%s迁都%s。") % [player.name, old, c])
	notices.append(Lang.t("【迁都】\n\n你将国都自%s迁至【%s】，銮驾随行。") % [old, c])
	spend(5)
	return ""


# 国都缺失或已不在手中时重新确定：君主所在城优先，否则在最大的城里取兵力最多的一座
func _fix_capital(f: String) -> void:
	var cur := capital_of(f)
	if cur != "" and cities.has(cur) and cities[cur].f == f:
		return
	var lord := lord_of(f)
	var best := ""
	if gens.has(lord) and gens[lord].f == f and cities.has(gens[lord].city) and cities[gens[lord].city].f == f:
		best = gens[lord].city
	else:
		best = _best_capital(f)
	factions[f]["capital"] = best


func year_text() -> String:
	return (Lang.t("前%d年") % -year) if year < 0 else (Lang.t("%d年") % year)


# 帅旗的样子：{text, bg, fg, shape}
func emblem(f: String) -> Dictionary:
	if DB.EMBLEMS.has(f):
		var e: Array = DB.EMBLEMS[f]
		return {"text": e[0], "bg": Color(str(e[1])), "fg": Color(str(e[2])), "shape": e[3]}
	var nm := fname(f)
	if f == "player":
		nm = str(player.name)
	var bg := fcolor(f)
	return {"text": Lang.fix(nm).substr(0, 1), "bg": bg, "fg": Color("#1a1a1a") if bg.get_luminance() > 0.55 else Color("#f6f0dc"), "shape": ""}


func fcolor(f: String) -> Color:
	if factions.has(f):
		return Color(str(factions[f].color))
	return Color("#6b5a45")


func is_lord() -> bool:
	return player.f == "player"


func is_gov() -> bool:
	return player.gov != ""


func rank_name() -> String:
	if is_lord():
		return Lang.t("霸主") if player.hegemon else Lang.t("诸侯")
	if is_gov():
		return Lang.t("%s太守") % player.gov
	return DB.RANKS[int(player.rank)][0]


# 亲兵的上限跟着军衔走；实有多少要自己花钱招
func squad_size() -> int:
	return player.squad.size()


# 能上阵的人在名册里的位置（负伤的要养好了才上得了阵）
func fit_idx() -> Array:
	squad()
	var out: Array = []
	for i in player.squad.size():
		if float(player.squad[i].get("w", 0.0)) <= 0.0:
			out.append(i)
	return out


func fit_size() -> int:
	return fit_idx().size()


func wounded_size() -> int:
	return squad_size() - fit_size()


# 养伤：在城里、村里好得快一倍
func _heal(days: float) -> void:
	var k := (2.0 if player.get("in_city", false) else 1.0) * (1.0 + sk("treat") * 0.2)
	if player.started and int(player.hp) < 100:      # 你自己的体力：路上一天回 3 点，在城里、村里一天回 10 点
		player["hp_acc"] = float(player.get("hp_acc", 0.0)) + days * (10.0 if player.get("in_city", false) else 3.0)
		var whole := int(player.hp_acc)
		if whole > 0:
			player.hp_acc = float(player.hp_acc) - whole
			player.hp = mini(100, int(player.hp) + whole)
	for e in player.squad:
		if float(e.get("w", 0.0)) > 0.0:
			e["w"] = maxf(0.0, float(e.w) - days * k)
	for c in player.get("companions", []):
		if float(c.get("w", 0.0)) > 0.0:
			c["w"] = maxf(0.0, float(c.w) - days * k)


func squad_cap() -> int:
	var n: int = int(player.get("lead", 10)) * 10 + sk("prestige") * 5      # 统率一点，多带十人；威望每级再多五人
	if is_lord():
		n += 100
	elif is_gov():
		n += 50
	return mini(n, 1100)


func can_lead() -> bool:
	return is_lord() or is_gov() or int(player.rank) >= DB.LEAD_RANK


func faction_cities(f: String) -> Array:
	var out: Array = []
	for c in cities:
		if cities[c].f == f:
			out.append(c)
	return out


func city_gens(c: String) -> Array:
	var out: Array = []
	for g in gens:
		if gens[g].city == c and gens[g].f == cities[c].f and not gens[g].get("road", false):      # 正在路上的不算城里的人
			out.append(g)
	out.sort_custom(func(a, b): return int(gens[a].lead) > int(gens[b].lead))
	return out


func best_lead(names: Array) -> int:
	var best := 40
	for g in names:
		if gens.has(g):
			best = maxi(best, int(gens[g].lead))
	return best


func add_log(s: String) -> void:
	log_lines.append(Lang.t("%s%d月　%s") % [year_text(), month, s])
	while log_lines.size() > 60:
		log_lines.pop_front()


# ───────────── 物品与兵种 ─────────────

func item(id: String) -> Dictionary:
	return DB.ITEMS.get(id, {})


func item_name(id: String) -> String:
	return str(item(id).get("name", Lang.t("无")))


# 一件兵器的数值：底子 × 品质
func wstats(id: String) -> Dictionary:
	var it := item(id)
	var base: Dictionary = DB.WEAPON_BASE.get(str(it.get("w", "dao")), DB.WEAPON_BASE["dao"])
	var k := 1.0 + float(it.get("atk", 0.0))
	return {"cut": roundi(int(base.cut) * k), "prc": roundi(int(base.prc) * k), "spd": int(base.spd) + int(it.get("t", 0)) * 2,
		"len": int(base.len), "wt": float(base.wt)}


# 护甲值：头盔、胫甲直接写在物品上，身甲由减伤折算
func item_arm(id: String) -> int:
	var it := item(id)
	if it.has("arm"):
		return int(it.arm)
	return roundi(float(it.get("def", 0.0)) * 200.0)


func item_wt(id: String) -> float:
	var it := item(id)
	match str(it.get("slot", "")):
		"weapon":
			return float(wstats(id).wt)
		"armor":
			return 3.0 + int(it.t) * 3.5 if item_arm(id) > 5 else 1.0
		"horse":
			return 0.0
	return float(it.get("wt", 1.0))


# 身上三处的护甲值
func armor_total() -> Dictionary:
	var eq: Dictionary = player.eq
	return {"head": item_arm(str(eq.get("head", ""))), "body": item_arm(str(eq.get("armor", ""))), "legs": item_arm(str(eq.get("boots", "")))}


func load_weight() -> float:
	var w := 0.0
	for k in player.eq:
		if str(player.eq[k]) != "":
			w += item_wt(str(player.eq[k]))
	return w


# 负重对脚力的影响：12 以内不碍事，再重每 5 慢约 2%，最多慢两成
func enc_mult() -> float:
	return 1.0 - clampf((load_weight() - 12.0) / 250.0, 0.0, 0.2)


func item_desc(id: String) -> String:
	var it := item(id)
	match str(it.get("slot", "")):
		"weapon":
			var ws := wstats(id)
			if str(it.w) == "bow":
				return Lang.t("%s　箭伤 %d　重 %.1f") % [DB.WEAPON_CN[it.w], int(ws.prc), float(ws.wt)]
			return Lang.t("%s　斩 %d 刺 %d　速 %d　长 %d") % [DB.WEAPON_CN[it.w], int(ws.cut), int(ws.prc), int(ws.spd), int(ws.len)]
		"armor":
			return Lang.t("身甲　护身 %d　生命+%d　重 %.1f") % [item_arm(id), int(it.hp), item_wt(id)]
		"head":
			return Lang.t("头盔　护头 %d　重 %.1f") % [item_arm(id), item_wt(id)]
		"boots":
			return Lang.t("胫甲　护腿 %d　重 %.1f") % [item_arm(id), item_wt(id)]
		"shield":
			return Lang.t("盾　举盾挡下 %d%%　重 %.1f") % [roundi((1.0 - float(it.blk)) * 100.0), item_wt(id)]
		"arrows":
			return Lang.t("箭　%d 支　箭伤+%d%%") % [int(it.n), roundi(float(it.atk) * 100.0)]
		"horse":
			return Lang.t("坐骑　速度+%d%%") % roundi((float(it.spd) - 1.0) * 100.0)
	return ""


func has_item(id: String) -> bool:
	return player.items.has(id)


# 获得物品，返回一句说明；已有的折成军资
func add_item(id: String) -> String:
	var it := item(id)
	if it.is_empty():
		return ""
	var tier: String = DB.TIER_NAMES[int(it.t)]
	if has_item(id):
		var g: int = DB.TIER_GOLD[int(it.t)]
		player.gold = int(player.gold) + g
		return Lang.t("【%s】（已有，折军资 %d）") % [it.name, g]
	player.items.append(id)
	# 空着的栏位自动装上
	var eq: Dictionary = player.eq
	if DB.HAND_SLOTS.has(it.slot):
		for k in DB.WSLOTS:
			if str(eq.get(k, "")) == "":
				eq[k] = id
				break
	elif str(eq.get(it.slot, "")) == "":
		eq[it.slot] = id
	return "【%s】（%s · %s）" % [it.name, tier, item_desc(id)]


# 行囊里点一下物品：兵器、弓、箭、盾 放进四格兵器栏的空位（满了就顶掉第一格）/ 取下；盔甲、坐骑 装上 / 卸下
func equip_press(id: String) -> void:
	var it := item(id)
	if it.is_empty() or not has_item(id):
		return
	var eq: Dictionary = player.eq
	if DB.HAND_SLOTS.has(it.slot):
		var at := ""
		var free := ""
		for k in DB.WSLOTS:
			if str(eq.get(k, "")) == id:
				at = k
			elif str(eq.get(k, "")) == "" and free == "":
				free = k
		if at != "":
			eq[at] = ""
		else:
			eq[free if free != "" else "w1"] = id
	else:
		eq[it.slot] = "" if str(eq.get(it.slot, "")) == id else id
	changed.emit()


func sell_price(id: String) -> int:
	return int(DB.TIER_GOLD[int(item(id).get("t", 0))])


# 卖掉一件物品：装备着的先卸下，返回得到的军资（0 表示没有这件东西）
func sell_item(id: String) -> int:
	if not has_item(id):
		return 0
	var eq: Dictionary = player.eq
	for k in eq:
		if str(eq[k]) == id:
			eq[k] = ""
	player.items.erase(id)
	var g := sell_price(id)
	player.gold = int(player.gold) + g
	add_log(Lang.t("你卖掉了%s，得军资 %d。") % [item_name(id), g])
	changed.emit()
	return g


func eq_tag(id: String) -> String:
	var eq: Dictionary = player.eq
	for i in DB.WSLOTS.size():
		if str(eq.get(DB.WSLOTS[i], "")) == id:
			return Lang.t("第%d格") % (i + 1)
	if str(eq.get("horse", "")) == id:
		return Lang.t("已骑")
	for k in ["head", "armor", "boots"]:
		if str(eq.get(k, "")) == id:
			return Lang.t("已穿")
	return ""


# 一件身甲穿在身上是什么样式
func armor_look(id: String) -> Dictionary:
	var a: int = item_arm(id)
	if id == "" or a <= 5:
		return {"chest": "none", "sh": "none"}
	if a <= 12:
		return {"chest": "leather", "sh": "none"}
	if a <= 26:
		return {"chest": "mirror", "sh": "ball"}
	if a <= 36:
		return {"chest": "scale", "sh": "ball"}
	return {"chest": "mirror2", "sh": "big"}


# 玩家身上的头盔、身甲换算成模型的样式（战场、大地图、城里的人物都用）
func player_gear() -> Dictionary:
	var eq: Dictionary = player.eq
	var g := {}
	var hd: Dictionary = item(str(eq.get("head", "")))
	g["helm_g"] = str(hd.get("look", "none")) if not hd.is_empty() else "none"
	if hd.has("tint"):
		g["helm_tint"] = str(hd.tint)
	var bd := str(eq.get("armor", ""))
	g.merge(armor_look(bd), true)
	if item(bd).has("tint"):
		g["tint"] = str(item(bd).tint)
	var bt: int = item_arm(str(eq.get("boots", "")))
	g["shin"] = "iron" if bt >= 20 else ("leather" if bt >= 8 else "cloth")
	return g


# 把一件东西放进指定的栏位（拖拽用）：兵器栏之间互换，别的栏位只收对应的物品
func equip_to(id: String, k: String) -> bool:
	var it := item(id)
	if it.is_empty() or not has_item(id):
		return false
	var eq: Dictionary = player.eq
	var hand: bool = DB.HAND_SLOTS.has(it.slot)
	if hand != DB.WSLOTS.has(k) or (not hand and k != str(it.slot)):
		return false
	var old_k := ""
	for kk in eq:
		if str(eq[kk]) == id:
			old_k = kk
	var displaced := str(eq.get(k, ""))
	eq[k] = id
	if old_k != "" and old_k != k:
		eq[old_k] = displaced
	changed.emit()
	return true


func unequip(id: String) -> void:
	for kk in player.eq:
		if str(player.eq[kk]) == id:
			player.eq[kk] = ""
	changed.emit()


func buy_price(id: String) -> int:
	return int(DB.TIER_BUY[int(item(id).get("t", 0))])


# 这座城本月市集上的货：按城的大小定数量与成色，每月一换
func market(c: String) -> Array:
	if not cities.has(c):
		return []
	var r := RandomNumberGenerator.new()
	r.seed = hash("%s|%d|%s" % [c, year * 12 + month, scenario])
	var size := int(cities[c].size)
	var pool: Array = []
	for id in DB.ITEMS:
		var it: Dictionary = DB.ITEMS[id]
		if int(it.t) > mini(size, 2) or not _signature_free(id):
			continue
		pool.append(id)
	pool.sort()
	var out: Array = []
	var want := 5 + size * 2
	var guard := 0
	while out.size() < want and guard < 200 and not pool.is_empty():
		guard += 1
		var id2: String = pool[r.randi() % pool.size()]
		if not out.has(id2) and (int(DB.ITEMS[id2].t) < 2 or r.randf() < 0.5):
			out.append(id2)
	if size >= 3 and r.randf() < 0.25:      # 大城偶有神兵流出
		var tops: Array = []
		for id3 in DB.ITEMS:
			if int(DB.ITEMS[id3].t) == 3 and _signature_free(id3):
				tops.append(id3)
		tops.sort()
		if not tops.is_empty():
			out.append(tops[r.randi() % tops.size()])
	return out.filter(func(x): return not has_item(x))


func act_buy(id: String) -> String:
	if not player.get("in_city", false) or not market(str(player.city)).has(id):
		return Lang.t("市集上没有这件东西。")
	if has_item(id):
		return Lang.t("你已有一件%s。") % item_name(id)
	var cost := buy_price(id)
	if int(player.gold) < cost:
		return Lang.t("军资不足（%s 要价 %d）。") % [item_name(id), cost]
	player.gold = int(player.gold) - cost
	add_item(id)
	add_log(Lang.t("你在%s的市集买下%s。") % [player.city, item_name(id)])
	save_game()
	changed.emit()
	return ""


# 上阵时可轮换的兵器（至少有一把）：四格里的刀枪戟与弓；弓得另有一格装着箭才算数
func weapon_slots() -> Array:
	var out: Array = []
	for k in DB.WSLOTS:
		var id := str(player.eq.get(k, ""))
		if id == "" or not DB.ITEMS.has(id) or out.has(id) or DB.ITEMS[id].slot != "weapon":
			continue
		if str(DB.ITEMS[id].w) == "bow" and arrows_total() <= 0:
			continue
		out.append(id)
	if out.is_empty():
		out.append("iron_dao")
	return out


func hand_names() -> String:
	var a: Array = []
	for k in DB.WSLOTS:
		if str(player.eq.get(k, "")) != "":
			a.append(item_name(str(player.eq[k])))
	return "、".join(a) if not a.is_empty() else Lang.t("无")


# 兵器栏里的盾（没有则为 ""）
func shield_id() -> String:
	for k in DB.WSLOTS:
		var id := str(player.eq.get(k, ""))
		if id != "" and str(item(id).get("slot", "")) == "shield":
			return id
	return ""


# 带上阵的箭：支数与箭伤加成
func arrows_total() -> int:
	var n := 0
	for k in DB.WSLOTS:
		var it := item(str(player.eq.get(k, "")))
		if str(it.get("slot", "")) == "arrows":
			n += int(it.n)
	return n


func arrow_atk() -> float:
	var best := 0.0
	for k in DB.WSLOTS:
		var it := item(str(player.eq.get(k, "")))
		if str(it.get("slot", "")) == "arrows":
			best = maxf(best, float(it.atk))
	return best


func _signature_free(id: String) -> bool:
	for tbl in [DB.GENERAL_ITEMS, DB.GENERAL_HORSES]:
		for g in tbl:
			if tbl[g] == id and gens.has(g):
				return false
	return true


# 随机挑一件尚未拥有的物品。wtype 仅对兵器有效（"" 不限）；名将随身之物只在其人不在世时才会流落民间
func random_item(slot: String, wtype: String, t_min: int, t_max: int) -> String:
	var pool: Array = []
	for id in DB.ITEMS:
		var it: Dictionary = DB.ITEMS[id]
		if slot != "" and it.slot != slot:
			continue
		if int(it.t) < t_min or int(it.t) > t_max or has_item(id):
			continue
		if it.slot == "weapon" and wtype != "" and it.w != wtype:
			continue
		if not _signature_free(id):
			continue
		pool.append(id)
	if pool.is_empty():
		return ""
	return pool[rng.randi() % pool.size()]


# ───────────── 军队的训练度：城里那支兵的平均水平，打仗会涨，补新兵会被冲淡 ─────────────

func vet(c: String) -> float:
	return float(cities[c].get("vet", 0.0)) if cities.has(c) else 0.0


func vet_name(v: float) -> String:
	return DB.VET_NAMES[clampi(roundi(v), 0, 5)]


# 往城里并入 n 名训练度为 v 的兵
func _merge_troops(c: String, n: int, v: float) -> void:
	var t := int(cities[c].troops)
	if t + n > 0:
		cities[c]["vet"] = clampf((vet(c) * t + v * n) / float(t + n), 0.0, 5.0)
	cities[c].troops = t + n


func act_train_city() -> String:
	var c: String = player.city
	if not (is_lord() or is_gov()) or cities[c].f != player.f:
		return Lang.t("你无权在此练兵。")
	if int(player.gold) < 100:
		return Lang.t("军资不足（操练守军需 100 金）。")
	if vet(c) >= 3.0:
		return Lang.t("%s的守军已是%s，再练也练不上去了，得靠实战。") % [c, vet_name(vet(c))]
	player.gold = int(player.gold) - 100
	cities[c]["vet"] = minf(3.0, vet(c) + 0.35)
	add_log(Lang.t("你在%s操练守军。") % c)
	notices.append(Lang.t("【练兵】\n\n%s守军操练两天，如今是：%s（%.1f）。") % [c, vet_name(vet(c)), vet(c)])
	spend(2)
	return ""


# ───────────── 亲兵名册：每个兵各有兵种、经验、等级 ─────────────

const SQUAD_PATTERN := ["dao", "spear", "bow", "dao", "spear", "cav"]
const SURNAMES := "王李张刘陈杨赵黄周吴徐孙胡朱高林何郭马罗梁宋郑谢韩唐冯于董萧程曹袁邓许傅沈曾彭吕苏卢蒋蔡贾丁魏薛叶阎余潘杜戴夏钟汪田任姜范方石姚谭廖邹熊金陆郝孔白崔康毛邱秦江史顾侯邵孟龙万段雷钱汤尹黎易常武乔贺赖龚文"
const GIVEN := ["大", "二", "三", "四", "五", "六", "七", "八", "九", "十", "虎", "豹", "彪", "勇", "猛", "刚", "强", "山", "石", "铁", "牛", "柱", "栓", "福", "禄", "贵", "旺", "安", "平", "顺", "狗儿", "铁柱", "石头", "大牛", "二虎", "阿福", "长庚", "黑子", "老六", "小乙", "满仓", "得胜"]


func level_of(xp: int) -> int:
	var lv := 0
	for i in DB.TROOP_XP.size():
		if xp >= int(DB.TROOP_XP[i]):
			lv = i
	return lv


func _recruit(i: int, k := "") -> Dictionary:
	if k == "":
		k = SQUAD_PATTERN[i % SQUAD_PATTERN.size()]
	var e := {"k": k, "xp": 0, "kills": 0, "name": SURNAMES[rng.randi() % SURNAMES.length()] + GIVEN[rng.randi() % GIVEN.size()]}
	if player.get("started", false):      # 记下是哪里人：各地有各地的看家兵种
		var at: Vector2 = World.player_pos()
		e["cul"] = culture_at(at.x, at.y)
	return e


# 一名亲兵眼下算几级：经验够升三级、却还没定走哪条路线的，停在二级等你发话
func elv(e: Dictionary) -> int:
	var lv := level_of(int(e.xp))
	return lv if (lv < 3 or e.has("br")) else 2


func ebr(e: Dictionary) -> int:
	return int(e.get("br", 0))


# 经验已够、等你在“部曲”里选路线的
func pending(e: Dictionary) -> bool:
	return level_of(int(e.xp)) >= 3 and not e.has("br")


func pending_count(k := "") -> int:
	var n := 0
	for e in player.squad:
		if pending(e) and (k == "" or str(e.k) == k):
			n += 1
	return n


# 某地某兵种的谱系：{"base": [一级, 二级], "routes": [[路线键, [三级, 四级, 五级]], [..]]}
var _tree_cache := {}

func tree(cul: String, k: String) -> Dictionary:
	if not DB.CULT_TREE.has(cul):
		cul = "han"
	var ck := cul + ":" + k
	if not _tree_cache.has(ck):
		var parts: PackedStringArray = str(DB.CULT_TREE[cul][k]).split("|")
		var routes: Array = []
		for i in range(1, parts.size()):
			var kv: PackedStringArray = parts[i].split(":")
			routes.append([kv[0], Array(kv[1].split(","))])
		_tree_cache[ck] = {"base": Array(parts[0].split(",")), "routes": routes}
	return _tree_cache[ck]


func ecul(e: Dictionary) -> String:
	var c := str(e.get("cul", "han"))
	return c if DB.CULT_TREE.has(c) else "han"


# 这条路线的键（a / b / c）和名字
func route_key(cul: String, k: String, br: int) -> String:
	return str(tree(cul, k).routes[clampi(br, 0, 1)][0])


func route_name(cul: String, k: String, br: int) -> String:
	return str(DB.ROUTES[k][route_key(cul, k, br)][0])


# 给一批经验已够的亲兵定路线：br = 0 / 1，n < 0 = 这一栏所有待晋升的（先升资历老的）
func act_promote(k: String, br: int, n := -1, cul := "") -> String:
	var list: Array = player.squad.filter(func(e): return str(e.k) == k and pending(e) and (cul == "" or ecul(e) == cul))
	list.sort_custom(func(a, b): return int(a.xp) > int(b.xp))
	if list.is_empty():
		return Lang.t("没有等着晋升的%s。") % DB.TROOPS[k]
	var done := 0
	var c0 := ecul(list[0])
	for e in list:
		if n >= 0 and done >= n:
			break
		e["br"] = br
		done += 1
	changed.emit()
	return Lang.t("%d 名%s走【%s】路线，晋为%s。") % [done, DB.TROOPS[k], route_name(c0, k, br), troop_title(k, 3, br, c0)]


# 某地某兵种某一级叫什么（三级起看走的是哪条路线）
func troop_title(k: String, lv: int, br := 0, cul := "han") -> String:
	lv = clampi(lv, 0, 5)
	if lv == 0:
		return str(DB.TROOP_TREE[k][0][0])
	var t := tree(cul, k)
	if lv <= 2:
		return str(t.base[lv - 1])
	return str(t.routes[clampi(br, 0, 1)][1][lv - 3])


func troop_perk(k: String, lv: int, br := 0, cul := "han") -> String:
	lv = clampi(lv, 0, 5)
	if lv <= 2:
		return str(DB.TROOP_TREE[k][lv][1])
	return str(DB.ROUTES[k][route_key(cul, k, br)][1][lv - 3])


# 此地的看家兵种（没有则空数组）
func elite_here() -> Array:
	return DB.CULT_ELITE.get(cul_here(), [])


# 你眼下所在的地方算哪一地（在这里招的兵就是这一地的谱系）
func cul_here() -> String:
	var at: Vector2 = World.player_pos()
	var c := culture_at(at.x, at.y)
	return c if DB.CULT_TREE.has(c) else "han"


# 名册：超出军衔上限时裁掉资历最浅的（不会自动补人）
func squad() -> Array:
	var sq: Array = player.squad
	var want := squad_cap()
	while sq.size() > want:
		var worst := 0
		for i in sq.size():
			if int(sq[i].xp) < int(sq[worst].xp):
				worst = i
		sq.remove_at(worst)
	return sq


# 白给 n 名新兵（开局的同乡、主公在你升迁时拨给的兵）；n < 0 表示补满
func grant_squad(n := -1) -> int:
	var sq: Array = squad()
	var got := 0
	while sq.size() < squad_cap() and (n < 0 or got < n):
		sq.append(_recruit(sq.size()))
		got += 1
	return got


# 统率见长：带兵打了胜仗，或研习兵法
func gain_lead(n: int) -> void:
	player["lead"] = mini(100, int(player.get("lead", 10)) + n)


func act_study() -> String:
	if int(player.hp) < 20:
		return Lang.t("体力不支，先休整几日吧。")
	player.hp = int(player.hp) - 10
	var l := int(player.get("lead", 10))
	var gain := 0
	if l < 30:
		gain = 2
	elif l < 50 or rng.randf() < (105.0 - l) / 70.0:
		gain = 1
	gain_lead(gain)
	if gain > 0:
		add_log(Lang.t("你研习兵法，统率升至 %d（可带 %d 人）。") % [int(player.lead), squad_cap()])
	else:
		add_log(Lang.t("你研习三日，未有寸进——纸上得来终觉浅，还得多带兵打仗。"))
	spend(1)
	return ""


# 从本城守军里抽调人手随军 / 把随军的人留下守城（君主、太守在自己的城里）
func act_draw(n: int) -> String:
	var c: String = player.city
	if not (is_lord() or (is_gov() and player.gov == c)) or cities[c].f != player.f or in_village() or not player.get("in_city", false):
		return Lang.t("只有在自己做主的城里才能调动守军。")
	n = mini(n, mini(squad_cap() - squad_size(), int(cities[c].troops) - 10))
	if n <= 0:
		return Lang.t("随军已满，或守军太少，抽不出人。")
	cities[c].troops = int(cities[c].troops) - n
	var xp := int(DB.TROOP_XP[clampi(roundi(vet(c)), 0, 5)])
	for i in n:
		var e := _recruit(player.squad.size())
		e.xp = xp
		if level_of(xp) >= 3:
			e["br"] = 0      # 守军里的老兵早有定型
		player.squad.append(e)
	add_log(Lang.t("你从%s守军抽调 %d 人随军。") % [c, n])
	changed.emit()
	return ""


func act_leave_men(n: int) -> String:
	var c: String = player.city
	if not (is_lord() or (is_gov() and player.gov == c)) or cities[c].f != player.f or in_village() or not player.get("in_city", false):
		return Lang.t("只有在自己做主的城里才能留兵驻守。")
	n = mini(n, squad_size())
	if n <= 0:
		return Lang.t("你身边没有兵可留。")
	var sq: Array = player.squad
	var lv_sum := 0.0
	for i in n:      # 先留资历浅的
		var worst := 0
		for j in sq.size():
			if int(sq[j].xp) < int(sq[worst].xp):
				worst = j
		lv_sum += elv(sq[worst])
		sq.remove_at(worst)
	_merge_troops(c, n, lv_sum / n)
	add_log(Lang.t("你留下 %d 人驻守%s。") % [n, c])
	changed.emit()
	return ""


# 这座城（或这个村）眼下有多少人肯应募
func volunteers(place := "") -> int:
	var v: String = str(player.get("village", "")) if place == "" else ""
	if v != "" and villages.has(v):
		return int(villages[v].get("vol", 20))
	var c: String = player.city if place == "" else place
	return int(cities[c].get("vol", 10 + int(cities[c].size) * 10)) if cities.has(c) else 0


func hire_cost(k: String) -> int:
	var cost := int(DB.HIRE_COST[k])
	if str(player.get("village", "")) != "":
		cost = int(cost * 0.8)      # 乡下便宜
	return cost


# 花钱招一名新兵
# 花钱招新兵：一次招 n 名（人不够、钱不够、带不了那么多时，能招几个算几个）
func act_hire(k: String, n := 1) -> String:
	if not player.get("in_city", false):
		return Lang.t("须在城中或村里招募。")
	if squad_size() >= squad_cap():
		return Lang.t("随军已满 %d 人（统率高了才能多带）。") % squad_cap()
	if volunteers() <= 0:
		return Lang.t("这里眼下没有人肯应募了，下月再来，或去别处看看。")
	var cost := hire_cost(k)
	if int(player.gold) < cost:
		return Lang.t("军资不足（招一名%s要 %d 金）。") % [DB.TROOPS[k], cost]
	n = mini(mini(n, volunteers()), mini(squad_cap() - squad_size(), int(player.gold) / cost))
	player.gold = int(player.gold) - cost * n
	var v := str(player.get("village", ""))
	if v != "" and villages.has(v):
		villages[v]["vol"] = volunteers() - n
	else:
		cities[player.city]["vol"] = volunteers() - n
	for i in n:
		player.squad.append(_recruit(player.squad.size(), k))
	changed.emit()
	return ""


func soldier_rank(e: Dictionary) -> String:
	return troop_title(str(e.k), elv(e), ebr(e), ecul(e))


# 战后结算每个上阵亲兵：阵亡的从名册上除名（要补人得花钱再招），活下来的按各自斩获得经验
# res: [{i 名册序号, alive, kills}]
func apply_squad(res: Array, won: bool) -> void:
	var sq: Array = player.squad
	var gone: Array = []
	var ups: Array = []
	var hurt := 0
	var ready := 0      # 这一仗打完经验刚够、等你选路线的
	for it in res:
		var i := int(it.i)
		if i < 0 or i >= sq.size():
			continue
		var e: Dictionary = sq[i]
		if not it.alive:
			# 倒下的不都是死了：一部分只是负伤，养些日子还能上阵（打赢了才来得及把人抬回来）
			if rng.randf() < (wound_p if wound_p >= 0.0 else (0.55 if won else 0.25) + sk("surgery") * 0.04):
				e["w"] = float(rng.randi_range(4, 9))
				hurt += 1
				continue
			gone.append(i)
			if elv(e) >= 2:
				add_log(Lang.t("%s%s战死。") % [soldier_rank(e), e.name])
			continue
		var before := elv(e)
		var was_pending := pending(e)
		e.xp = int(e.xp) + 4 + int(it.kills) * 6 + (3 if won else 0) + sk("train")
		e.kills = int(e.get("kills", 0)) + int(it.kills)
		var after := elv(e)
		if after > before:
			ups.append("%s→%s" % [e.name, troop_title(str(e.k), after, ebr(e), ecul(e))])
		if pending(e) and not was_pending:
			ready += 1
	gone.sort()
	gone.reverse()
	for i in gone:
		sq.remove_at(i)
	last_losses = [gone.size(), hurt]
	var parts: Array = []
	if not gone.is_empty() or hurt > 0:
		parts.append(Lang.t("阵亡 %d 人，负伤 %d 人，余 %d 人") % [gone.size(), hurt, sq.size()])
	if not ups.is_empty():
		parts.append(Lang.t("晋级 %d 人：%s%s") % [ups.size(), "、".join(ups.slice(0, 4)), Lang.t(" 等") if ups.size() > 4 else ""])
	if ready > 0:
		parts.append(Lang.t("%d 人可晋升三级——到“部曲”里选路线") % ready)
	if not parts.is_empty():
		squad_note = (squad_note + "；" if squad_note != "" else "") + "；".join(parts)


# ───────────── 等级、属性、技能 ─────────────

# 下面这几个函数的 who：空 = 你自己；否则是同伴的名字
func ch(who := "") -> Dictionary:
	return player if who == "" else comp(who)


func plv(who := "") -> int:
	return int(ch(who).get("lv", 1))


# 每升一级多要 50 点经验，越往后越难
func xp_need(who := "") -> int:
	return 60 + plv(who) * 50


# 同伴的武力、统率是将领那一套（几十到一百）；智谋、魅力头一回用到时按名字定下来
func attr(a: String, who := "") -> int:
	if who == "":
		return int(player.get(a, 10))
	var c := comp(who)
	if c.is_empty():
		return 0
	if not c.has(a):
		c[a] = 30 + int(hash(who + "|" + a) % 41)
	return int(c[a])


# 自己学到几级（不算同伴帮衬）
func sk_own(id: String, who := "") -> int:
	return int(ch(who).get("skills", {}).get(id, 0))


# 实际起作用的技能级数：队伍技能取你和没负伤的同伴里最高的
func sk(id: String) -> int:
	var n := int(player.get("skills", {}).get(id, 0))
	if DB.PARTY_SKILLS.has(id):
		for c in player.get("companions", []):
			if float(c.get("w", 0.0)) <= 0.0:
				n = maxi(n, int(c.get("skills", {}).get(id, 0)))
	return n


# 这项队伍技能眼下是哪位同伴在撑着（是你自己就返回空）
func sk_from(id: String) -> String:
	var n := sk_own(id)
	var who := ""
	if DB.PARTY_SKILLS.has(id):
		for c in comps():
			if float(c.get("w", 0.0)) <= 0.0 and int(c.get("skills", {}).get(id, 0)) > n:
				n = int(c.skills[id])
				who = str(c.name)
	return who


func skill_cap(id: String, who := "") -> int:
	var a := str(DB.SKILLS[id][1])
	return clampi(attr(a, who) / (5 if who == "" else 10), 1, 10)


# 打仗得经验；够了就升级，每级 1 点属性、2 点技能，到人物页里分配。没负伤的同伴同得一份
func gain_xp(n: int) -> void:
	player["xp"] = int(player.get("xp", 0)) + n
	var ups := 0
	while int(player.xp) >= xp_need():
		player.xp = int(player.xp) - xp_need()
		player["lv"] = plv() + 1
		player["ap"] = int(player.get("ap", 0)) + 1
		player["sp"] = int(player.get("sp", 0)) + 2
		ups += 1
	if ups > 0:
		notices.append(Lang.t("【升到 %d 级】\n\n属性点 +%d　技能点 +%d\n到“人物”页（C）里分配。") % [plv(), ups, ups * 2])
	for c in comps():
		if float(c.get("w", 0.0)) > 0.0:
			continue
		var cn := str(c.name)
		c["xp"] = int(c.get("xp", 0)) + n
		var cu := 0
		while int(c.xp) >= xp_need(cn):
			c.xp = int(c.xp) - xp_need(cn)
			c["lv"] = plv(cn) + 1
			c["ap"] = int(c.get("ap", 0)) + 1
			c["sp"] = int(c.get("sp", 0)) + 2
			cu += 1
		if cu > 0:
			notices.append(Lang.t("【同伴%s升到 %d 级】\n\n属性点 +%d　技能点 +%d\n到“人物”页（C）里点同伴的名字分配。") % [cn, plv(cn), cu, cu * 2])


func act_attr(a: String, who := "") -> String:
	var c := ch(who)
	if c.is_empty():
		return ""
	if int(c.get("ap", 0)) <= 0:
		return Lang.t("没有属性点了。升级才有。")
	c.ap = int(c.ap) - 1
	c[a] = attr(a, who) + (int(DB.ATTRS[a][1]) if who == "" else 2)
	changed.emit()
	return ""


func act_skill(id: String, who := "") -> String:
	var c := ch(who)
	if c.is_empty() or (who != "" and not DB.COMP_SKILLS.has(id)):
		return ""
	if int(c.get("sp", 0)) <= 0:
		return Lang.t("没有技能点了。升级才有。")
	if sk_own(id, who) >= skill_cap(id, who):
		return Lang.t("%s已到上限 %d 级：先把%s提上去。") % [str(DB.SKILLS[id][0]), skill_cap(id, who), str(DB.ATTRS[DB.SKILLS[id][1]][0])]
	if not c.has("skills"):
		c["skills"] = {}
	c.sp = int(c.sp) - 1
	c.skills[id] = sk_own(id, who) + 1
	changed.emit()
	return ""


# 遣散一名某兵种某等级的随军（挑没负伤里资历最浅的）
func act_dismiss_troop(k: String, lv: int, br := -1, cul := "") -> String:
	var pick := -1
	for i in player.squad.size():
		var e: Dictionary = player.squad[i]
		if str(e.k) == k and elv(e) == lv and (br < 0 or lv < 3 or ebr(e) == br) and (cul == "" or ecul(e) == cul) and (pick < 0 or int(e.xp) < int(player.squad[pick].xp)):
			pick = i
	if pick < 0:
		return ""
	player.squad.remove_at(pick)
	changed.emit()
	return ""


# ───────────── 战利品与俘虏 ─────────────

func spoils() -> Dictionary:
	return player.get("spoils", {})


func has_spoils() -> bool:
	var sp := spoils()
	return not sp.is_empty() and not (sp.items.is_empty() and sp.goods.is_empty() and sp.pris.is_empty() and sp.gens.is_empty())


func prisoner_cap() -> int:
	return 10 + int(player.get("lead", 10)) * 3 + sk("jail") * 8


func prisoners() -> Dictionary:
	if not player.has("prisoners"):
		player["prisoners"] = {}
	return player.prisoners


func prisoners_n() -> int:
	var n := 0
	for k in prisoners():
		n += int(prisoners()[k])
	return n


# "spear:2" 这样的俘虏条目叫什么
func pris_name(key: String) -> String:
	var a := key.split(":")
	if a[0] == "bandit":
		return Lang.t("山贼")
	return "%s·%s" % [DB.TROOPS[a[0]], troop_title(str(a[0]), int(a[1]))]


func pris_lv(key: String) -> int:
	var a := key.split(":")
	return clampi(int(a[1]), 0, 5) if a.size() > 1 else 0


func ransom_of(key: String) -> int:
	return 12 + pris_lv(key) * 18


# 一场胜仗之后，战场上留下些什么：敌军丢下的兵器甲仗、被俘的兵、被擒的将、（商队的）货
func _make_spoils(r: Dictionary, title: String, foe_n: int, foe_lost: int, vet: float, bandit: bool, foe_gens: Array, cargo := 0, home := "") -> void:
	var sp := {"title": title, "items": [], "goods": {}, "pris": {}, "gens": [], "foe_n": foe_n, "foe_lost": foe_lost,
		"dead": int(last_losses[0]), "hurt": int(last_losses[1])}
	last_losses = [0, 0]
	for id in r.get("loot", []):
		if not sp.items.has(str(id)):
			sp.items.append(str(id))
	var top := 0 if bandit else (2 if vet >= 3.0 else 1)
	var n_it := clampi(int((sqrt(float(foe_lost)) * 0.9 + rng.randi_range(0, 1)) * (1.0 + sk("loot") * 0.1)), 0, 24)
	var kinds := ["weapon", "weapon", "weapon", "armor", "head", "boots", "shield", "arrows"]
	for i in n_it:
		var id2 := random_item(kinds[rng.randi() % kinds.size()], "", 0, top if rng.randf() < 0.35 else maxi(0, top - 1))
		if id2 != "" and not sp.items.has(id2):
			sp.items.append(id2)
	if not bandit and foe_lost >= 12 and rng.randf() < 0.5:
		var hs := random_item("horse", "", 0, 1)
		if hs != "" and not sp.items.has(hs):
			sp.items.append(hs)
	# 倒下的敌兵里总有些只是伤了、降了的
	var n_pr := int(foe_lost * rng.randf_range(0.15, 0.3))
	for i in n_pr:
		var key := "bandit:0"
		if not bandit:
			var roll := rng.randf()
			var k := "spear" if roll < 0.4 else ("dao" if roll < 0.65 else ("bow" if roll < 0.85 else "cav"))
			key = "%s:%d" % [k, clampi(int(vet) + (1 if rng.randf() < vet - int(vet) else 0), 0, 5)]
		sp.pris[key] = int(sp.pris.get(key, 0)) + 1
	for g in foe_gens:
		if gens.has(g) and g != lord_of(str(gens[g].f)) and rng.randf() < (0.7 if _downed.has(g) else 0.3):
			sp.gens.append(g)
	if cargo > 0:      # 商队驮的货：看它从哪儿来，带的就是哪儿的出产
		var cand: Array = ["grain"]
		var at := World.city_pos(home) if cities.has(home) else World.player_pos()
		for g in DB.GOODS:
			var src: Array = DB.GOODS[g].src
			if src.size() == 2 and Vector2(float(src[0]), float(src[1])).distance_to(at) < 22.0:
				cand.append(g)
		var all: Array = DB.GOODS.keys()
		while cand.size() < 3:
			var extra: String = all[rng.randi() % all.size()]
			if not cand.has(extra):
				cand.append(extra)
		for i in cand.size() - 1:      # 洗一洗，取头三样
			var j := rng.randi_range(i, cand.size() - 1)
			var tmp = cand[i]
			cand[i] = cand[j]
			cand[j] = tmp
		for i in 3:
			var gd: String = cand[i]
			var cnt := maxi(1, int(cargo / 3.0 / float(DB.GOODS[gd].base)))
			sp.goods[gd] = int(sp.goods.get(gd, 0)) + cnt
	player["spoils"] = sp


func spoils_take_item(id: String) -> String:
	var sp := spoils()
	if sp.is_empty() or not sp.items.has(id):
		return ""
	sp.items.erase(id)
	var note := add_item(id)
	add_log(Lang.t("你缴获了%s。") % item_name(id))
	changed.emit()
	return note


# 货要驮得动才带得走；返回拿走了几份
func spoils_take_goods(g: String, n: int) -> int:
	var sp := spoils()
	if sp.is_empty() or not sp.goods.has(g):
		return 0
	n = mini(n, mini(int(sp.goods[g]), cargo_cap() - cargo_used()))
	if n <= 0:
		return 0
	if not player.has("goods"):
		player["goods"] = {}
	player.goods[g] = int(player.goods.get(g, 0)) + n
	sp.goods[g] = int(sp.goods[g]) - n
	if int(sp.goods[g]) <= 0:
		sp.goods.erase(g)
	changed.emit()
	return n


func spoils_take_all() -> void:
	var sp := spoils()
	if sp.is_empty():
		return
	for id in sp.items.duplicate():
		spoils_take_item(str(id))
	for g in sp.goods.keys():
		spoils_take_goods(str(g), 99999)


# 收押战场上的俘虏；返回收了几个
func spoils_take_pris(key: String, n: int) -> int:
	var sp := spoils()
	if sp.is_empty() or not sp.pris.has(key):
		return 0
	n = mini(n, mini(int(sp.pris[key]), prisoner_cap() - prisoners_n()))
	if n <= 0:
		return 0
	prisoners()[key] = int(prisoners().get(key, 0)) + n
	sp.pris[key] = int(sp.pris[key]) - n
	if int(sp.pris[key]) <= 0:
		sp.pris.erase(key)
	changed.emit()
	return n


# 被擒的敌将：押回去，还是放走
func spoils_gen(g: String, keep: bool) -> String:
	var sp := spoils()
	if sp.is_empty() or not sp.gens.has(g) or not gens.has(g):
		return ""
	sp.gens.erase(g)
	var from := str(gens[g].f)
	var msg := ""
	if not keep:
		_rel_add(from, 4)
		if factions.has(from):
			gens[g].city = capital_of(from)
		msg = Lang.t("你放走了%s。") % g
	else:      # 押在自己军中，到“俘虏”页里发落
		gens[g]["from"] = from
		gens[g]["held"] = "party"
		gens[g]["tried"] = -9999
		gens[g]["gov"] = ""
		gens[g].f = ""
		gens[g].city = str(player.city)
		msg = Lang.t("%s被押在你军中。到“俘虏”页里发落：劝降、索赎、献给主公，或放走。") % g
	add_log(msg)
	changed.emit()
	return msg


# 押在自己军中的敌将
func captives() -> Array:
	var out: Array = []
	for g in gens:
		if str(gens[g].get("held", "")) == "party":
			out.append(g)
	return out


func cap_ransom(g: String) -> int:
	return 80 + int(gens[g].war) * 4 + int(gens[g].lead) * 2


# 将领没有“在野”这回事：不在牢里，就得有个主家。给他找一家——旧主还在就回去，否则投邻近的、再不然投最大的一家
# avoid：他不肯去的那一家（刚逃出来的、刚弃了的）。返回他去了哪家；天下再无别家可投时返回空
func _settle(g: String, avoid := "") -> String:
	gens[g]["held"] = ""
	gens[g]["gov"] = ""
	var from := str(gens[g].get("from", ""))
	var to := ""
	if from != "" and from != avoid and from != "player" and factions.has(from) and capital_of(from) != "":
		to = from
	if to == "" and cities.has(gens[g].city):
		for n in adj[gens[g].city]:
			var nf := str(cities[n].f)
			if nf != "" and nf != avoid and nf != "player" and factions.has(nf):
				to = nf
				break
	if to == "":
		var best := -1
		for f in factions:
			if f == avoid or f == "player" or capital_of(f) == "":
				continue
			var n2: int = faction_cities(f).size()
			if n2 > best:
				best = n2
				to = f
	if to == "":
		gens[g].f = ""
		return ""
	_join(g, to, capital_of(to))
	return to


# 把人放回去（回他原来那一家；那一家没了就另投别家）
func _cap_send_home(g: String) -> String:
	var from := str(gens[g].get("from", ""))
	_settle(g, str(player.f))
	return from


func act_cap_ransom(g: String) -> String:
	if not captives().has(g):
		return ""
	var from := str(gens[g].get("from", ""))
	if from == "" or not factions.has(from) or faction_cities(from).is_empty():
		return Lang.t("%s的旧主已经不在了，没人肯出赎金。") % g
	var gold := cap_ransom(g)
	player.gold = int(player.gold) + gold
	_cap_send_home(g)
	add_log(Lang.t("%s 被赎回，你得赎金 %d。") % [g, gold])
	changed.emit()
	return Lang.t("%s遣人送来赎金 %d，把%s接了回去。") % [fname(from), gold, g]


func act_cap_free(g: String) -> String:
	if not captives().has(g):
		return ""
	_rel_add(_cap_send_home(g), 6)
	changed.emit()
	return Lang.t("你放走了%s。") % g


# 献给主公：换功勋
func act_cap_give(g: String) -> String:
	if not captives().has(g):
		return ""
	if player.f == "" or player.f == "player" or not factions.has(str(player.f)):
		return Lang.t("你没有主公可献。")
	var m := 20 + int(gens[g].war) / 2
	player.merit = int(player.merit) + m
	gens[g].f = str(gens[g].get("from", ""))
	gens[g]["held"] = ""
	_make_captive(g, str(player.f), capital_of(str(player.f)), false, false)
	check_rank()
	changed.emit()
	return Lang.t("你把%s押送主公发落。功勋 +%d") % [g, m]


# 君主把人押回国都，进“将领与俘虏”发落
func act_cap_court(g: String) -> String:
	if not captives().has(g) or not is_lord():
		return ""
	gens[g].f = str(gens[g].get("from", ""))
	gens[g]["held"] = ""
	_make_captive(g, "player", capital_of("player"), false, false)
	changed.emit()
	return Lang.t("%s被押回%s，可在“将领与俘虏”中发落。") % [g, capital_of("player")]


func cap_chance(g: String) -> float:
	return clampf(0.2 + attr("cha") * 0.008 + sk("persuade") * 0.05 - int(gens[g].war) * 0.002, 0.08, 0.8)


# 劝降：肯的就做你的同伴（每月只能谈一回）
func act_cap_recruit(g: String) -> String:
	if not captives().has(g):
		return ""
	var now := year * 12 + month
	if int(gens[g].get("tried", NEVER)) == now:
		return Lang.t("这个月已经同%s谈过了，下个月再说。") % g
	if comps().size() >= comp_cap():
		return Lang.t("你身边已有 %d 位同伴，带不了更多了（魅力高了能多带）。") % comps().size()
	gens[g]["tried"] = now
	if rng.randf() >= cap_chance(g):
		changed.emit()
		return Lang.t("%s冷笑一声，扭过头去，不肯降。") % g
	gens[g]["held"] = "comp"
	var war := int(gens[g].war)
	comps().append({"name": g, "war": war, "lead": int(gens[g].lead), "weapon": str(DB.GENERAL_WEAPONS.get(g, "spear")), "bio": "", "fee": 0, "wage": 4 + maxi(0, war - 50) / 4})
	add_log(Lang.t("%s 降了你，做了你的同伴。") % g)
	changed.emit()
	return Lang.t("%s长叹一声：“败军之将，蒙不杀之恩，愿效犬马之劳。”\n（%s成了你的同伴，随你上阵。）") % [g, g]


# 离开战场：没带走的就留在原地了
func spoils_done() -> void:
	player.erase("spoils")
	save_game()


# 把俘虏卖给城里收赎金的人（村里没有）
func act_ransom(key: String) -> String:
	if not player.get("in_city", false) or in_village():
		return Lang.t("要到城里才找得到肯出赎金的人。")
	var n := int(prisoners().get(key, 0))
	if n <= 0:
		return ""
	var g := ransom_of(key) * n
	player.gold = int(player.gold) + g
	prisoners().erase(key)
	changed.emit()
	return Lang.t("%d 名%s换得赎金 %d。") % [n, pris_name(key), g]


# 劝降：肯留下的编入随军，不肯的趁夜跑了
func act_enlist_pris(key: String) -> String:
	var n := int(prisoners().get(key, 0))
	if n <= 0:
		return ""
	var room := squad_cap() - squad_size()
	if room <= 0:
		return Lang.t("随军已满 %d 人（统率高了才能多带）。") % squad_cap()
	n = mini(n, room)
	var a := key.split(":")
	var k := "dao" if a[0] == "bandit" else str(a[0])
	var lv := pris_lv(key)
	var p := clampf(0.45 + int(player.get("lead", 10)) * 0.006 + sk("persuade") * 0.05 - lv * 0.05, 0.2, 0.9)
	var ok := 0
	for i in n:
		if rng.randf() < p:
			var e := _recruit(player.squad.size(), k)
			e.xp = int(DB.TROOP_XP[lv])
			if lv >= 3:
				e["br"] = 0
			player.squad.append(e)
			ok += 1
	prisoners()[key] = int(prisoners()[key]) - n
	if int(prisoners()[key]) <= 0:
		prisoners().erase(key)
	changed.emit()
	return Lang.t("%d 名%s里，%d 人愿意跟你，其余 %d 人趁夜逃了。") % [n, pris_name(key), ok, n - ok]


# ───────────── 军饷、粮草、士气 ─────────────

const WAGE := [2, 4, 6, 10, 16, 24]      # 各等级的兵每月的饷（月初一发）

func weekly_wage() -> int:
	var w := 0.0
	for e in player.squad:
		w += float(WAGE[elv(e)]) * (1.5 if str(e.k) == "cav" else 1.0)
	for c in comps():
		w += float(c.wage) * 2.0      # 同伴名下记的是旧时的周饷，月饷是它的两倍
	w *= 1.0 - sk("prestige") * 0.03
	if player.f != "" and player.f != "player":
		w *= 0.25      # 在别人麾下：军饷大半由主公出，你只贴补一小半
	return int(ceil(w))


func party_all() -> int:
	return 1 + squad_size() + comps().size()


# 一天吃掉多少份粮（六十张嘴一份）
func food_per_day() -> float:
	return party_all() / 60.0


func grain() -> int:
	return int(player.get("goods", {}).get("grain", 0))


func food_days() -> int:
	return int(grain() / maxf(0.01, food_per_day()))


func morale() -> int:
	return int(player.get("morale", 60))


func add_morale(d: int) -> void:
	player["morale"] = clampi(morale() + d, 0, 100)


func morale_name() -> String:
	var m := morale()
	return Lang.t("高昂") if m >= 70 else (Lang.t("平稳") if m >= 45 else (Lang.t("低落") if m >= 25 else Lang.t("涣散")))


# 士气自己会往这个数靠：统率高的压得住，队伍越大越难带
func morale_target() -> int:
	return clampi(50 + int(player.get("lead", 10)) / 2 + sk("prestige") * 4 - squad_size() / 10 + mini(10, int(player.get("goods", {}).get("wine", 0)) * 2), 25, 95)


# 自己这边还剩几成人就溃散
func rout_frac() -> float:
	if autopilot:
		return 0.2
	return 0.12 if morale() >= 70 else (0.35 if morale() < 35 else 0.2)


func _upkeep(st: float) -> void:
	if autopilot or not player.started:
		return
	player["food_acc"] = float(player.get("food_acc", 0.0)) + food_per_day() * st
	while float(player.food_acc) >= 1.0:
		player.food_acc = float(player.food_acc) - 1.0
		if grain() > 0:
			player.goods["grain"] = grain() - 1
			if grain() <= 0:
				player.goods.erase("grain")
				notices.append(Lang.t("【断粮】\n\n军中的粮吃完了。再不买粮，士气一天天往下掉，会有人开小差。\n（城里、村里的货物铺有粮食；乡下便宜。）"))
		else:
			player["hungry"] = true
	player["day_acc"] = float(player.get("day_acc", 0.0)) + st
	while float(player.day_acc) >= 1.0:
		player.day_acc = float(player.day_acc) - 1.0
		_day_tick()


func _day_tick() -> void:
	if not summon().is_empty() and pending_battle == null and World.find(int(summon().id)) == null:
		_summon_done(int(summon().id), "void")      # 那支大军半路没了
	if player.get("hungry", false) and grain() <= 0 and squad_size() > 0:
		add_morale(-3)
	else:
		var tg := morale_target()
		add_morale(1 if morale() < tg else (-1 if morale() > tg else 0))
	player["hungry"] = false
	if morale() < 25 and squad_size() > 0:      # 士气涣散：开小差
		var n := maxi(1, int(squad_size() * 0.04))
		for i in n:
			var worst := 0
			for j in player.squad.size():
				if int(player.squad[j].xp) < int(player.squad[worst].xp):
					worst = j
			player.squad.remove_at(worst)
		add_log(Lang.t("士气涣散，%d 人开了小差。") % n)
		if day_stamp() - int(player.get("desert_note", NEVER)) >= 7:
			player["desert_note"] = day_stamp()
			notices.append(Lang.t("【军心涣散】\n\n昨夜有 %d 人开了小差。士气只有 %d。\n发足军饷、备足粮草、打几场胜仗、犒赏三军，都能把士气提上来。") % [n, morale()])


# ───────────── 账目：每月的进项、出项 ─────────────

# 记一笔（正为入、负为出）。只记按月来去的大项和亲手征来的税；买卖、战利品这些一次性的不记
func book(k: String, n: int) -> void:
	if n == 0:
		return
	if not player.has("book"):
		player["book"] = {"cur": {}, "last": {}}
	player.book.cur[k] = int(player.book.cur.get(k, 0)) + n


func _book_roll() -> void:
	if not player.has("book"):
		player["book"] = {"cur": {}, "last": {}}
	player.book["last"] = player.book.cur
	player.book["cur"] = {}


const BOOK_NAMES := {"tax": "城池税收", "vrent": "直辖村落田租", "fief": "封地租税", "stipend": "俸禄", "trib_in": "附属国进贡", "levy": "亲往村落征税", "taxman": "将领代收村税",
	"wage": "军饷", "gov": "太守截税募兵", "trib_out": "向宗主纳贡", "trade": "互市之利", "indem": "议和赔款", "envoy": "遣使用度", "legion": "军团军资"}

func book_rows(which: String) -> Array:
	var out: Array = []
	var d: Dictionary = player.get("book", {}).get(which, {})
	for k in BOOK_NAMES:
		if int(d.get(k, 0)) != 0:
			out.append([Lang.t(str(BOOK_NAMES[k])), int(d[k])])
	return out


# 每月俸禄（在人麾下时）
func stipend() -> int:
	if is_lord() or str(player.f) == "":
		return 0
	if is_gov():
		return 100
	return int((5 + int(player.rank) * 5) * clampf(1.0 + bond(my_lord()) / 100.0, 0.5, 2.0))


# 太守这个月打算截多少税去募兵
func gov_take(g: String) -> int:
	var c := str(gens[g].get("gov", ""))
	if not cities.has(c) or str(cities[c].f) != "player" or str(gens[g].city) != c or int(cities[c].troops) >= int(cities[c].cap):
		return 0
	var pr := city_pressure(c)
	return int(city_tax(c) * (0.2 if pr < 0.8 else (0.5 if pr < 1.3 else 0.8)) * gov_zeal(g))


# 预计的每月收支：{"inc": [[名目, 金]], "exp": [[名目, 金]], "net": 金}
func ledger() -> Dictionary:
	var inc: Array = []
	var out: Array = []
	if is_lord():
		var cs: Array = faction_cities("player")
		cs.sort_custom(func(a, b): return city_tax(a) > city_tax(b))
		for c in cs:
			inc.append([Lang.t("城池税收 · %s%s") % [c, Lang.t("（国都）") if capital_of("player") == c else ""], city_tax(c)])
		var vr := 0
		var vn := 0
		for v in villages:
			if village_f(v) == "player" and village_owner(v) == "":
				vr += 5 + int(pros(v) * 0.3)
				vn += 1
		if vn > 0:
			inc.append([Lang.t("直辖村落田租（%d 处）") % vn, vr])
		for v in vassals("player"):
			inc.append([Lang.t("附属国进贡 · %s") % fname(v), vassal_tribute(v)])
		for g in my_gens():
			if is_gov_gen(g) and gov_take(g) > 0:
				out.append([Lang.t("太守截税募兵 · %s（%s）") % [str(gens[g].gov), g], gov_take(g)])
		if overlord("player") != "":
			out.append([Lang.t("向宗主%s纳贡（岁入两成）") % fname(overlord("player")), int(income() * 0.2)])
	elif stipend() > 0:
		inc.append([Lang.t("太守俸禄") if is_gov() else Lang.t("俸禄（%s，随与主公的交情浮动）") % rank_name(), stipend()])
	for v in my_fiefs():
		inc.append([Lang.t("封地租税 · %s（繁荣 %d）") % [v, pros(v)], fief_rent(v)])
	var wc := 0.0
	for c in comps():
		wc += float(c.wage) * 2.0
	wc *= 1.0 - sk("prestige") * 0.03
	if player.f != "" and player.f != "player":
		wc *= 0.25
	var w := weekly_wage()
	var wcn := mini(w, int(round(wc)))
	if w - wcn > 0:
		out.append([Lang.t("部曲军饷（%d 人%s）") % [squad_size(), Lang.t("，主公代出七成半") if (player.f != "" and player.f != "player") else ""], w - wcn])
	if wcn > 0:
		out.append([Lang.t("同伴月钱（%d 人）") % comps().size(), wcn])
	var net := 0
	for r in inc:
		net += int(r[1])
	for r in out:
		net -= int(r[1])
	return {"inc": inc, "exp": out, "net": net}


# ───────────── 亲往村落征税：住在村里，一天收一天的 ─────────────

# 一个村子每月攒下多少税等你来收（按月交上来的田租之外的那部分）
func tax_month(v: String) -> int:
	return 20 + int(pros(v) * 0.6)


func tax_due(v: String) -> int:
	return int(villages[v].get("due", tax_month(v))) if villages.has(v) else 0


# 住一天能收上来多少
func tax_rate(v: String) -> int:
	return 12 + int(pros(v) * 0.25)


# 这个村子的税归不归你收：你的封地；你做太守的城下面的村子；你做君主时直辖的村子。封给别的将领的不行
func can_levy(v: String) -> bool:
	if not villages.has(v) or str(player.f) == "" or village_f(v) != str(player.f):
		return false
	var o := village_owner(v)
	if o == ME:
		return true
	if o != "":
		return false
	return is_lord() or str(player.gov) == str(villages[v].city)


# 你名下还有多少税没收：[[村, 金]]
func levy_list() -> Array:
	var out: Array = []
	for v in villages:
		if can_levy(v) and tax_due(v) > 0:
			out.append([v, tax_due(v)])
	out.sort_custom(func(a, b): return int(a[1]) > int(b[1]))
	return out


# 收一天。force：存税收完了还硬收（横征，伤繁荣）
func _levy_day(v: String, force: bool) -> int:
	var due := tax_due(v)
	var got := 0
	if due > 0:
		got = mini(due, tax_rate(v))
		villages[v]["due"] = due - got
	elif force:
		got = int(tax_rate(v) / 2)
		_pros_add(v, -4)
		villages[v]["vol"] = maxi(0, int(villages[v].get("vol", 0)) - 6)
	player.gold = int(player.gold) + got
	book("levy", got)
	return got


func act_levy(force := false) -> String:
	var v := str(player.get("village", ""))
	if not in_village() or not can_levy(v):
		return Lang.t("这里的税轮不到你来收。")
	if tax_due(v) <= 0 and not force:
		return Lang.t("%s的税已经收齐了。") % v
	var got := _levy_day(v, force)
	if force and tax_due(v) <= 0:
		add_log(Lang.t("在%s加征 %d 金，百姓怨声载道（繁荣 %d）。") % [v, got, pros(v)])
	else:
		add_log(Lang.t("在%s征税 %d 金（还有 %d 金可收）。") % [v, got, tax_due(v)])
	spend(1)
	return ""


# 一直住到收完为止（有战事、遭遇就停）
func act_levy_all() -> String:
	var v := str(player.get("village", ""))
	if not in_village() or not can_levy(v):
		return Lang.t("这里的税轮不到你来收。")
	if tax_due(v) <= 0:
		return Lang.t("%s的税已经收齐了。") % v
	var days := 0
	var sum := 0
	while tax_due(v) > 0 and days < 30 and pending_battle == null and World.encounter == null and in_village() and can_levy(v):
		sum += _levy_day(v, false)
		days += 1
		advance(1.0)
	add_log(Lang.t("在%s住了 %d 天，征税 %d 金。") % [v, days, sum])
	if pending_battle == null:
		save_game()
	changed.emit()
	if tax_due(v) > 0:
		return Lang.t("【征税】\n\n在【%s】住了 %d 天，收上来 %d 金。\n有事打断了，还有 %d 金没收。") % [v, days, sum, tax_due(v)]
	return Lang.t("【征税】\n\n在【%s】住了 %d 天，收上来 %d 金，这一季的税收齐了。\n\n往后每月还会再攒下约 %d 金，最多攒三个月。") % [v, days, sum, tax_month(v)]


# 月初发饷：发不出来士气大跌
func _pay_wages() -> void:
	var w := weekly_wage()
	if w <= 0:
		return
	book("wage", -mini(w, int(player.gold)))
	if int(player.gold) >= w:
		player.gold = int(player.gold) - w
		add_log(Lang.t("发月饷 %d 金。") % w)
	else:
		var owe := w - int(player.gold)
		player.gold = 0
		add_morale(-12)
		notices.append(Lang.t("【欠饷】\n\n这个月的军饷要 %d 金，还差 %d 金发不出来。士气 -12。") % [w, owe])


func day_stamp() -> int:
	return (year * 12 + month) * 30 + int(day)


# 杀猪宰羊，犒赏三军
func feast_cost() -> int:
	return 20 + squad_size() * 2


func act_feast() -> String:
	if int(player.gold) < feast_cost():
		return Lang.t("军资不足（犒赏要 %d 金）。") % feast_cost()
	if day_stamp() - int(player.get("feast_day", NEVER)) < 10:
		return Lang.t("才犒赏过，过些日子再说。")
	player.gold = int(player.gold) - feast_cost()
	player["feast_day"] = day_stamp()
	add_morale(12)
	changed.emit()
	return Lang.t("杀猪宰羊，全军饱餐一顿。士气 +12（现 %d）。") % morale()


# ───────────── 同伴：酒肆里结识的游侠 ─────────────

func comps() -> Array:
	if not player.has("companions"):
		player["companions"] = []
	return player.companions


func comp_cap() -> int:
	return 2 + attr("cha") / 10


func comp(name: String) -> Dictionary:
	for c in comps():
		if str(c.name) == name:
			return c
	return {}


func comp_war(name: String) -> int:
	return int(comp(name).get("war", 60))


# 能上阵的同伴（负伤的养着）
func comps_fit() -> Array:
	var out: Array = []
	for c in comps():
		if float(c.get("w", 0.0)) <= 0.0:
			out.append(str(c.name))
	return out


const COMP_BIO := ["边郡的弓马子弟，家道中落", "杀了仇家，亡命在外", "给人护过镖，走遍南北", "读过几年兵书，不肯应州郡的征辟", "黄巾里出来的，早想另寻出路", "世代行伍，只恨没遇上明主"]

# 这座城的酒肆里这一季坐着哪几位游侠
func comp_offer(c := "") -> Array:
	if c == "":
		c = str(player.city)
	var out: Array = []
	if not cities.has(c):
		return out
	var r := RandomNumberGenerator.new()
	r.seed = hash("comp|%s|%d" % [c, year * 4 + (month - 1) / 3])
	var n := r.randi_range(0, 2) if int(cities[c].size) <= 1 else r.randi_range(1, 2)
	for i in n:
		var nm: String = SURNAMES[r.randi() % SURNAMES.length()] + ["子义", "伯符", "文远", "公明", "元直", "叔至", "仲康", "兴霸", "子龙", "汉升", "孟起", "令明", "公覆", "幼平"][r.randi() % 14]
		var war := r.randi_range(55, 88)
		var d := {"name": nm, "war": war, "lead": r.randi_range(30, 80), "weapon": ["dao", "spear", "glaive", "ji"][r.randi() % 4],
			"bio": COMP_BIO[r.randi() % COMP_BIO.size()], "fee": 60 + (war - 50) * 12, "wage": 4 + (war - 50) / 4}
		if comp(nm).is_empty():
			out.append(d)
	return out


func act_hire_comp(nm: String) -> String:
	for d in comp_offer():
		if str(d.name) == nm:
			if comps().size() >= comp_cap():
				return Lang.t("你身边已有 %d 位同伴，带不了更多了（魅力高了能多带）。") % comps().size()
			if int(player.gold) < int(d.fee):
				return Lang.t("%s摇头：“这点钱，不够安家的。”（要 %d 金）") % [nm, int(d.fee)]
			player.gold = int(player.gold) - int(d.fee)
			comps().append(d)
			add_log(Lang.t("%s 入了你的伙。") % nm)
			changed.emit()
			return Lang.t("%s收下 %d 金，抱拳道：“从今往后，听凭驱使。”\n（同伴随你上阵，每月另支 %d 金。）") % [nm, int(d.fee), int(d.wage) * 2]
	return ""


func act_dismiss_comp(nm: String) -> String:
	var c := comp(nm)
	if c.is_empty():
		return ""
	comps().erase(c)
	if gens.has(nm) and str(gens[nm].get("held", "")) == "comp":
		gens[nm].city = str(player.city)
		_settle(nm, str(player.f))
	changed.emit()
	return Lang.t("%s拱了拱手，自去了。") % nm


# ───────────── 擂台 ─────────────

func arena_done() -> bool:
	return int(cities[player.city].get("arena_d", NEVER)) == day_stamp()      # 每座城的擂台一天摆一回


func act_arena(n: int) -> String:
	if not player.get("in_city", false) or in_village():
		return Lang.t("擂台只在城里有。")
	if int(player.hp) < 30:
		return Lang.t("体力不支，先休整几日吧。")
	if arena_done():
		return Lang.t("今天的擂已经摆过了，明天再来。")
	var c := str(player.city)
	pending_battle = {
		"type": "arena", "att_f": str(cities[c].f), "def_f": str(player.f), "from": "", "to": c,
		"att_troops": n, "def_troops": 0, "att_gens": [], "def_gens": [], "att_vet": 1.0 + n * 0.15, "def_vet": 0.0,
		"player_side": 1, "leads": true, "then_end": false, "party": -1, "foe": Lang.t("打擂的"), "prize": n * 25 + (n - 3) * 10,
	}
	changed.emit()
	return ""


func _apply_arena(b: Dictionary, r: Dictionary) -> void:
	var c := str(b.to)
	player.hp = clampi(int(float(r.hp_pct) * 100.0) + sk("aid") * 5, 30, 100)
	player.kills = int(player.kills)      # 擂台上点到为止，不算斩获
	if int(r.winner) == int(b.player_side):
		cities[c]["arena_d"] = day_stamp()
		player.gold = int(player.gold) + int(b.prize)
		gain_xp(int(b.att_troops) * 15)
		add_morale(3)
		add_log(Lang.t("你在%s的擂台上连败 %d 人。") % [c, int(b.att_troops)])
		notices.append(Lang.t("【擂台】\n\n你一个人放倒了 %d 个打擂的，满场喝彩。\n彩头 %d 金。") % [int(b.att_troops), int(b.prize)])
	else:
		notices.append(Lang.t("【擂台】\n\n你被人抬下了擂台。好在点到为止，歇几天就好。"))
	save_game()
	changed.emit()


# ───────────── 酒肆：佣兵、赎金贩子、消息、请酒 ─────────────

# 这座城的酒肆里这个月坐着哪一伙佣兵（每月换一伙；雇走了就要等下个月）
func merc_offer(c := "") -> Dictionary:
	if c == "":
		c = str(player.city)
	if not cities.has(c):
		return {}
	var stamp := year * 12 + month
	if int(cities[c].get("merc_m", NEVER)) == stamp:
		return {}
	var r := RandomNumberGenerator.new()
	r.seed = hash("merc|%s|%d" % [c, stamp])
	if r.randf() < 0.2:
		return {}      # 这个月没人来
	var k: String = ["dao", "spear", "bow", "cav"][r.randi() % 4]
	var lv := 1 + r.randi() % 3
	var n := r.randi_range(4, 8) + int(cities[c].size) * 2
	var each := int(hire_cost(k) * (2.0 + lv * 1.5))
	return {"k": k, "lv": lv, "n": n, "each": each, "name": "%s·%s" % [DB.TROOPS[k], troop_title(k, lv)]}


func act_hire_mercs() -> String:
	if not player.get("in_city", false) or in_village():
		return Lang.t("佣兵只在城里的酒肆揽活。")
	var o := merc_offer()
	if o.is_empty():
		return Lang.t("酒肆里眼下没有揽活的佣兵，下个月再来看看。")
	var n := mini(int(o.n), mini(squad_cap() - squad_size(), int(player.gold) / int(o.each)))
	if n <= 0:
		return Lang.t("随军已满 %d 人（统率高了才能多带）。") % squad_cap() if squad_size() >= squad_cap() else Lang.t("军资不足（每名 %d 金）。") % int(o.each)
	player.gold = int(player.gold) - n * int(o.each)
	for i in n:
		var e := _recruit(player.squad.size(), str(o.k))
		e.xp = int(DB.TROOP_XP[int(o.lv)])
		if int(o.lv) >= 3:
			e["br"] = 0
		player.squad.append(e)
	cities[player.city]["merc_m"] = year * 12 + month
	add_log(Lang.t("你在%s的酒肆雇下 %d 名%s。") % [player.city, n, str(o.name)])
	changed.emit()
	return Lang.t("%d 名%s收了定钱，跟你走了。（花去 %d 金）") % [n, str(o.name), n * int(o.each)]


func ransom_total() -> int:
	var g := 0
	for key in prisoners():
		g += ransom_of(str(key)) * int(prisoners()[key])
	return g


func act_ransom_all() -> String:
	if not player.get("in_city", false) or in_village():
		return Lang.t("要到城里才找得到肯出赎金的人。")
	var n := prisoners_n()
	if n <= 0:
		return Lang.t("你没有押着俘虏。")
	var g := ransom_total()
	player.gold = int(player.gold) + g
	prisoners().clear()
	changed.emit()
	return Lang.t("赎金贩子点了点人头：%d 名俘虏，一共 %d 金。") % [n, g]


func act_tavern_rumor() -> String:
	if int(player.gold) < 5:
		return Lang.t("连一壶酒钱都没有，没人搭理你。")
	player.gold = int(player.gold) - 5
	changed.emit()
	return Lang.t("【酒肆里听来的】\n\n") + rumor()


# 请满座喝一轮：名声传出去，来投军的人就多
func act_drinks() -> String:
	var c := str(player.city)
	var stamp := day_stamp()
	if int(cities[c].get("drink_m", NEVER)) == stamp:
		return Lang.t("今天你已经请过一回了，明天再来。")
	if int(player.gold) < 30:
		return Lang.t("军资不足（请一轮要 30 金）。")
	player.gold = int(player.gold) - 30
	cities[c]["drink_m"] = stamp
	cities[c]["vol"] = volunteers() + 8
	changed.emit()
	add_morale(4)
	return Lang.t("满座叫好。此后几天，又有 8 个后生到募兵处报了名。")


func act_free_pris(key: String) -> String:
	var n := int(prisoners().get(key, 0))
	prisoners().erase(key)
	changed.emit()
	return Lang.t("你放走了 %d 名俘虏。") % n


func squad_has_cav() -> bool:
	return true


func act_explore() -> String:
	var c: String = player.city
	var now := year * 12 + month
	if now - int(player.explored.get(c, NEVER)) < 6:
		return Lang.t("%s近来已寻访过，半年后再来吧。") % c
	if int(player.hp) < 15:
		return Lang.t("体力不支，先休整几日吧。")
	player.explored[c] = now
	player.hp = int(player.hp) - 10
	var size := int(cities[c].size)
	var place: String = [Lang.t("旧货摊"), Lang.t("城外古庙"), Lang.t("铁匠铺"), Lang.t("破败的武库"), Lang.t("当铺"), Lang.t("马市")][rng.randi() % 6]
	var roll := rng.randf()
	var id := ""
	if roll >= 0.45:
		var tr := rng.randf() * 100.0
		var tier := 0
		if tr < 2.0 + size * 2.0:
			tier = 3
		elif tr < 16.0 + size * 5.0:
			tier = 2
		elif tr < 52.0:
			tier = 1
		while tier >= 0 and id == "":
			id = random_item("", "", tier, tier)
			tier -= 1
	if id != "":
		var txt := add_item(id)
		add_log(Lang.t("你在%s的%s寻得%s。") % [c, place, item_name(id)])
		notices.append(Lang.t("【寻访】\n\n你在%s的%s转了许久，\n寻得 %s！\n\n可在“行囊与部曲”中更换装备。") % [c, place, txt])
	elif roll >= 0.25:
		var g := rng.randi_range(15, 40) + size * 10
		player.gold = int(player.gold) + g
		add_log(Lang.t("你在%s寻访，得了些钱财。") % c)
		notices.append(Lang.t("【寻访】\n\n你在%s的%s帮人排解了一桩纠纷，\n得谢仪 %d 金。") % [c, place, g])
	else:
		add_log(Lang.t("你在%s寻访一天，一无所获。") % c)
		notices.append(Lang.t("【寻访】\n\n你在%s转了一整天，一无所获。") % c)
	spend(1)
	return ""


func act_drill() -> String:
	if squad_size() <= 0:
		return Lang.t("你还没有亲兵可练（升至伍长后方有部曲）。")
	if int(player.gold) < 20:
		return Lang.t("军资不足（操练一天需 20 金）。")
	player.gold = int(player.gold) - 20
	var ups := 0
	for e in squad():
		var before := elv(e)
		e.xp = int(e.xp) + 5
		if elv(e) > before:
			ups += 1
	add_log(Lang.t("你操练亲兵一天。"))
	notices.append(Lang.t("【操练】\n\n校场上杀声震天。亲兵每人经验 +5%s。") % (Lang.t("，%d 人晋级") % ups if ups > 0 else ""))
	spend(1)
	return ""


func _battle_spoils(r: Dictionary) -> String:
	var txt := ""
	var got: Array = []
	for id in r.get("loot", []):
		var s := add_item(str(id))
		if s != "":
			got.append(s)
			add_log(Lang.t("你缴获了%s。") % item_name(str(id)))
	if not got.is_empty():
		txt += Lang.t("\n缴获：") + "、".join(got)
	if squad_note != "":
		txt += Lang.t("\n亲兵：") + squad_note
		squad_note = ""
	return txt


# ───────────── 玩家行动（返回 "" 表示成功，否则为拒绝理由）─────────────

func enlist(city: String) -> String:
	if not cities.has(city):
		return Lang.t("没有这座城。")
	if player.started and (player.city != city or not player.get("in_city", false)):
		return Lang.t("须先抵达该城。")
	if cities[city].f == "player":
		return Lang.t("这是你自己的城池。")
	player.city = city
	player.f = cities[city].f
	player.started = true
	player["pos"] = [float(cities[city].lon), float(cities[city].lat)]
	player["in_city"] = true
	grant_squad(10 + int(player.rank) * 10)      # 入伍：上头拨给你一队兵
	if grain() <= 0:
		if not player.has("goods"):
			player["goods"] = {}
		player.goods["grain"] = 8
	_border_cache.clear()
	add_log(Lang.t("%s 于%s投入%s军，军衔：%s。") % [player.name, city, fname(player.f), rank_name()])
	changed.emit()
	return ""


func act_train() -> String:
	if int(player.hp) < 20:
		return Lang.t("体力不支，先休整几日吧。")
	player.hp = int(player.hp) - 15
	var w := int(player.war)
	var gain := 0
	if w < 45:
		gain = 2
	elif w < 60 or rng.randf() < (105.0 - w) / 60.0:
		gain = 1
	player.war = mini(100, w + gain)
	if gain > 0:
		add_log(Lang.t("你苦练武艺，武力升至 %d。") % int(player.war))
	else:
		add_log(Lang.t("你苦练一天，未有寸进。"))
	spend(1)
	return ""


# 歇一晚：一天，体力 +30（体力平时也会自己慢慢恢复，在城里、村里快得多）
func act_rest() -> String:
	player.hp = mini(100, int(player.hp) + rest_gain())
	spend(1)
	return ""


# 歇一晚回多少体力：城里、村里有屋有床，野外扎营差些
func rest_gain() -> int:
	return 30 if player.get("in_city", false) else 20


# ───────────── 大地图：行军、进城、点兵、攻城、遭遇 ─────────────

# 早先另有一支“点出来的大军”，如今只有随军一支队伍；这两个函数留着是为了读旧存档与少改调用处
func has_army() -> bool:
	return false


func army_vet() -> float:
	return 0.0


# 你这支队伍的人数：本人 + 随军
func party_men() -> int:
	return 1 + fit_size()


func date_text() -> String:
	return Lang.t("%s%d月%d日") % [year_text(), month, clampi(int(day), 1, 30)]


# 两家是否接壤（接壤而无盟约即为敌对）
func borders_cached(a: String, b: String) -> bool:
	var k := a + "|" + b if a < b else b + "|" + a
	if not _border_cache.has(k):
		_border_cache[k] = borders(a, b)
	return _border_cache[k]


# 这家势力的部队见了你会不会动手、它的城肯不肯放你进去：看它与你所在的一家是否交战
func hostile(f: String) -> bool:
	if f == "" or not factions.has(f) or f == player.f or allied(f):
		return false
	if str(player.f) == "":      # 在野：没有国仇，只有私怨——把一家得罪狠了，它见你就打、城也不放你进
		return player.get("diplo", {}).has(f) and int(player.diplo[f].rel) <= GRUDGE
	return at_war(f, str(player.f))


const GRUDGE := -40      # 在野之身与一家的关系跌到这个数，就成了它的通缉之人


# ───────────── 战与和：各家之间明着宣战、议和 ─────────────

# ───────────── 游玩记录：只写在本机，供事后复盘（哪里卡、钱够不够、仗打多久） ─────────────

const PLAYLOG := "user://playlog.jsonl"
var plog_on := true
var _plog_t0 := 0
var _battle_t0 := 0

# 记一笔：ev 是事件名，d 是附带的数。自检、AI 代打时不记。
func plog(ev: String, d := {}) -> void:
	if not plog_on or autopilot or save_prefix != "user://save_":
		return
	if _plog_t0 == 0:
		_plog_t0 = Time.get_ticks_msec()
	var row := {"ev": ev, "rt": (Time.get_ticks_msec() - _plog_t0) / 1000.0, "at": Time.get_datetime_string_from_system(), "y": year, "m": month, "day": snappedf(day, 0.1)}
	for k in d:
		row[k] = d[k]
	var f := FileAccess.open(PLAYLOG, FileAccess.READ_WRITE) if FileAccess.file_exists(PLAYLOG) else FileAccess.open(PLAYLOG, FileAccess.WRITE)
	if f == null:
		return
	f.seek_end()
	f.store_line(JSON.stringify(row))
	f.close()


# 眼下的家底（每月、每场仗前后各记一次）
func plog_state() -> Dictionary:
	var lv := [0, 0, 0, 0, 0, 0]
	for e in player.squad:
		lv[elv(e)] += 1
	return {"f": str(player.f), "status": rank_name(), "rank": int(player.rank), "plv": plv(), "gold": int(player.gold), "merit": int(player.merit),
		"hp": int(player.hp), "squad": squad_size(), "cap": squad_cap(), "wounded": wounded_size(), "lv": lv, "morale": morale(), "wage": weekly_wage(),
		"food_days": mini(999, food_days()), "lead": int(player.get("lead", 10)), "war": int(player.war), "cities": faction_cities(str(player.f)).size() if str(player.f) != "" else 0,
		"income": income() if is_lord() else 0, "fiefs": my_fiefs().size(), "lord_bond": bond(my_lord()) if my_lord() != "" else 0,
		"wars": wars_of(str(player.f)).size() if str(player.f) != "" else 0, "realms": other_factions().size(), "realm_gold": treasury(str(player.f)), "realm_troops": realm_troops(str(player.f)) if str(player.f) != "" else 0, "kills": int(player.kills),
		"pos": [snappedf(World.player_pos().x, 0.1), snappedf(World.player_pos().y, 0.1)], "city": str(player.city)}


const NEVER := -99999999      # “从没有过”的时间戳。公元前的年份是负数，拿 0、-1、-99 当“从没有过”会出错

func mstamp() -> int:
	return year * 12 + month


func at_war(a: String, b: String) -> bool:
	return a != b and factions.has(a) and factions.has(b) and factions[a].get("war", {}).has(b)


func in_truce(a: String, b: String) -> bool:
	return factions.has(a) and factions[a].get("truce", {}).has(b) and int(factions[a].truce[b]) > mstamp()


# 正与哪几家交战（已亡的不算）
func wars_of(f: String) -> Array:
	var out: Array = []
	if factions.has(f):
		for o in factions[f].get("war", {}).keys():
			if factions.has(o) and not faction_cities(o).is_empty():
				out.append(o)
	return out


# 与 f 接壤的各家
func neighbors(f: String) -> Array:
	var out: Array = []
	for c in faction_cities(f):
		for n in adj[c]:
			var o := str(cities[n].f)
			if o != f and o != "" and factions.has(o) and not out.has(o):
				out.append(o)
	return out


func _power(f: String) -> float:
	var t := 0.0
	for c in faction_cities(f):
		t += float(cities[c].troops)
	return t


# f 对 o 的边境上，最有把握的一处进攻有几成胜算（与 plan_attack 同一把尺）
func _war_edge(f: String, o: String) -> float:
	var best := 0.0
	for c in faction_cities(f):
		var t := int(cities[c].troops)
		if t < 100:
			continue
		var force := t * 0.65
		if f != "player":      # 与 plan_attack 一样，算上府库能临阵募来的兵
			force += minf(force, treasury(f) * 0.5 / RECRUIT_COST)
		var pa := force * (1.0 + best_lead(city_gens(c)) / 150.0)
		for n in adj[c]:
			if str(cities[n].f) == o:
				best = maxf(best, pa / (maxf(float(cities[n].troops), 6.0) * (1.0 + best_lead(city_gens(n)) / 150.0) * 1.15))
	return best


# ───────────── 各家的府库：城池村落的岁入养兵，有余钱就募兵、出征 ─────────────

const UPKEEP := 0.22          # 每个兵每月的饷（金）
const RECRUIT_COST := 5.0     # 募一个兵要几金（与你在城里征兵同价）
const MARCH_COST := 0.25      # 大军开拔，每个兵要几金

func treasury(f: String) -> int:
	return int(factions[f].get("gold", 0)) if factions.has(f) else 0


# 一家每月的岁入：与你做君主时同一把尺；地盘越大，层层克扣越多（大国不至于无限膨胀）
func realm_income(f: String) -> int:
	var cs := faction_cities(f)
	var n := 0.0
	for c in cs:
		n += float(DB.CITY_INCOME[clampi(int(cities[c].size), 1, 3)])
		if capital_of(f) == c:
			n += DB.CAPITAL_INCOME
		n += 14.0 * city_villages_n(c)
	return int(n / (1.0 + cs.size() / 70.0))


var _vill_n := {}

func city_villages_n(c: String) -> int:
	if _vill_n.is_empty():
		for v in villages:
			_vill_n[str(villages[v].city)] = int(_vill_n.get(str(villages[v].city), 0)) + 1
	return int(_vill_n.get(c, 0))


func realm_troops(f: String) -> int:
	var t := 0
	for c in faction_cities(f):
		t += int(cities[c].troops)
	return t


# 每月：各家收税、发饷；发不出饷兵就散；有余钱先补前线的城，再补后方
func _realm_economy() -> void:
	for f in factions.keys():
		if f == "player":
			continue
		var cs := faction_cities(f)
		if cs.is_empty():
			continue
		var gold := treasury(f) + realm_income(f) - vassal_tribute(f) - int(realm_troops(f) * UPKEEP)      # 向你称臣的：先把贡赋交了
		if not factions[f].has("gold"):
			gold += 60 * cs.size()      # 开局各家都有些家底
		if gold < 0:
			for c in cs:      # 欠饷：各城的兵开小差
				cities[c].troops = maxi(6, int(int(cities[c].troops) * 0.94))
			factions[f]["gold"] = 0
			continue
		# 募兵：留三成家底，其余拿去招人。挨着交战敌国的城最先补，其次是挨着别家的，最后是腹地
		var front: Array = []
		var edge: Array = []
		var rear: Array = []
		for c in cs:
			var kind := 0
			for n in adj[c]:
				var o := str(cities[n].f)
				if o == f:
					continue
				if at_war(f, o):
					kind = 2
					break
				kind = maxi(kind, 1)
			[rear, edge, front][kind].append(c)
		var budget := gold * 0.7
		for c in front + edge + rear:
			if budget < RECRUIT_COST:
				break
			var room := int(cities[c].cap) - int(cities[c].troops)
			if room <= 0:
				continue
			var n2 := mini(room, mini(int(budget / RECRUIT_COST), 30 + int(cities[c].size) * 20))
			_merge_troops(c, n2, 0.0)      # 新补的都是新兵
			budget -= n2 * RECRUIT_COST
			gold -= int(n2 * RECRUIT_COST)
		factions[f]["gold"] = gold
	for c in cities:      # 你的城、无主的城：照旧慢慢有人来投
		if str(cities[c].f) == "player" or not factions.has(str(cities[c].f)):
			var t := int(cities[c].troops)
			if t < int(cities[c].cap):
				_merge_troops(c, mini(int(cities[c].cap), t + 3 + int(t * 0.03)) - t, 0.0)


# ───────────── 附属国：小国向强邻称臣 ─────────────

# f 的宗主（没有则空）
func overlord(f: String) -> String:
	if not factions.has(f):
		return ""
	var o := str(factions[f].get("lord_f", ""))
	return o if (o != "" and factions.has(o)) else ""


func vassals(f: String) -> Array:
	var out: Array = []
	for v in factions:
		if overlord(v) == f:
			out.append(v)
	return out


# 两家是不是宗藩（谁是谁的附属都算）
func bound(a: String, b: String) -> bool:
	return overlord(a) == b or overlord(b) == a


# v 向 o 称臣：罢兵，随宗主的战事，自己原先的仗就此停下
func submit(v: String, o: String, quiet := false) -> void:
	if v == o or not factions.has(v) or not factions.has(o) or overlord(o) != "":
		return
	make_peace(v, o, 1, true)
	for w in vassals(v):      # 自己的附庸改投新宗主
		factions[w]["lord_f"] = o
	factions[v]["lord_f"] = o
	factions[v].erase("trib")
	factions[v]["vloy"] = 60
	for w in wars_of(v):
		if not at_war(o, w):
			make_peace(v, w, 6, true)
	for w in wars_of(o):
		declare_war(v, w, true)
	_border_cache.clear()
	if quiet:
		return
	add_log(Lang.t("【称臣】%s向%s称臣，成为附属国。") % [fname(v), fname(o)])
	if player.started and str(player.f) != "" and (v == str(player.f) or o == str(player.f)):
		notices.append(Lang.t("【称臣】\n\n%s向%s称臣，成为附属国。\n\n宗藩之间互不攻伐；附属国随宗主的战事，每月向宗主纳贡。") % [fname(v), fname(o)])


# v 脱离宗主：翻脸成仇
func break_away(v: String, quiet := false) -> void:
	var o := overlord(v)
	if o == "":
		return
	factions[v].erase("lord_f")
	declare_war(v, o, true)
	if quiet:
		return
	add_log(Lang.t("【叛离】%s脱离%s，两家开战。") % [fname(v), fname(o)])
	if player.started and str(player.f) != "" and (v == str(player.f) or o == str(player.f)):
		notices.append(Lang.t("【叛离】\n\n%s不再奉%s为宗主，两家开战！") % [fname(v), fname(o)])


# 每月：撑不住的小国向打它的强邻称臣；宗主弱了，附属国会叛
func _vassal_month() -> void:
	for f in factions.keys():
		if f == "player" or not factions.has(f) or faction_cities(f).is_empty():
			continue
		var o := overlord(f)
		if o != "":
			if o != "player" and _power(f) > _power(o) * 0.8 and rng.randf() < 0.05:      # 你的附属国看忠诚，另算
				break_away(f)
			continue
		if not vassals(f).is_empty() or faction_cities(f).size() > 2:
			continue
		for w in wars_of(f):
			if overlord(w) != "" or not at_war(f, w) or mstamp() - int(factions[f].war[w]) < 3:
				continue
			if _power(w) > _power(f) * 4.0 and vassals(w).size() < 3 and rng.randf() < 0.06:
				submit(f, w)
				break


# 你与附属国、宗主之间的贡赋
func _tribute_month() -> void:
	var o := overlord("player")
	if o != "":
		var pay := mini(int(player.gold), int(income() * 0.2))
		if pay > 0:
			player.gold = int(player.gold) - pay
			book("trib_out", -pay)
			add_log(Lang.t("向宗主%s纳贡 %d 金。") % [fname(o), pay])
	var got := 0
	for v in vassals("player"):
		got += vassal_tribute(v)
	if got > 0:
		player.gold = int(player.gold) + got
		book("trib_in", got)
		add_log(Lang.t("附属国进贡 %d 金。") % got)


# ───── 你的附属国：贡赋几成、忠诚几何 ─────

# 贡赋占它岁入的几成（一成到十成，默认两成）
func vassal_rate(v: String) -> float:
	return clampf(float(factions[v].get("trib", 0.2)), 0.1, 1.0) if factions.has(v) else 0.0


# 它每月交给你多少（不是你的附属国就是 0）
func vassal_tribute(v: String) -> int:
	if overlord(v) != "player":
		return 0
	return int(realm_income(v) * vassal_rate(v))


func vassal_loy(v: String) -> int:
	return int(factions[v].get("vloy", 60)) if factions.has(v) else 0


# 忠诚每月滑向这个数：贡赋越重越低；交情好、你兵威盛则高
func vassal_loy_target(v: String) -> int:
	var t := 85.0 - vassal_rate(v) * 100.0 * 0.75 + int(dip(v).rel) / 4.0
	t += clampf((_power("player") / maxf(1.0, _power(v)) - 2.0) * 4.0, -15.0, 15.0)
	return clampi(int(t), 0, 100)


func vassal_loy_name(n: int) -> String:
	if n >= 70:
		return Lang.t("恭顺")
	if n >= 45:
		return Lang.t("安分")
	if n >= 25:
		return Lang.t("怨望")
	return Lang.t("将叛")


# 改贡赋：每加一成，忠诚立刻掉 5；减则涨 3
func act_vassal_rate(v: String, step: int) -> String:
	if not is_lord() or overlord(v) != "player":
		return Lang.t("%s并非你的附属国。") % fname(v)
	var was := roundi(vassal_rate(v) * 10.0)
	var now := clampi(was + step, 1, 10)
	if now == was:
		return ""
	factions[v]["trib"] = now / 10.0
	factions[v]["vloy"] = clampi(vassal_loy(v) + (-5 if now > was else 3) * absi(now - was), 0, 100)
	add_log(Lang.t("你把%s的贡赋定为岁入的 %d 成（每月 %d 金）。") % [fname(v), now, vassal_tribute(v)])
	changed.emit()
	return ""


# 讨伐自己的附属国：师出无名，天下侧目
func act_attack_vassal(v: String) -> String:
	if not is_lord() or overlord(v) != "player":
		return Lang.t("%s并非你的附属国。") % fname(v)
	factions[v].erase("lord_f")
	declare_war("player", v, true)
	dip(v).rel = -60
	dip(v).pact = 0
	for o in factions:
		if o != v:
			_rel_add(o, -10)
	for w in vassals("player"):      # 别的附属国兔死狐悲
		factions[w]["vloy"] = maxi(0, vassal_loy(w) - 15)
	for g in my_gens():
		if trait_of(g) == "loyal":
			gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - 4)
	add_log(Lang.t("你废了与%s的宗藩之约，发兵讨伐。") % fname(v))
	changed.emit()
	return Lang.t("【讨伐】\n\n你废了与%s的宗藩之约，向它宣战！\n\n各家对你的观感都差了一截；其余附属国人人自危（忠诚 -15）。") % fname(v)


# 每月：附属国的忠诚朝底线挪两步；太低就叛
func _vassal_loy_month() -> void:
	for v in vassals("player"):
		var loy := vassal_loy(v)
		var t := vassal_loy_target(v)
		loy += clampi(t - loy, -2, 2)
		factions[v]["vloy"] = loy
		if loy < 25 and rng.randf() < 0.12 + (25 - loy) / 100.0:
			break_away(v)
		elif loy < 30 and t < 30 and int(factions[v].get("vwarn", NEVER)) + 6 <= mstamp():
			factions[v]["vwarn"] = mstamp()
			notices.append(Lang.t("【附属国离心】\n\n%s对你日渐不满（忠诚 %d·%s），再这样下去就要叛了。\n\n到“外交”里减些贡赋、送几次礼，或者干脆发兵讨伐。") % [fname(v), loy, vassal_loy_name(loy)])


# 君主：向一家称臣
func act_submit(f: String) -> String:
	if not is_lord() or not factions.has(f) or f == "player":
		return Lang.t("无从称臣。")
	if overlord("player") != "":
		return Lang.t("你已奉%s为宗主。") % fname(overlord("player"))
	if overlord(f) != "":
		return Lang.t("%s自己也是别家的附属国，受不起你的降表。") % fname(f)
	if _power(f) < _power("player") * 0.8:
		return Lang.t("%s的兵马还不如你，不敢受你的降表。") % fname(f)
	submit("player", f, true)
	dip(f).rel = maxi(int(dip(f).rel), 30)
	dip(f).pact = 0
	add_log(Lang.t("你向%s称臣，成为附属国。") % fname(f))
	changed.emit()
	return Lang.t("【称臣】\n\n你向%s递了降表，从此奉它为宗主。\n\n好处：它不再打你，它的城放你进，敌军来犯时接壤的宗主可能发兵来救；你原先的仗都停了。\n代价：每月两成岁入作贡；它与谁开战，你也跟着开战；不能与它为敌。\n\n羽翼丰满之后，可以在“外交”里脱离宗主——那就是翻脸开战。") % fname(f)


func act_break_away() -> String:
	var o := overlord("player")
	if not is_lord() or o == "":
		return Lang.t("你并无宗主。")
	break_away("player", true)
	dip(o).rel = -60
	for g in my_gens():
		if trait_of(g) == "loyal":
			gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - 6)
	add_log(Lang.t("你脱离%s，重新自立。") % fname(o))
	changed.emit()
	return Lang.t("【叛离】\n\n你不再奉%s为宗主，两家开战！") % fname(o)


# 一家没了（或重新立旗之前）：各家账上与它有关的战和、宗藩都抹掉
func _forget_faction(f: String) -> void:
	for o in factions:
		for k in ["war", "truce"]:
			if factions[o].has(k):
				factions[o][k].erase(f)
		if str(factions[o].get("lord_f", "")) == f:
			factions[o].erase("lord_f")
	factions.erase(f)


func declare_war(a: String, b: String, quiet := false) -> void:
	if a == b or not factions.has(a) or not factions.has(b) or at_war(a, b) or bound(a, b):
		return
	for pr in [[a, b], [b, a]]:
		if not factions[pr[0]].has("war"):
			factions[pr[0]]["war"] = {}
		factions[pr[0]].war[pr[1]] = mstamp()
		if factions[pr[0]].has("truce"):
			factions[pr[0]].truce.erase(pr[1])
	if (a == "player" or b == "player") and player.has("diplo"):      # 盟约随之作废
		var o := b if a == "player" else a
		if player.diplo.has(o):
			player.diplo[o].pact = 0
			player.diplo[o]["trade"] = 0
	for pr2 in [[a, b], [b, a]]:      # 附属国跟着宗主开战
		for v in vassals(str(pr2[0])):
			declare_war(v, str(pr2[1]), true)
	_border_cache.clear()
	if quiet:
		return
	add_log(Lang.t("【宣战】%s向%s宣战。") % [fname(a), fname(b)])
	if player.started and str(player.f) != "" and (a == str(player.f) or b == str(player.f)):
		var foe := b if a == str(player.f) else a
		notices.append(Lang.t("【宣战】\n\n%s向%s宣战！\n\n从此%s的城池、兵马都是敌人：遇上了就是一仗，它的城也不再放你进去。") % [fname(a), fname(b), fname(foe)])


func make_peace(a: String, b: String, months := 12, quiet := false) -> void:
	if not at_war(a, b):
		return
	for pr in [[a, b], [b, a]]:
		factions[pr[0]].war.erase(pr[1])
		if not factions[pr[0]].has("truce"):
			factions[pr[0]]["truce"] = {}
		factions[pr[0]].truce[pr[1]] = mstamp() + months
	for p in World.parties.duplicate():      # 已在路上的大军收兵
		if p.kind == "army" and ((str(p.f) == a and str(cities[str(p.b.to)].f) == b) or (str(p.f) == b and str(cities[str(p.b.to)].f) == a)):
			_army_home(p)
			World.remove(p)
	for pr3 in [[a, b], [b, a]]:      # 附属国跟着宗主罢兵
		for v in vassals(str(pr3[0])):
			make_peace(v, str(pr3[1]), months, true)
	_border_cache.clear()
	if quiet:
		return
	add_log(Lang.t("【罢兵】%s与%s议和，停战 %d 个月。") % [fname(a), fname(b), months])
	if player.started and str(player.f) != "" and (a == str(player.f) or b == str(player.f)):
		notices.append(Lang.t("【罢兵】\n\n%s与%s议和，停战 %d 个月。\n\n停战期内两家互不攻伐。") % [fname(a), fname(b), months])


# 开局：各家都与一个邻国交着兵，天下才动得起来
func _war_init() -> void:
	var fs: Array = factions.keys()
	fs.sort()
	for f in fs:
		if f == "player" or not wars_of(f).is_empty():
			continue
		var nb := neighbors(f)
		if nb.is_empty():
			continue
		nb.sort()
		declare_war(f, str(nb[rng.randi() % nb.size()]), true)


# 每月：打久了的议和，闲着的挑一个打得过的邻国开战
func _war_month() -> void:
	for f in factions.keys():
		if f == "player" or not factions.has(f) or faction_cities(f).is_empty():
			continue
		for o in factions[f].get("war", {}).keys():      # 对头已亡：这一页翻过去
			if not factions.has(o) or faction_cities(o).is_empty():
				factions[f].war.erase(o)
		var ws := wars_of(f)
		for o in ws:
			if o == "player" or f > o:      # 每一对只掷一次；与你的战事要你自己去谈
				continue
			if not at_war(f, o) or overlord(f) != "" or overlord(o) != "":
				continue      # 这一轮里已经跟着别家罢了兵；附属国的战和由宗主定
			var months := mstamp() - int(factions[f].war[o])
			# 谁也啃不动谁了就罢兵；还有便宜可占的接着打
			if months < 8:
				continue
			var roll := rng.randf()
			if roll < 0.03 or (roll < 0.25 and _war_edge(f, o) < 0.95 and _war_edge(o, f) < 0.95):
				make_peace(f, o)
		ws = wars_of(f)
		if overlord(f) != "":
			continue      # 附属国的战和由宗主定
		var nc := faction_cities(f).size()
		var idle: bool = ws.is_empty()      # 四境无事的一家坐不住：很快会找个邻国开战，胜算差些也肯打
		if ws.size() >= (2 if nc < 4 else (3 if nc < 10 else 4)) or rng.randf() > (0.6 if idle else 0.25):
			continue
		var best := ""
		var best_r := 0.75 if idle else 1.0
		for o in neighbors(f):
			if at_war(f, o) or in_truce(f, o) or bound(f, o) or (o == "player" and allied(f)):
				continue
			var r := _war_edge(f, o)      # 挑边境上最有便宜可占的一家
			if o == "player" and player.has("diplo") and player.diplo.has(f):
				r *= clampf(1.0 - int(player.diplo[f].rel) / 120.0, 0.4, 1.6)      # 交情好的不轻易翻脸
			if r > best_r:
				best_r = r
				best = o
		if best != "":
			declare_war(f, best)


# 这一家与你（你所在的一家）眼下是什么关系：[说法, 颜色]
func stance(f: String) -> Array:
	var mine := str(player.f)
	if not player.started:
		return [Lang.t("—"), Color("#b8ad98")]
	if mine == "":      # 在野：只有私怨
		var rv := int(player.get("diplo", {}).get(f, {}).get("rel", 0))
		if rv <= GRUDGE:
			return [Lang.t("通缉 %d") % rv, Color("#ff8a7a")]
		return [(Lang.t("%s %d") % [rel_name(rv), rv]) if rv != 0 else Lang.t("—"), Color("#ffb0a0") if rv < 0 else Color("#b8ad98")]
	if f == mine:
		return [Lang.t("本家"), Color("#ffd98a")]
	if overlord(mine) == f:
		return [Lang.t("宗主"), Color("#8ad8ff")]
	if overlord(f) == mine:
		return [Lang.t("附属国"), Color("#8ad8ff")]
	if at_war(f, mine):
		return [Lang.t("⚔ 交战 %d 月") % (mstamp() - int(factions[mine].war[f])), Color("#ff8a7a")]
	if allied(f):
		return [Lang.t("盟友"), Color("#8ad8ff")]
	if in_truce(f, mine):
		return [Lang.t("停战 余 %d 月") % (int(factions[mine].truce[f]) - mstamp()), Color("#b8e6a0")]
	return [Lang.t("和平"), Color("#e8e0d0")]


# 与你有过交道的人：交情不为零的，外加你的主公；深的在前
func known_people() -> Array:
	var out: Array = []
	for g in player.get("rel", {}).keys():
		if gens.has(g) and bond(g) != 0:
			out.append(g)
	var ld := my_lord()
	if gens.has(ld) and not out.has(ld):
		out.append(ld)
	out.sort_custom(func(a, b): return bond(a) > bond(b) if bond(a) != bond(b) else a < b)
	return out


# 在人麾下：劝主公向一家邻国开战。交情深、边境上有便宜可占，主公才听得进
func urge_chance(f: String) -> float:
	var mine := str(player.f)
	if my_lord() == "" or not factions.has(f) or at_war(mine, f) or bound(mine, f):
		return 0.0
	var p := 0.25 + bond(my_lord()) / 100.0 + clampf((_war_edge(mine, f) - 0.8) * 0.5, -0.3, 0.4)
	if in_truce(mine, f):
		p -= 0.4
	if wars_of(mine).is_empty():
		p += 0.2      # 正闲着
	return clampf(p + int(player.rank) * 0.03, 0.02, 0.95)


func act_urge_war(f: String) -> String:
	var ld := my_lord()
	var mine := str(player.f)
	if ld == "" or not factions.has(f) or at_war(mine, f) or bound(mine, f):
		return Lang.t("无从进言。")
	if int(player.get("urge_m", NEVER)) == mstamp():
		return Lang.t("这个月已经进过言了，%s不耐烦再听。下个月再说。") % ld
	player["urge_m"] = mstamp()
	if rng.randf() < urge_chance(f):
		declare_war(mine, f)
		bond_add(ld, 2)
		changed.emit()
		return Lang.t("【进言】\n\n你力陈%s可伐。%s沉吟片刻，拍案道：“就依你！”\n\n%s向%s宣战。去请战，或等主公点将。") % [fname(f), ld, fname(mine), fname(f)]
	bond_add(ld, -2)
	changed.emit()
	return Lang.t("【进言】\n\n你力陈%s可伐，%s摆摆手：“时机未到，不必多言。”\n\n（交情深些、边境上兵力占优时更容易说动；一个月只能进言一次。）") % [fname(f), ld]


# 君主：向一家宣战
func act_declare(f: String) -> String:
	if not is_lord() or not factions.has(f) or f == "player":
		return Lang.t("无从宣战。")
	if at_war("player", f):
		return Lang.t("两家已在交战。")
	if allied(f):
		return Lang.t("%s是盟友。要打，须先毁约。") % fname(f)
	var broke := in_truce("player", f)
	declare_war("player", f, true)
	_rel_add(f, -40)
	if broke:      # 停战期内翻脸：天下人都看着
		for o in factions:
			if o != f:
				_rel_add(o, -10)
	add_log(Lang.t("你向%s宣战。") % fname(f))
	changed.emit()
	return Lang.t("【宣战】\n\n你向%s宣战！%s") % [fname(f), Lang.t("\n\n停战之约墨迹未干就翻了脸，各家对你的观感都差了一截。") if broke else ""]


# 议和时一方赔给另一方的数：看两家里小的那家有几座城
func indemnity(f: String) -> int:
	return 100 + 60 * mini(faction_cities("player").size(), faction_cities(f).size())


# term：0 白和；1 你赔款求和；-1 要它赔款
func peace_chance(f: String, term := 0) -> float:
	if not at_war("player", f):
		return 0.0
	var months := mstamp() - int(factions["player"].war[f])
	var p := 0.15 + int(dip(f).rel) / 200.0 + minf(0.3, months * 0.02)
	var r := _power("player") / maxf(1.0, _power(f))
	p += clampf((r - 1.0) * 0.25, -0.25, 0.35)      # 你强它肯和，你弱它不肯罢手
	if wars_of(f).size() >= 2:
		p += 0.2                                    # 它腹背受敌
	if term > 0:
		p += 0.35
	elif term < 0:
		p -= 0.3
	return clampf(p, 0.03 if term >= 0 else 0.0, 0.95 if term > 0 else 0.9)


# 君主：遣使议和
func act_peace(f: String, term := 0) -> String:
	if not is_lord() or not at_war("player", f):
		return Lang.t("两家并未交战。")
	var d := dip(f)
	if int(d.cool) > 0:
		return Lang.t("%s刚回绝过你，%d 个月后再议。") % [fname(f), int(d.cool)]
	var pay := indemnity(f)
	if term > 0 and int(player.gold) < pay:
		return Lang.t("府库不足 %d 金。") % pay
	if rng.randf() < peace_chance(f, term):
		make_peace("player", f, 12, true)
		d.rel = maxi(int(d.rel), -10)
		var extra := ""
		if term > 0:
			player.gold = int(player.gold) - pay
			factions[f]["gold"] = treasury(f) + pay
			book("indem", -pay)
			extra = Lang.t("\n你赔了 %d 金。") % pay
		elif term < 0:
			var got := mini(pay, maxi(pay / 2, treasury(f)))
			factions[f]["gold"] = maxi(0, treasury(f) - got)
			player.gold = int(player.gold) + got
			book("indem", got)
			extra = Lang.t("\n它赔了你 %d 金。") % got
		add_log(Lang.t("你与%s议和，停战十二个月。") % fname(f))
		changed.emit()
		return Lang.t("【罢兵】\n\n%s答应议和，停战 12 个月。\n\n停战期内两家互不攻伐；期满后各凭本事。") % fname(f) + extra
	d.cool = 3
	if term < 0:
		d.rel = maxi(-100, int(d.rel) - 5)
	changed.emit()
	return Lang.t("%s回绝了你的议和之请。\n\n（打几场胜仗、送几次礼，或等它别处也起了战事再谈。）") % fname(f)


# ───── 互市：两家通商，各得其利 ─────

const TRADE_MONTHS := 24

func trading(f: String) -> bool:
	return player.f == "player" and factions.has(f) and int(player.get("diplo", {}).get(f, {}).get("trade", 0)) > 0


func trade_gain(f: String) -> int:
	return 10 + 8 * mini(faction_cities("player").size(), faction_cities(f).size())


func trade_chance(f: String) -> float:
	if at_war("player", f):
		return 0.0
	var p := 0.45 + int(dip(f).rel) / 120.0
	if borders(f, "player"):
		p += 0.1      # 接壤的商路近
	if allied(f):
		p += 0.3
	return clampf(p, 0.05, 0.95)


func act_trade_pact(f: String) -> String:
	if not is_lord() or not factions.has(f) or at_war("player", f):
		return Lang.t("无从遣使。")
	var d := dip(f)
	if int(d.get("ask", 0)) > 0:
		return Lang.t("%s刚回绝过你，%d 个月后再议。") % [fname(f), int(d.ask)]
	if rng.randf() < trade_chance(f):
		d["trade"] = TRADE_MONTHS
		_rel_add(f, 5)
		add_log(Lang.t("你与%s开了互市，为期两年。") % fname(f))
		changed.emit()
		return Lang.t("【互市】\n\n%s答应开关通商，为期 %d 个月。\n\n每月得利 %d 金（看两家里小的那家有几座城），关系也会慢慢走近；\n两家一旦开战，互市即止。") % [fname(f), TRADE_MONTHS, trade_gain(f)]
	d["ask"] = 2
	changed.emit()
	return Lang.t("%s无意与你通商。\n\n（关系好些再谈。）") % fname(f)


# 每月：互市进账，到期知会
func _trade_month() -> void:
	var got := 0
	for f in player.get("diplo", {}).keys():
		var d: Dictionary = player.diplo[f]
		d["ask"] = maxi(0, int(d.get("ask", 0)) - 1)
		if int(d.get("trade", 0)) <= 0 or not factions.has(f) or faction_cities(f).is_empty():
			continue
		got += trade_gain(f)
		d.trade = int(d.trade) - 1
		if int(d.rel) < 50:
			d.rel = int(d.rel) + 1
		if int(d.trade) == 0:
			add_log(Lang.t("与%s的互市期满。") % fname(f))
	if got > 0:
		player.gold = int(player.gold) + got
		book("trade", got)
		add_log(Lang.t("互市得利 %d 金。") % got)


# ───── 邀盟友共伐 ─────

# f 这个盟友可以邀来一起打的：你的敌人里，它还没开战、也不是它宗藩的
func call_targets(f: String) -> Array:
	var out: Array = []
	if not allied(f) or overlord(f) != "":
		return out
	for t in wars_of("player"):
		if t != f and not at_war(f, t) and not bound(f, t):
			out.append(t)
	return out


func call_chance(f: String, t: String) -> float:
	var p := 0.25 + int(dip(f).rel) / 200.0 + clampf((_war_edge(f, t) - 0.8) * 0.5, -0.3, 0.35)
	p += 0.15 if borders(f, t) else -0.2      # 够不着的不愿空担一个名
	if wars_of(f).size() >= 2:
		p -= 0.2
	if in_truce(f, t):
		p -= 0.25
	return clampf(p, 0.02, 0.9)


func act_call_ally(f: String, t: String) -> String:
	if not is_lord() or not call_targets(f).has(t):
		return Lang.t("无从相邀。")
	var d := dip(f)
	if int(d.get("ask", 0)) > 0:
		return Lang.t("%s刚回绝过你，%d 个月后再议。") % [fname(f), int(d.ask)]
	if rng.randf() < call_chance(f, t):
		declare_war(f, t, true)
		_rel_add(f, 5)
		add_log(Lang.t("【共伐】%s应你之邀，向%s宣战。") % [fname(f), fname(t)])
		changed.emit()
		return Lang.t("【共伐】\n\n%s应你之邀，向%s宣战！\n\n它自己拿主意怎么打；%s从此两面受敌。") % [fname(f), fname(t), fname(t)]
	d["ask"] = 3
	changed.emit()
	return Lang.t("%s推说兵马未齐，不肯出兵打%s。\n\n（它与对方接壤、边境上占优、手头没有别的仗时更容易答应。）") % [fname(f), fname(t)]


# ───── 劝降：要一家向你称臣 ─────

func vassal_chance(f: String) -> float:
	if not factions.has(f) or overlord(f) != "" or overlord("player") != "" or not vassals(f).is_empty():
		return 0.0
	var r := _power("player") / maxf(1.0, _power(f))
	if r < 2.0:
		return 0.0
	var p := (r - 2.0) * 0.12 + int(dip(f).rel) / 300.0
	if at_war("player", f):
		p += 0.15 + minf(0.2, (mstamp() - int(factions["player"].war[f])) * 0.02)      # 兵临城下才低得下头
	elif not borders(f, "player"):
		p -= 0.2
	if faction_cities(f).size() <= 2:
		p += 0.1
	if vassals("player").size() >= 3:
		p -= 0.2
	return clampf(p, 0.0, 0.85)


func act_demand_vassal(f: String) -> String:
	if not is_lord() or vassal_chance(f) <= 0.0:
		return Lang.t("%s不会向你低头。") % fname(f)
	var d := dip(f)
	if int(d.get("ask", 0)) > 0:
		return Lang.t("%s刚回绝过你，%d 个月后再议。") % [fname(f), int(d.ask)]
	if rng.randf() < vassal_chance(f):
		submit(f, "player", true)
		d.rel = maxi(int(d.rel), 20)
		d.pact = 0
		add_log(Lang.t("【称臣】%s向你称臣，成为附属国。") % fname(f))
		changed.emit()
		return Lang.t("【称臣】\n\n%s递来降表，奉你为宗主！\n\n它每月拿岁入的两成进贡，随你的战事出兵；宗藩之间互不攻伐。\n你若弱下去，它会叛。") % fname(f)
	d["ask"] = 4
	_rel_add(f, -10)
	changed.emit()
	return Lang.t("%s的君臣怒斥来使，把劝降书掷还。\n\n（兵力压过它越多、打得它越久越容易成。）") % fname(f)


# ───── 离间：挑动两家开战 ─────

const DISCORD_COST := 150

# f 的邻国里，可以挑它去打的
func discord_targets(f: String) -> Array:
	var out: Array = []
	if not factions.has(f) or overlord(f) != "":
		return out
	for o in neighbors(f):
		if o != "player" and not at_war(f, o) and not bound(f, o) and not in_truce(f, o):
			out.append(o)
	return out


func discord_chance(f: String, o: String) -> float:
	var p := 0.3 + clampf((_war_edge(f, o) - 0.7) * 0.4, -0.2, 0.3)
	if wars_of(f).is_empty():
		p += 0.1
	elif wars_of(f).size() >= 2:
		p -= 0.15
	return clampf(p, 0.05, 0.75)


func act_discord(f: String, o: String) -> String:
	if not is_lord() or not discord_targets(f).has(o):
		return Lang.t("无从下手。")
	if int(player.get("discord_m", NEVER)) == mstamp():
		return Lang.t("细作这个月已经派出去过了，下个月再说。")
	if int(player.gold) < DISCORD_COST:
		return Lang.t("府库不足 %d 金。") % DISCORD_COST
	player.gold = int(player.gold) - DISCORD_COST
	book("envoy", -DISCORD_COST)
	player["discord_m"] = mstamp()
	if rng.randf() < discord_chance(f, o):
		declare_war(f, o, true)
		add_log(Lang.t("【离间】流言四起，%s向%s宣战。") % [fname(f), fname(o)])
		changed.emit()
		return Lang.t("【离间】\n\n细作散布流言、伪造书信，%s果然中计，向%s宣战！") % [fname(f), fname(o)]
	var caught := rng.randf() < 0.5
	if caught:
		_rel_add(f, -20)
		_rel_add(o, -10)
	changed.emit()
	return Lang.t("【离间】\n\n%s没有上当。") % fname(f) + (Lang.t("\n细作还被拿住了，供出是你主使——两家对你的观感都差了。") if caught else Lang.t("\n好在细作全身而退，没人知道是谁的手笔。"))


# ───── 别家主动来使：求和、求盟、请互市、勒索 ─────

func offers() -> Array:
	if not player.has("offers"):
		player["offers"] = []
	return player.offers


func _set_truce(a: String, b: String, months: int) -> void:
	for pr in [[a, b], [b, a]]:
		if not factions[pr[0]].has("truce"):
			factions[pr[0]]["truce"] = {}
		factions[pr[0]].truce[pr[1]] = mstamp() + months


# 每月：至多来一拨使者
func _diplo_offers() -> void:
	if not is_lord() or autopilot or not offers().is_empty():
		return
	var fs: Array = other_factions()
	fs.shuffle()
	for f in fs:
		var d := dip(f)
		if overlord(f) != "" or bound("player", f) or int(d.get("sent", NEVER)) + 6 > mstamp():
			continue
		var o := {}
		if at_war("player", f):
			var months := mstamp() - int(factions["player"].war[f])
			var pc := peace_chance(f)
			if months >= 4 and pc >= 0.55 and rng.randf() < 0.3:
				o = {"kind": "peace", "f": f, "gold": (mini(indemnity(f), maxi(indemnity(f) / 2, treasury(f))) if pc >= 0.75 else 0)}
		elif not allied(f):
			var strong: bool = _power(f) > _power("player") * 2.5 and borders(f, "player") and not in_truce("player", f)
			if strong and int(d.rel) < 10 and _war_edge(f, "player") > 1.2 and rng.randf() < 0.1:
				o = {"kind": "demand", "f": f, "gold": clampi(income() * 2, 100, maxi(100, int(player.gold)))}
			elif int(d.rel) >= 30 and int(d.cool) <= 0 and ally_chance(f) >= 0.6 and rng.randf() < 0.15:
				o = {"kind": "ally", "f": f}
			elif int(d.rel) >= 15 and not trading(f) and rng.randf() < 0.1:
				o = {"kind": "trade", "f": f}
		elif not trading(f) and rng.randf() < 0.1:
			o = {"kind": "trade", "f": f}
		if not o.is_empty():
			d["sent"] = mstamp()
			offers().append(o)
			add_log(Lang.t("%s的使者到了。") % fname(f))
			return


func offer_valid(o: Dictionary) -> bool:
	if str(o.kind) == "legion":
		var lg := my_legion(int(o.id))
		return not lg.is_empty() and _legion_army("player", lg) == null and at_war("player", str(lg.foe))
	var f := str(o.f)
	if not is_lord() or not factions.has(f) or faction_cities(f).is_empty():
		return false
	match str(o.kind):
		"peace":
			return at_war("player", f)
		"demand", "ally":
			return not at_war("player", f) and not allied(f)
		"trade":
			return not at_war("player", f) and not trading(f)
	return false


func offer_text(o: Dictionary) -> String:
	if str(o.kind) == "legion":
		var lg := my_legion(int(o.id))
		return Lang.t("【军团上书·请饷】\n\n%s自%s上书：“臣欲进兵%s，%s。军中现有 %d 金，尚缺 %d 金，伏乞拨给。”\n\n（你府库现有 %d 金。）") % [str(lg.leader), str(lg.base), str(o.to),
			Lang.t("需开拔之资，并添募新兵 %d 人方有胜算") % int(o.levy) if int(o.levy) > 0 else Lang.t("兵已够用，只缺开拔之资"), int(lg.gold), int(o.gold), int(player.gold)]
	var f := str(o.f)
	match str(o.kind):
		"peace":
			return Lang.t("【来使·求和】\n\n%s遣使前来：“两家交兵日久，生灵涂炭，愿就此罢兵，停战一年。”") % fname(f) + (Lang.t("\n并愿奉上 %d 金，以表诚意。") % int(o.gold) if int(o.gold) > 0 else "")
		"ally":
			return Lang.t("【来使·求盟】\n\n%s遣使前来：“愿与贵国结为盟好，为期两年，互不侵犯，有难相救。”") % fname(f)
		"trade":
			return Lang.t("【来使·互市】\n\n%s遣使前来：“愿与贵国开关通商，为期两年。”\n\n每月可得利 %d 金。") % [fname(f), trade_gain(f)]
		"demand":
			return Lang.t("【来使·勒索】\n\n%s的使者昂然上殿：“我主带甲十万。贵国奉上 %d 金，可保半年无事；不然，兵戎相见！”\n\n（你府库现有 %d 金。）") % [fname(f), int(o.gold), int(player.gold)]
	return ""


func offer_labels(o: Dictionary) -> Array:
	match str(o.kind):
		"legion":
			return [Lang.t("准：拨 %d 金") % int(o.gold), Lang.t("不准")]
		"peace":
			return [Lang.t("准和"), Lang.t("回绝：接着打")]
		"ally":
			return [Lang.t("结盟"), Lang.t("婉拒")]
		"trade":
			return [Lang.t("准其互市"), Lang.t("婉拒")]
	return [Lang.t("忍辱纳金"), Lang.t("斥退来使")]


func answer_offer(yes: bool) -> String:
	if offers().is_empty():
		return ""
	var o: Dictionary = offers().pop_front()
	var f := str(o.f)
	if not offer_valid(o):
		return ""
	if str(o.kind) == "legion":
		var lg := my_legion(int(o.id))
		changed.emit.call_deferred()
		if yes and int(player.gold) >= int(o.gold):
			act_legion_fund(int(o.id), int(o.gold))
			lg["asked"] = -99
			return Lang.t("你拨给%s %d 金。%s领命，不日进兵。") % [legion_name(lg), int(o.gold), str(lg.leader)]
		if gens.has(str(lg.leader)):
			gens[lg.leader]["loy"] = clampi(int(gens[lg.leader].get("loy", 50)) - 2, 0, 100)
		return (Lang.t("府库拿不出 %d 金，") % int(o.gold) if yes else Lang.t("你驳回了请饷，")) + Lang.t("%s只得按兵不动（忠诚 -2）。") % str(lg.leader)
	var d := dip(f)
	changed.emit.call_deferred()
	match str(o.kind):
		"peace":
			if not yes:
				d.cool = 3
				return Lang.t("你回绝了%s的求和，战事继续。") % fname(f)
			make_peace("player", f, 12, true)
			d.rel = maxi(int(d.rel), -10)
			var got := mini(int(o.gold), treasury(f) + int(o.gold) / 2)
			if got > 0:
				factions[f]["gold"] = maxi(0, treasury(f) - got)
				player.gold = int(player.gold) + got
				book("indem", got)
			add_log(Lang.t("你与%s议和，停战十二个月。") % fname(f))
			return Lang.t("【罢兵】\n\n你准了%s的求和，停战 12 个月。") % fname(f) + (Lang.t("\n它赔了你 %d 金。") % got if got > 0 else "")
		"ally":
			if not yes:
				_rel_add(f, -5)
				return ""
			d.pact = PACT_MONTHS
			d.rel = maxi(int(d.rel), 40)
			add_log(Lang.t("你与%s%s，为期两年。") % [fname(f), Lang.t("结盟")])
			return Lang.t("【盟约】\n\n你与%s结盟，为期 %d 个月。\n\n盟约期内两家互不侵犯；\n敌军来犯你与盟友接壤的城池时，盟友可能发兵相助。") % [fname(f), PACT_MONTHS]
		"trade":
			if not yes:
				return ""
			d["trade"] = TRADE_MONTHS
			_rel_add(f, 5)
			add_log(Lang.t("你与%s开了互市，为期两年。") % fname(f))
			return ""
		"demand":
			if yes:
				var pay := mini(int(o.gold), int(player.gold))
				player.gold = int(player.gold) - pay
				factions[f]["gold"] = treasury(f) + pay
				book("indem", -pay)
				_set_truce("player", f, 6)
				for g in my_gens():
					if trait_of(g) == "proud":
						gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - 4)
				add_log(Lang.t("你向%s纳了 %d 金，换来半年太平。") % [fname(f), pay])
				return Lang.t("你命人抬出 %d 金。%s的使者满意而去——半年之内，它不会来犯。") % [pay, fname(f)]
			declare_war(f, "player", true)
			_rel_add(f, -20)
			for g in my_gens():
				gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + 2)
			add_log(Lang.t("【宣战】%s向%s宣战。") % [fname(f), fname("player")])
			return Lang.t("【宣战】\n\n你斥退来使，%s随即向你宣战！\n\n将士们倒是提气：主公没有低头。") % fname(f)
	return ""


# ───── 在人麾下：劝主公罢兵 ─────

func urge_peace_chance(f: String) -> float:
	var mine := str(player.f)
	if my_lord() == "" or not at_war(mine, f) or overlord(mine) != "" or overlord(f) != "":
		return 0.0
	var months := mstamp() - int(factions[mine].war[f])
	var p := 0.1 + bond(my_lord()) / 100.0 + minf(0.3, months * 0.03) + int(player.rank) * 0.03
	p -= clampf((_war_edge(mine, f) - 1.0) * 0.4, -0.2, 0.3)      # 正占着上风，主公不肯收手
	if wars_of(mine).size() >= 2:
		p += 0.15
	return clampf(p, 0.02, 0.9)


func act_urge_peace(f: String) -> String:
	var ld := my_lord()
	var mine := str(player.f)
	if ld == "" or urge_peace_chance(f) <= 0.0:
		return Lang.t("无从进言。")
	if int(player.get("urge_m", NEVER)) == mstamp():
		return Lang.t("这个月已经进过言了，%s不耐烦再听。下个月再说。") % ld
	player["urge_m"] = mstamp()
	if rng.randf() < urge_peace_chance(f):
		make_peace(mine, f)
		bond_add(ld, 1)
		changed.emit()
		return Lang.t("【进言】\n\n你力陈久战之弊。%s叹道：“也罢，且与%s罢兵。”\n\n两家停战 12 个月。") % [ld, fname(f)]
	bond_add(ld, -2)
	changed.emit()
	return Lang.t("【进言】\n\n你劝%s与%s罢兵，%s不悦：“未见胜负，岂可言和！”\n\n（仗打得久些、主公别处也有战事时更容易说动；一个月只能进言一次。）") % [ld, fname(f), ld]


# 以在野之身从某城出发
func begin_at(city: String) -> String:
	if not cities.has(city):
		return Lang.t("没有这座城。")
	player.city = city
	player.f = ""
	player.started = true
	player["pos"] = [float(cities[city].lon), float(cities[city].lat)]
	player["in_city"] = true
	grant_squad(8)      # 几名同乡跟着你
	player["goods"] = {"grain": 8}
	add_log(Lang.t("%s 自%s启程，闯荡天下。") % [player.name, city])
	changed.emit()
	return ""


# 每座城周围的村落：位置按城名固定生成，归属跟着城走
func _make_villages() -> void:
	villages.clear()
	var pts: Array = []      # 已占的地方：城与已建的村
	for c in cities:
		pts.append(Vector2(float(cities[c].lon), float(cities[c].lat)))
	for c in cities:
		var r := RandomNumberGenerator.new()
		r.seed = hash("v|" + c)
		var want := 2 if int(cities[c].size) <= 1 else 3
		var start := r.randi() % 4
		var made := 0
		var here := Vector2(float(cities[c].lon), float(cities[c].lat))
		for k in 12:
			if made >= want:
				break
			var sf: Array = DB.VILLAGE_SUFFIX[(start + k) % 4]
			if villages.has(c + str(sf[0])):
				continue
			var d := r.randf_range(0.95, 1.3) + (k / 4) * 0.12
			var at := here + Vector2(float(sf[1]) * d + r.randf_range(-0.35, 0.35), float(sf[2]) * d * 0.85 + r.randf_range(-0.3, 0.3))
			if World.is_sea(at) or not World.buildable(at):
				continue
			var clash := false
			for q in pts:
				if absf(q.x - at.x) < 0.9 and q.distance_to(at) < 0.85:      # 离哪座城、哪个村都不能太近
					clash = true
					break
			if clash:
				continue
			villages[c + str(sf[0])] = {"lon": at.x, "lat": at.y, "city": c, "vol": 20}
			pts.append(at)
			made += 1


# ───────────── 封地：村落分封给将领，有繁荣度，会被劫掠 ─────────────

const ME := "@me"      # 村子的 owner 是这个 = 你（在别人麾下时）的封地；空 = 君主直辖

func pros(v: String) -> int:
	return int(villages[v].get("pros", 50)) if villages.has(v) else 0


func _pros_add(v: String, d: int) -> void:
	if villages.has(v):
		villages[v]["pros"] = clampi(pros(v) + d, 5, 100)


func pros_name(x: int) -> String:
	if x < 25:
		return Lang.t("凋敝")
	if x < 45:
		return Lang.t("贫瘠")
	if x < 65:
		return Lang.t("寻常")
	if x < 85:
		return Lang.t("殷实")
	return Lang.t("富庶")


func village_owner(v: String) -> String:
	return str(villages[v].get("owner", "")) if villages.has(v) else ""


# 这个村子的领主叫什么（给人看）
func owner_name(v: String) -> String:
	var o := village_owner(v)
	var f := village_f(v)
	if o == ME:
		return str(player.name)
	if o != "" and gens.has(o):
		return o
	if f == "player":
		return str(player.name)
	return lord_of(f) if f != "" else Lang.t("无主")


func city_villages(c: String) -> Array:
	var out: Array = []
	for v in villages:
		if str(villages[v].city) == c:
			out.append(v)
	out.sort()
	return out


# 你的封地（在别人麾下时受封的村子）
func my_fiefs() -> Array:
	var out: Array = []
	for v in villages:
		if village_owner(v) == ME:
			out.append(v)
	out.sort()
	return out


func fiefs_of(g: String) -> Array:
	var out: Array = []
	for v in villages:
		if village_owner(v) == g:
			out.append(v)
	out.sort()
	return out


# 一个村子每月的租税
func fief_rent(v: String) -> int:
	return 10 + int(pros(v) * 0.8)


# 开局：各城的村子分给城里的将领，君主留一个直辖
func _assign_fiefs() -> void:
	for c in cities:
		var f := str(cities[c].f)
		var gs: Array = city_gens(c).filter(func(g): return g != lord_of(f))
		var vs := city_villages(c)
		for i in vs.size():
			villages[vs[i]]["pros"] = 40 + (hash(vs[i]) % 31)
			villages[vs[i]]["owner"] = str(gs[(i - 1) % gs.size()]) if (i > 0 and not gs.is_empty()) else ""


# 封地跟着城走：城易手、领主改换门庭，封地收回
func _fief_check() -> void:
	for v in villages:
		var o := village_owner(v)
		if o == "":
			continue
		var f := village_f(v)
		if o == ME:
			if my_lord() == "" or f != str(player.f):
				villages[v]["owner"] = ""
				notices.append(Lang.t("【封地】\n\n【%s】已不在你主家治下，这块封地没了。") % v)
		elif not gens.has(o) or str(gens[o].f) != f or str(gens[o].get("held", "")) != "":
			villages[v]["owner"] = ""


# 能有几块封地：百夫长一块，校尉两块，将军、太守三块
func fief_cap() -> int:
	if my_lord() == "":
		return 0
	return 3 if is_gov() else clampi(int(player.rank) - 2, 0, 3)


# 主公封你一个村子：挑离你最近、眼下由主公直辖的
func _grant_fief() -> String:
	if my_lord() == "" or my_fiefs().size() >= fief_cap():
		return ""
	var at: Vector2 = World.player_pos()
	var best := ""
	var bd := INF
	for v in villages:
		if village_f(v) == str(player.f) and village_owner(v) == "":
			var d := at.distance_to(Vector2(float(villages[v].lon), float(villages[v].lat)))
			if d < bd:
				bd = d
				best = v
	if best != "":
		villages[best]["owner"] = ME
		add_log(Lang.t("%s 受封%s。") % [player.name, best])
	return best


# 向主公讨封：交情够深才开得了口，开口要耗些情分
func act_ask_fief() -> String:
	var ld := my_lord()
	if ld == "":
		return Lang.t("你没有主公。")
	if my_fiefs().size() >= fief_cap():
		return Lang.t("以你现在的军衔，封地已到头了（%d 块）。百夫长一块，校尉两块，将军三块。") % fief_cap()
	if bond(ld) < 20:
		return Lang.t("%s与你交情尚浅（%d·%s），讨封开不了口。\n（交情到“友善”再提。）") % [ld, bond(ld), bond_name(bond(ld))]
	var v := _grant_fief()
	if v == "":
		return Lang.t("%s手里眼下没有可封的村子。") % ld
	bond_add(ld, -10)
	changed.emit()
	return Lang.t("【受封】\n\n%s把【%s】封给了你（繁荣 %d·%s）。\n\n每月租税 %d 金，繁荣越高越多；可进村出钱修渠垦田。\n敌军会来劫掠；城若易手，封地也就没了。\n（讨封耗了些情分：交情 -10）") % [ld, v, pros(v), pros_name(pros(v)), fief_rent(v)]


# 在自己的村子里出钱修渠垦田
func can_develop(v: String) -> bool:
	return villages.has(v) and (village_owner(v) == ME or (is_lord() and village_f(v) == "player" and village_owner(v) == ""))


func act_develop() -> String:
	var v := str(player.get("village", ""))
	if not in_village() or not can_develop(v):
		return Lang.t("这不是你的村子。")
	if int(player.gold) < 200:
		return Lang.t("军资不足（修渠垦田要 200 金）。")
	if pros(v) >= 100:
		return Lang.t("%s已是富庶之地，无可再添。") % v
	player.gold = int(player.gold) - 200
	_pros_add(v, 10)
	spend(1)
	return Lang.t("你出钱在%s修渠垦田。繁荣 +10（现 %d·%s），月租 %d 金。") % [v, pros(v), pros_name(pros(v)), fief_rent(v)]


# 君主：把一个直辖的村子封给麾下将领
func enfeoff_pick(g: String) -> String:
	if not gens.has(g):
		return ""
	var at := World.city_pos(str(gens[g].city)) if cities.has(str(gens[g].city)) else World.player_pos()
	var best := ""
	var bd := INF
	for v in villages:
		if village_f(v) == "player" and village_owner(v) == "":
			var d := at.distance_to(Vector2(float(villages[v].lon), float(villages[v].lat)))
			if d < bd:
				bd = d
				best = v
	return best


func act_enfeoff(g: String) -> String:
	if not is_lord() or not my_gens().has(g):
		return Lang.t("无从分封。")
	var v := enfeoff_pick(g)
	if v == "":
		return Lang.t("你手里没有直辖的村子可封了。")
	villages[v]["owner"] = g
	gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)) + 15, 0, 100)
	add_log(Lang.t("你把%s封给%s。") % [v, g])
	changed.emit()
	return Lang.t("你把【%s】封给%s：忠诚 +15（现 %d）。\n有封地在手，他的忠诚底线也高 8 点；这个村的租税从此归他。") % [v, g, int(gens[g].loy)]


func act_revoke(g: String) -> String:
	var fs := fiefs_of(g)
	if not is_lord() or fs.is_empty():
		return Lang.t("他名下没有封地。")
	villages[fs[-1]]["owner"] = ""
	gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)) - 25, 0, 100)
	changed.emit()
	return Lang.t("你收回了%s的封地【%s】：忠诚 -25（现 %d）。") % [g, fs[-1], int(gens[g].loy)]


# 劫掠敌方的村子：得钱得粮，村子元气大伤，结下梁子
func act_raid(v: String) -> String:
	if not villages.has(v):
		return Lang.t("没有这个村子。")
	var f := village_f(v)
	if not hostile(f):
		return Lang.t("%s不是敌境，劫不得。") % v
	if fit_size() < 10:
		return Lang.t("身边能上阵的不足十人，镇不住一村百姓。")
	if day_stamp() - int(villages[v].get("raided", NEVER)) < 60:
		return Lang.t("%s才遭过兵灾，十室九空，刮不出东西了。") % v
	var x := pros(v)
	var gold := 20 + x * 2 + rng.randi_range(0, 30)
	var food := mini(maxi(0, cargo_cap() - cargo_used()), 2 + x / 8)
	player.gold = int(player.gold) + gold
	if food > 0:
		if not player.has("goods"):
			player["goods"] = {}
		player.goods["grain"] = grain() + food
	villages[v]["raided"] = day_stamp()
	villages[v]["vol"] = 0
	villages[v]["due"] = 0
	_pros_add(v, -35)
	var o := village_owner(v)
	if gens.has(o):
		bond_add(o, -15)
	bond_add(lord_of(f), -8)
	if is_lord():
		_rel_add(f, -10)
	else:
		bond_add(my_lord(), 1)
	add_log(Lang.t("%s 纵兵劫掠%s。") % [player.name, v])
	spend(1)
	return Lang.t("【劫掠】\n\n你纵兵洗劫了【%s】：得 %d 金、粮 %d 份。\n\n村子元气大伤（繁荣 %d·%s）；领主%s记下了这笔账。") % [v, gold, food, pros(v), pros_name(pros(v)), owner_name(v)]


# 每月：村子休养生息，交战各家互相劫掠，你的封地交租，没人管的村子有人来领
func _fief_month() -> void:
	_fief_check()
	for v in villages:
		villages[v]["due"] = mini(tax_month(v) * 3, tax_due(v) + tax_month(v))      # 攒着等领主来收，最多攒三个月
		if pros(v) < 60:
			_pros_add(v, 2)
		elif not villages[v].has("pros"):
			villages[v]["pros"] = 50
	# 交战的两家：边境上的村子遭殃
	for f in factions.keys():
		for o in wars_of(f):
			if f > o or rng.randf() > 0.3:
				continue
			for pr in [[f, o], [o, f]]:
				var cand: Array = []
				for c in faction_cities(str(pr[1])):
					for n in adj[c]:
						if str(cities[n].f) == str(pr[0]):
							cand.append_array(city_villages(c))
							break
				if cand.is_empty():
					continue
				var v2: String = cand[rng.randi() % cand.size()]
				_pros_add(v2, -20)
				villages[v2]["raided"] = day_stamp()
				if village_owner(v2) == ME:
					notices.append(Lang.t("【封地遭劫】\n\n%s军劫掠了你的封地【%s】！\n繁荣跌到 %d（%s），租税也跟着少了。") % [fname(str(pr[0])), v2, pros(v2), pros_name(pros(v2))])
				elif player.started and village_f(v2) == str(player.f) and str(player.f) != "":
					add_log(Lang.t("%s军劫掠了%s。") % [fname(str(pr[0])), v2])
	# 你的封地交租
	var rent := 0
	for v in my_fiefs():
		rent += fief_rent(v)
	if rent > 0:
		player.gold = int(player.gold) + rent
		book("fief", rent)
		add_log(Lang.t("封地交来租税 %d 金。") % rent)
	# 各家君主把直辖的村子分给城里还没有封地的将领
	var landed := {}
	for v in villages:
		if village_owner(v) != "":
			landed[village_owner(v)] = true
	for v in villages:
		if village_owner(v) != "" or rng.randf() > 0.15:
			continue
		var f2 := village_f(v)
		if f2 == "" or f2 == "player" or not factions.has(f2):
			continue
		for g in city_gens(str(villages[v].city)):
			if g != lord_of(f2) and not landed.has(g):
				villages[v]["owner"] = g
				landed[g] = true
				break


func village_f(v: String) -> String:
	return str(cities[villages[v].city].f) if villages.has(v) and cities.has(villages[v].city) else ""


func in_village() -> bool:
	return str(player.get("village", "")) != "" and player.get("in_city", false)


func enter_village(v: String) -> String:
	if not villages.has(v):
		return Lang.t("没有这个村子。")
	if hostile(village_f(v)):
		return Lang.t("%s的百姓见是敌军旗号，闭门不出。") % v
	player["village"] = v
	player["pos"] = [float(villages[v].lon), float(villages[v].lat)]
	player["in_city"] = true
	changed.emit()
	return ""


# ───────────── 与地图上的队伍打交道 ─────────────

# 路上听来的消息：哪里在打仗，或哪样货在哪里便宜
func rumor() -> String:
	var at: Vector2 = World.player_pos()
	var best = null
	var best_d := 20.0
	for p in World.parties:
		if p.kind == "army":
			var d := World.pos_of(p).distance_to(at)
			if d < best_d:
				best_d = d
				best = p
	if best != null and rng.randf() < 0.6:
		return Lang.t("“听说%s军 %d 人正从%s开往%s，那边怕是要打起来了。”") % [fname(str(best.f)), int(best.men), str(best.home), str(best.b.to)]
	var gs: Array = DB.GOODS.keys().filter(func(g): return DB.GOODS[g].src.size() >= 2)
	var g: String = gs[rng.randi() % gs.size()]
	var src := Vector2(float(DB.GOODS[g].src[0]), float(DB.GOODS[g].src[1]))
	return Lang.t("“%s数%s一带最贱，贩到远处，价钱能翻上一两番。”") % [DB.GOODS[g].name, World.nearest_city(src)]


# 在野之身，路遇某家将领，就地投效
func join_faction(f: String) -> String:
	if player.f != "" or not factions.has(f):
		return Lang.t("你已有归属。")
	player.f = f
	grant_squad(10)
	_border_cache.clear()
	add_log(Lang.t("%s 投入%s军，军衔：%s。") % [player.name, fname(f), rank_name()])
	changed.emit()
	return ""


# 对并非敌对的队伍动手：坏了交情
func assault_party(p: Dictionary) -> void:
	var f := str(p.f)
	if factions.has(f) and f != str(player.f):      # 对没有交战的一家动手：坏了与这一家、与带队之人的交情
		var peace: bool = not hostile(f)
		_rel_add(f, -25 if p.kind == "caravan" else -20)
		for g in p.get("gens", []):
			bond_add(str(g), -15)
		bond_add(lord_of(f), -8)
		if peace and my_lord() != "":
			bond_add(my_lord(), -10)      # 在人麾下擅启边衅，主公不悦
	fight_party(p)


# ───────────── 货物买卖 ─────────────

func cargo_cap() -> int:
	return 8 + squad_size() + (10 if str(player.eq.get("horse", "")) != "" else 0) + sk("pack") * 6


func cargo_used() -> int:
	var n := 0
	for g in player.get("goods", {}):
		n += int(player.goods[g])
	return n


# 某种货在你眼下所在之处的买价：离产地越远越贵，逐月略有涨落
func price(g: String) -> int:
	var gd: Dictionary = DB.GOODS[g]
	var at: Vector2 = World.player_pos()
	var place := str(player.get("village", "")) if in_village() else str(player.city)
	var f := 1.0
	if gd.src.size() >= 2:
		var d := Vector2((at.x - float(gd.src[0])), (at.y - float(gd.src[1])) * 1.4).length()
		f = 0.55 + 1.6 * clampf(d / 55.0, 0.0, 1.0)
	else:
		f = 0.8 if in_village() else 1.05      # 粮食：乡下便宜
	if trade_caravan >= 0:
		place = "caravan%d" % trade_caravan
		f *= 1.08      # 路上的行商要价高些
	var wob := (absi(hash("%s|%s|%d" % [g, place, year * 12 + month])) % 1000) / 1000.0
	return maxi(1, roundi(float(gd.base) * f * (0.88 + 0.24 * wob) * (1.0 - sk("trade") * 0.03)))


func sell_price_goods(g: String) -> int:
	return maxi(1, int(price(g) / (1.0 - sk("trade") * 0.03) * 0.88 * (1.0 + sk("trade") * 0.03)))


# 这里卖不卖这种货：产地附近、或大城才有远方的货
func sells(g: String) -> bool:
	var gd: Dictionary = DB.GOODS[g]
	if trade_caravan >= 0:      # 商队：随车带着粮食和三四样货
		return gd.src.size() < 2 or absi(hash("%d|%s" % [trade_caravan, g])) % 3 == 0
	if gd.src.size() < 2:
		return true
	var at: Vector2 = World.player_pos()
	var d := Vector2((at.x - float(gd.src[0])), (at.y - float(gd.src[1])) * 1.4).length()
	if in_village():
		return d < 9.0
	return d < 14.0 + int(cities[player.city].size) * 5.0


func act_trade(g: String, n: int) -> String:
	if not player.get("in_city", false) and trade_caravan < 0:
		return Lang.t("须在城中或村里买卖。")
	if not player.has("goods"):
		player["goods"] = {}
	var have := int(player.goods.get(g, 0))
	if n > 0:
		if not sells(g):
			return Lang.t("此地不出产%s，没有货。") % DB.GOODS[g].name
		if cargo_used() + n > cargo_cap():
			return Lang.t("驮不动了（货 %d / %d）。人多、有马才驮得多。") % [cargo_used(), cargo_cap()]
		var cost := price(g) * n
		if int(player.gold) < cost:
			return Lang.t("军资不足。")
		player.gold = int(player.gold) - cost
		player.goods[g] = have + n
	else:
		var m := mini(-n, have)
		if m <= 0:
			return Lang.t("你没有%s可卖。") % DB.GOODS[g].name
		player.gold = int(player.gold) + sell_price_goods(g) * m
		player.goods[g] = have - m
		if int(player.goods[g]) <= 0:
			player.goods.erase(g)
	changed.emit()
	return ""


func can_enter(c: String) -> bool:
	return cities.has(c) and not hostile(str(cities[c].f))


func enter_city(c: String) -> String:
	if not cities.has(c):
		return Lang.t("没有这座城。")
	if not can_enter(c):
		return Lang.t("%s是%s的城池，城门紧闭。") % [c, fname(cities[c].f)]
	if is_lord():      # 随驾的将领跟着走；进的是别家的城，他们在城外等，仍算随驾
		for g in my_gens():
			if is_follower(g):
				gens[g]["follow"] = true
				if cities[c].f == "player":
					gens[g].city = c
	player.city = c
	player["village"] = ""
	player["pos"] = [float(cities[c].lon), float(cities[c].lat)]
	player["in_city"] = true
	save_game()
	changed.emit()
	return ""


func leave_city() -> void:
	player["in_city"] = false
	var v := str(player.get("village", ""))
	player["village"] = ""
	if v != "" and villages.has(v):
		player["pos"] = [float(villages[v].lon) + 0.08, float(villages[v].lat) - 0.12]
		changed.emit()
		return
	var c: String = player.city
	if cities.has(c):
		player["pos"] = [float(cities[c].lon) + 0.12, float(cities[c].lat) - 0.3]
	changed.emit()


# 兵临城下：带着随军攻城
func act_siege(target: String) -> String:
	if not cities.has(target):
		return Lang.t("没有这座城。")
	var founding: bool = str(player.f) == ""
	if founding:      # 在野之身攻城：打下来就据城自立；打不下来，仍是在野，只是把这一家得罪死了
		if fit_size() < 5:
			return Lang.t("你身边能上阵的只有 %d 人，攻不了城。先去招兵、养伤。") % fit_size()
		_forget_faction("player")
		factions["player"] = {"name": player.name, "color": "#ffd24a", "lord": "", "capital": ""}
		var grudges: Dictionary = player.get("diplo", {})
		player.f = "player"
		player.gov = ""
		player["diplo"] = grudges
		_rel_add(str(cities[target].f), -40)
	if cities[target].f == player.f:
		return Lang.t("%s是我方城池。") % target
	if allied(str(cities[target].f)):
		return Lang.t("%s是盟友的城池。要打，须先在“外交”中毁约。") % target
	var tf := str(cities[target].f)
	if factions.has(tf) and not at_war(str(player.f), tf):
		if is_lord():
			declare_war("player", tf, true)      # 兵临城下，就是宣战
			add_log(Lang.t("你向%s宣战。") % fname(tf))
		else:
			return Lang.t("%s并未与%s开战，你不可擅启边衅。\n（主公宣了战才打得；或者自立门户，自己做主。）") % [fname(str(player.f)), fname(tf)]
	if fit_size() < 5:
		return Lang.t("你身边能上阵的只有 %d 人，攻不了城。先去招兵、养伤。") % fit_size()
	var mine: Array = followers(5)      # 随驾的将领各带部曲，合兵攻城
	var b := {
		"type": "siege", "att_f": player.f, "def_f": cities[target].f, "from": player.city, "to": target,
		"att_troops": fit_size() + host(mine), "def_troops": int(cities[target].troops), "allies": mine,
		"att_gens": mine + comps_fit(), "def_gens": city_gens(target).slice(0, 3),
		"att_vet": 0.0, "def_vet": vet(target),
		"player_side": 0, "leads": true, "then_end": false, "own_army": true,
	}
	if founding:
		b["found"] = true
	pending_battle = b
	if is_lord():
		_rel_add(str(b.def_f), -30)
	_border_cache.clear()
	add_log(Lang.t("%s率 %d 人围攻%s。") % [player.name, int(b.att_troops), target])
	changed.emit()
	return ""


# 军衔不够自己领兵时：向本城主将请战。准了就由主将发兵，你随军同去
func act_request(target: String) -> String:
	var c: String = player.city
	if player.f == "" or cities[c].f != player.f:
		return Lang.t("此城不属我方。")
	if not adj[c].has(target) or cities[target].f == player.f:
		return Lang.t("只能进攻相邻的敌城。")
	if factions.has(str(cities[target].f)) and not at_war(str(player.f), str(cities[target].f)):
		return Lang.t("%s并未与%s开战，主将不敢擅启边衅。") % [fname(str(player.f)), fname(str(cities[target].f))]
	var force := int(int(cities[c].troops) * 0.65)
	if force < 40:
		return Lang.t("%s兵力不足，无力出征。") % c
	var boss: String = fname(player.f)
	var gs := city_gens(c)
	if not gs.is_empty():
		boss = gs[0]
	# 与主将交情好，他肯为你担些风险；交情坏，十拿九稳的仗也不准
	if force < int(cities[target].troops) * clampf(0.7 - bond(boss) / 200.0, 0.4, 1.1):
		return Lang.t("你向%s请战，被驳回：“敌众我寡，不可轻动。”\n（与主将交情深些更容易准；升至校尉后可自行领兵。）") % boss
	launch_army(c, target)
	add_log(Lang.t("%s军自%s出兵 %d，进攻%s。") % [fname(player.f), c, force, target])
	notices.append(Lang.t("【请战】\n\n%s准了：大军 %d 自%s开拔，进攻【%s】。\n\n出城跟上去——大军抵达时你在%s附近，便可随军攻城。") % [boss, force, c, target, target])
	changed.emit()
	return ""


# 一支大军离城开拔，在大地图上行军；到了再打
func launch_army(from: String, to: String, leaders: Array = [], tag := "") -> Dictionary:
	var b := make_battle(from, to)
	if not leaders.is_empty():
		b.att_gens = leaders
	return World.add("army", str(b.att_f), "", World.city_pos(from), int(b.att_troops),
		{"home": from, "gens": b.att_gens, "vet": float(b.att_vet), "b": b, "tag": tag})


# 会战：主帅在一城集结，邻近各城的将领带兵来会，合成一支大军再出征
func _campaign(f: String, from: String, to: String) -> Dictionary:
	var joined: Array = []
	for n in adj[from]:
		if str(cities[n].f) != f or int(cities[n].troops) < 90 or joined.size() >= 2:
			continue
		var take := int(int(cities[n].troops) * 0.35)
		var v := vet(n)
		cities[n].troops = int(cities[n].troops) - take
		_merge_troops(from, take, v)
		for g in city_gens(n):      # 各带一员将来会（君主与太守留守）
			if g != lord_of(f) and str(gens[g].get("gov", "")) == "":
				gens[g].city = from
				break
		joined.append(n)
	var p := launch_army(from, to)
	if not joined.is_empty():
		p["tag_campaign"] = true
		var who: String = str(p.gens[0]) if not p.gens.is_empty() else fname(f)
		add_log(Lang.t("【会战】%s以%s为帅，会%s之兵于%s，共 %d 人，进攻%s。") % [fname(f), who, "、".join(joined), from, int(p.men), to])
	return p


func _army_home(p: Dictionary) -> void:
	var b: Dictionary = p.b
	for c in [str(b.to), str(b.from)]:
		if cities.has(c) and cities[c].f == b.att_f:
			_merge_troops(c, int(p.men), float(p.vet))
			return


# 大军抵达目标城下
# 这支军队到了城外要不要先扎营：打的是你的城（你是君主，或你是这城的太守），而你人不在城里
func siege_waits(p: Dictionary) -> bool:
	var to := str(p.b.to)
	var af := str(p.b.att_f)
	if not player.started or autopilot or not cities.has(to) or not factions.has(af) or af == str(player.f):
		return false
	var cf := str(cities[to].f)
	var mine: bool = (cf == "player" and is_lord()) or (is_gov() and str(player.gov) == to and cf == str(player.f))
	if not mine or not at_war(af, cf) or (cf == "player" and allied(af)):
		return false
	return not (player.get("in_city", false) and str(player.city) == to and not in_village())


func siege_camped(p: Dictionary) -> void:
	add_log(Lang.t("【围城】%s军 %d 人在%s城外扎营，约 %d 天后攻城！") % [fname(str(p.b.att_f)), int(p.men), str(p.b.to), int(ceil(float(p.camp)))])
	changed.emit()


func army_arrive(p: Dictionary) -> void:
	var b: Dictionary = p.b
	var to := str(b.to)
	var af := str(b.att_f)
	if not factions.has(af) or not cities.has(to):
		return
	if cities[to].f == af or (cities[to].f == "player" and allied(af)) or (af == "player" and allied(str(cities[to].f))):
		_army_home(p)      # 城已易手或已结盟：收兵
		_summon_done(int(p.id), "void")
		return
	if factions.has(str(cities[to].f)) and not at_war(af, str(cities[to].f)):
		_army_home(p)      # 两家已罢兵
		_summon_done(int(p.id), "void")
		return
	if not cities.has(str(b.from)) or cities[b.from].f != af:
		b.from = to if faction_cities(af).is_empty() else (capital_of(af) if capital_of(af) != "" else faction_cities(af)[0])
	b.att_troops = int(p.men)
	b.att_gens = p.gens.filter(func(g): return gens.has(g) and gens[g].f == af)
	b.def_f = cities[to].f
	b.def_troops = int(cities[to].troops)
	b.def_gens = city_gens(to).slice(0, 3)
	b.def_vet = vet(to)
	if b.def_f == "player" and is_lord():
		add_log(Lang.t("【兵临城下】%s军 %d 人开始攻打%s（守军 %d 人）！") % [fname(af), int(b.att_troops), to, int(b.def_troops)])
		_rel_add(af, -10)
		_ally_aid(b)
		_gov_stand(b)
	var here: bool = player.started and pending_battle == null and player.f != ""
	if here and player.f == b.def_f and player.get("in_city", false) and player.city == to and not in_village():
		b.player_side = 1
		b.leads = is_lord() or is_gov()
		if not summon().is_empty() and int(summon().id) == int(p.id):
			b["summon_id"] = int(p.id)
		pending_battle = b
		return
	if here and player.f == af and af != "player" and not player.get("in_city", false) and World.player_pos().distance_to(World.city_pos(to)) < 1.6:
		b.player_side = 0
		b.leads = false
		if not summon().is_empty() and int(summon().id) == int(p.id):
			b["summon_id"] = int(p.id)
		pending_battle = b
		return
	var r := auto_resolve(b)
	apply_battle(b, r)
	_summon_done(int(p.id), "miss")
	if str(p.tag) != "":
		_dispatch_report(b, r, str(p.tag) == "gov")


# ───────────── 交情：与主公、同僚 ─────────────

# 你与某人的交情（-100 … 100）；没打过交道就是 0
func bond(g: String) -> int:
	return int(player.get("rel", {}).get(g, 0))


func bond_add(g: String, d: int) -> void:
	if g == "" or d == 0:
		return
	if not player.has("rel"):
		player["rel"] = {}
	var was := bond(g)
	player.rel[g] = clampi(was + d, -100, 100)
	if bond(g) != was and player.get("started", false):      # 左下角的通报栏里记一笔
		add_log(Lang.t("与%s的交情 %s%d（现 %d·%s）") % [g, "+" if bond(g) > was else "", bond(g) - was, bond(g), bond_name(bond(g))])


func bond_name(v: int) -> String:
	if v <= -40:
		return Lang.t("仇视")
	if v <= -15:
		return Lang.t("冷淡")
	if v < 15:
		return Lang.t("平常")
	if v < 40:
		return Lang.t("友善")
	if v < 70:
		return Lang.t("亲厚")
	return Lang.t("莫逆")


# 你的主公（自己是君主、或在野，则为空）
func my_lord() -> String:
	if not player.started or str(player.f) == "" or is_lord():
		return ""
	return lord_of(str(player.f))


# 同在一家的将领：主公在前，其后交情深的在前
func peers() -> Array:
	var out: Array = []
	if my_lord() == "":
		return out
	for g in gens:
		if str(gens[g].f) == str(player.f):
			out.append(g)
	var ld := my_lord()
	out.sort_custom(func(a, b):
		if (a == ld) != (b == ld):
			return a == ld
		if bond(a) != bond(b):
			return bond(a) > bond(b)
		return int(gens[a].lead) > int(gens[b].lead))
	return out


# 此人是否与你同在一城（设宴、馈赠得当面）
func peer_here(g: String) -> bool:
	return gens.has(g) and player.get("in_city", false) and not in_village() and str(gens[g].city) == str(player.city)


const TREAT_COST := 30
const PRESENT_COST := 100

func _peer_gain(g: String, base: int) -> int:
	var k := 1.0 + attr("cha") / 40.0
	if trait_of(g) == "greedy":
		k *= 1.5
	elif trait_of(g) == "proud":
		k *= 0.7
	return maxi(1, roundi(base * k))


# 设宴：花钱不多，十天才请得动一回
func act_treat(g: String) -> String:
	if not peer_here(g):
		return Lang.t("%s不在此城。") % g
	if int(player.gold) < TREAT_COST:
		return Lang.t("军资不足（设宴要 %d 金）。") % TREAT_COST
	if not player.has("treat_day"):
		player["treat_day"] = {}
	var since := day_stamp() - int(player.treat_day.get(g, NEVER))
	if since < 1:
		return Lang.t("今天已与%s喝过了，明天再请。") % g
	player.gold = int(player.gold) - TREAT_COST
	player.treat_day[g] = day_stamp()
	var d := _peer_gain(g, 4 if since >= 10 else 2)      # 天天请，情分就没那么重了
	bond_add(g, d)
	changed.emit()
	return Lang.t("你设宴款待%s，酒过三巡，相谈甚欢。交情 +%d（现 %d·%s）。") % [g, d, bond(g), bond_name(bond(g))]


# 馈赠：贵，但不限次数
func act_present(g: String) -> String:
	if not peer_here(g):
		return Lang.t("%s不在此城。") % g
	if int(player.gold) < PRESENT_COST:
		return Lang.t("军资不足（一份厚礼要 %d 金）。") % PRESENT_COST
	player.gold = int(player.gold) - PRESENT_COST
	var d := _peer_gain(g, 8)
	bond_add(g, d)
	changed.emit()
	return Lang.t("你备下厚礼送到%s府上。交情 +%d（现 %d·%s）。") % [g, d, bond(g), bond_name(bond(g))]


# ───────────── 征召：主帅出征、敌军来犯，主公点你的将 ─────────────

func summon() -> Dictionary:
	var sm = player.get("summon", {})
	return sm if sm is Dictionary else {}


# 眼下身上的军令（给界面看）
func summon_text() -> String:
	var sm := summon()
	if sm.is_empty():
		return ""
	if str(sm.kind) == "attack":
		return Lang.t("军令：随军攻【%s】——大军到时须在城下") % str(sm.to)
	return Lang.t("军令：回援【%s】——敌军到时须在城中") % str(sm.to)


# 一支大军开拔了：是本家出征、或冲着本家的城来，而你离得不远，主公就点你的将
func _summon_check(p: Dictionary) -> void:
	if my_lord() == "" or not summon().is_empty() or pending_battle != null:
		return
	var b: Dictionary = p.b
	var to := str(b.to)
	if not cities.has(to):
		return
	var kind := ""
	if str(p.f) == str(player.f):
		kind = "attack"
	elif str(cities[to].f) == str(player.f):
		kind = "defend"
	if kind == "":
		return
	var far: float = World.player_pos().distance_to(World.city_pos(to))
	if far > (14.0 if kind == "attack" else 8.0):
		return      # 远水救不了近火，不点你
	player["summon"] = {"id": int(p.id), "kind": kind, "to": to, "from": str(b.from), "gens": p.gens.duplicate() if kind == "attack" else city_gens(to).slice(0, 3)}
	var ld := my_lord()
	if kind == "attack":
		var who: String = str(p.gens[0]) if not p.gens.is_empty() else fname(str(player.f))
		add_log(Lang.t("%s征召你随军攻%s。") % [ld, to])
		notices.append(Lang.t("【征召】\n\n%s传下军令：%s率军 %d 自%s出征，进攻【%s】，命你随军听用。\n\n大军抵达时，你须在%s城下（出城，待在城边）——到了便随军攻城。\n\n应召：与主公、领兵将领的交情上升，另记一功。\n不到：视同抗命，交情下降。") % [ld, who, int(p.men), str(b.from), to, to])
	else:
		add_log(Lang.t("%s告急，%s命你回援。") % [to, ld])
		notices.append(Lang.t("【告急】\n\n%s军 %d 人自%s杀奔【%s】而来！\n%s命你火速回援。\n\n敌军兵临城下时，你须在%s城中——到了便上城御敌。\n\n应召：与主公、守城将领的交情上升，另记一功。\n不到：交情下降。") % [fname(str(p.f)), int(p.men), str(b.from), to, ld, to])
	changed.emit()


# 军令了结：ok 应召参战 / miss 没到 / void 这一仗没打成
func _summon_done(id: int, how: String) -> void:
	var sm := summon()
	if sm.is_empty() or int(sm.id) != id:
		return
	player["summon"] = {}
	var ld := my_lord()
	if ld == "" or how == "void":
		if how == "void" and ld != "":
			add_log(Lang.t("%s一路的军令撤销了。") % str(sm.to))
		return
	var att: bool = str(sm.kind) == "attack"
	var names: Array = sm.gens.filter(func(g): return gens.has(g) and g != ld)
	if how == "ok":
		var d := 6 if att else 5
		bond_add(ld, d)
		for g in names:
			bond_add(g, 4)
		player.merit = int(player.merit) + 15
		notices.append(Lang.t("【应召】\n\n你奉命赶到【%s】，与大军并肩一战。\n\n%s对你的交情 +%d（现 %d·%s）%s\n功勋 +15") % [str(sm.to), ld, d, bond(ld), bond_name(bond(ld)),
			(Lang.t("\n%s：交情各 +4") % "、".join(names)) if not names.is_empty() else ""])
		check_rank()
	elif int(player.hp) < 30:
		notices.append(Lang.t("【军令】\n\n【%s】一战你没能赶到。\n%s知你有伤在身，未加责怪。") % [str(sm.to), ld])
	else:
		var d2 := 8 if att else 5
		bond_add(ld, -d2)
		for g in names:
			bond_add(g, -3)
		notices.append(Lang.t("【抗命】\n\n【%s】一战，军令点了你的将，你却没有到。\n\n%s对你的交情 -%d（现 %d·%s）%s\n\n交情跌到“仇视”，主公会把你逐出军中。") % [str(sm.to), ld, d2, bond(ld), bond_name(bond(ld)),
			(Lang.t("\n%s：交情各 -3") % "、".join(names)) if not names.is_empty() else ""])
	changed.emit()


# 撞上敌对部队：摆开阵势打一场野战
func fight_party(p: Dictionary) -> void:
	var my_gens_here: Array = []
	if is_lord():
		my_gens_here = followers(3)
	var here: Vector2 = World.player_pos()
	var near := World.nearest_city(here)
	pending_battle = {
		"lon": here.x, "lat": here.y, "terrain": World.terrain_kind(here),
		"type": "bandit" if p.kind == "bandit" else "field", "att_f": str(p.name) if p.kind == "bandit" else str(p.f), "def_f": player.f,
		"from": "", "to": near, "att_troops": int(p.men), "def_troops": fit_size() + host(my_gens_here), "allies": my_gens_here,
		"att_gens": p.gens.filter(func(g): return gens.has(g)), "def_gens": my_gens_here + comps_fit(),
		"att_vet": float(p.get("vet", 0.0)), "def_vet": army_vet(),
		"player_side": 1, "leads": true, "then_end": false, "party": int(p.id), "foe": World.label(p),
	}
	World.encounter = null
	changed.emit()


# 避战：骑马的小队走得脱，带着大军或徒步就难说
func evade_party(p: Dictionary) -> bool:
	var chance := 0.55
	if str(player.eq.get("horse", "")) != "" and squad_size() <= 30:
		chance = 0.92
	if p.kind == "army":
		chance += 0.2      # 大军行动迟缓
	if rng.randf() < chance:
		p.cool = 3.0
		World.encounter = null
		return true
	return false


func _apply_field(b: Dictionary, r: Dictionary) -> void:
	var p = World.find(int(b.get("party", -1)))
	var won: bool = int(r.winner) == int(b.player_side)
	var bandit: bool = b.type == "bandit"
	var foe := str(b.get("foe", fname(str(b.att_f))))
	var m := 6 + int(r.kills) * 2 + int(r.get("gen_kills", 0)) * 40 + (10 + int(b.att_troops) / 4 if won else 0)
	var g := (8 + int(r.kills) * 3 + int(b.att_troops) * (2 if bandit else 3)) if won else 0
	player.merit = int(player.merit) + m
	if won:
		bond_add(my_lord(), 1)      # 替主公扫清境内的敌军、贼寇
	player.kills = int(player.kills) + int(r.kills)
	player.hp = clampi(int(float(r.hp_pct) * 100.0) + sk("aid") * 5, 10, 100)
	if won:
		gain_lead(1)
	last_captured = []
	_downed = r.get("gens_down", [])
	if won:
		player.gold = int(player.gold) + g
		var txt := Lang.t("击溃%s！\n\n亲手斩获 %d 人，击破敌将 %d 员\n功勋 +%d　军资 +%d") % [foe, int(r.kills), int(r.get("gen_kills", 0)), m, g]
		var cargo := 0
		var foe_gens: Array = []
		var home := ""
		if p != null:
			if p.kind == "army":
				p.men = int(int(r.att_left) * 0.5)
				_army_home(p)
			elif p.kind == "patrol":
				World.rested[str(p.home)] = World.clock + 30.0
			elif p.kind == "caravan":
				cargo = int(p.get("cargo", 200))
				txt += Lang.t("\n商队的货散了一地。")
				_rel_add(str(p.f), -8)
			foe_gens = p.gens
			home = str(p.get("home", ""))
			World.remove(p)
		if is_lord():
			_morale(true)
		add_log(Lang.t("你击溃%s，斩 %d 人。") % [foe, int(r.kills)])
		var lost_n := maxi(0, int(b.att_troops) - int(r.att_left))
		_make_spoils(r, Lang.t("击溃%s") % foe, int(b.att_troops), lost_n, float(b.get("att_vet", 0.0)), bandit, foe_gens, cargo, home)
		r["loot"] = []
		txt += _battle_spoils(r)
		notices.append(txt)
	else:
		var lost := 0
		if bandit:
			lost = int(int(player.gold) * 0.25)
			player.gold = int(player.gold) - lost
		if p != null:
			p.cool = 5.0
		# 败退到最近的一座肯收留你的城
		var at := World.player_pos()
		var refuge := ""
		var best := INF
		for c in cities:
			if can_enter(c):
				var d := at.distance_squared_to(World.city_pos(c))
				if d < best:
					best = d
					refuge = c
		add_log(Lang.t("你被%s击败，负伤而回。") % foe)
		var txt2 := Lang.t("你被%s击败，负伤退入%s。\n\n功勋 +%d%s") % [foe, refuge, m, (Lang.t("　被劫去军资 %d") % lost) if lost > 0 else ""]
		txt2 += _battle_spoils(r)
		notices.append(txt2)
		if refuge != "":
			player.city = refuge
			player["pos"] = [float(cities[refuge].lon), float(cities[refuge].lat)]
			player["in_city"] = true
	check_rank()


func act_recruit() -> String:
	var c: String = player.city
	if not (is_lord() or is_gov()) or cities[c].f != player.f:
		return Lang.t("你无权在此征兵。")
	var n := mini(int(player.gold) / 100, 3)
	if n <= 0:
		return Lang.t("军资不足（每 100 金可募 1000 兵）。")
	player.gold = int(player.gold) - n * 100
	_merge_troops(c, n * 20, 0.0)
	add_log(Lang.t("你在%s募得新兵 %d。") % [c, n * 20])
	spend(2)
	return ""


func act_transfer(dest: String) -> String:
	var c: String = player.city
	if not is_lord() or cities[c].f != "player":
		return Lang.t("只有君主可在自己的城池调兵。")
	if not adj[c].has(dest) or cities[dest].f != "player":
		return Lang.t("只能调往相邻的己方城池。")
	var n := int(cities[c].troops) / 2
	cities[c].troops = int(cities[c].troops) - n
	_merge_troops(dest, n, vet(c))
	add_log(Lang.t("自%s调兵 %d 至%s。") % [c, n, dest])
	spend(2)
	return ""


func act_independent() -> String:
	if not is_gov():
		return Lang.t("须先成为一城太守。")
	var c: String = player.gov
	var oldf: String = cities[c].f
	factions["player"] = {"name": player.name, "color": "#ffd24a", "lord": "", "capital": c}
	cities[c].f = "player"
	var refuge := ""
	for n in faction_cities(oldf):
		refuge = n
		break
	var old_lord := lord_of(oldf)
	bond_add(old_lord, -60)
	for g in gens:
		if gens[g].city == c and gens[g].f == oldf:
			# 交情深的跟你走，有嫌隙的回旧主那里去，其余各凭天意
			var stays: bool = bond(g) >= 30 or (bond(g) > -15 and rng.randf() < 0.5)
			if refuge != "" and (g == old_lord or not stays):
				gens[g].city = refuge
			else:
				gens[g]["loy"] = clampi(55 + bond(g) / 2, 30, 95)
				_join(g, "player")
	player.f = "player"
	player.gov = ""
	player["summon"] = {}
	player["diplo"] = {}
	if factions.has(oldf):
		dip(oldf).rel = -50
		declare_war("player", oldf, true)
	add_log(Lang.t("%s 据%s自立，天下又多一路诸侯！") % [player.name, c])
	notices.append(Lang.t("你据【%s】自立为主！\n\n从此%s军视你为叛逆，四邻皆是虎狼。\n每座城每月为你带来军资，可征兵、调兵、亲自领兵出征。\n坐拥十城，即为一方霸主。") % [c, fname(oldf)])
	spend(1)
	return ""


func act_leave() -> String:
	if is_lord():
		return Lang.t("君主无处可去。")
	add_log(Lang.t("你挂印而去，离开了%s军。") % fname(player.f))
	bond_add(my_lord(), -25)      # 不辞而别，旧主记着这笔账
	player["summon"] = {}
	for v in my_fiefs():
		villages[v]["owner"] = ""
	player.f = ""
	player.gov = ""
	changed.emit()
	return ""


# ───────────── 战斗 ─────────────

func make_battle(from: String, to: String) -> Dictionary:
	var force := int(int(cities[from].troops) * 0.65)
	cities[from].troops = int(cities[from].troops) - force
	return {
		"type": "siege", "att_f": cities[from].f, "def_f": cities[to].f, "from": from, "to": to,
		"att_troops": force, "def_troops": int(cities[to].troops),
		"att_gens": city_gens(from).slice(0, 3), "def_gens": city_gens(to).slice(0, 3),
		"att_vet": vet(from), "def_vet": vet(to),
		"player_side": -1, "leads": false, "then_end": false,
	}


func debug_battle() -> Dictionary:
	if not player.started:
		player.city = "陈留"
		player.f = "曹操"
		player.started = true
		player.rank = 2
	var b := make_battle("陈留", "濮阳")
	b.player_side = 0
	return b


func auto_resolve(b: Dictionary) -> Dictionary:
	var att := float(b.att_troops)
	var def := maxf(float(b.def_troops), 6.0)
	var pa := att * (1.0 + best_lead(b.att_gens) / 150.0) * (1.0 + 0.07 * float(b.get("att_vet", 0.0))) * rng.randf_range(0.75, 1.25)
	var pd := def * (1.0 + best_lead(b.def_gens) / 150.0) * (1.0 + 0.07 * float(b.get("def_vet", 0.0))) * 1.15 * rng.randf_range(0.75, 1.25)
	var r := {"winner": 0, "att_left": 0, "def_left": 0, "kills": 0, "gen_kills": 0, "hp_pct": 1.0, "player_down": false}
	if b.type == "palace":
		r.winner = 0 if rng.randf() < 0.7 else 1
		return r
	if is_capital(str(b.to)):
		def *= 1.1      # 国都城防更坚
	if pa > pd:
		r.winner = 0
		r.att_left = int(att * (1.0 - 0.5 * pd / pa))
		r.def_left = int(def * 0.35)
	else:
		r.winner = 1
		r.def_left = int(def * (1.0 - 0.4 * pa / pd))
		r.att_left = int(att * 0.4)
	return r


# 玩家参与的攻城战若攻破的是国都，还要再打一场宫城之战
func hall_name(c: String) -> String:
	if not cities.has(c):
		return Lang.t("宫城")
	var k := clampi(int(cities[c].size), 1, 3)
	var cul := culture_of(c)
	if cul == "steppe":
		return [Lang.t("大帐"), Lang.t("大帐"), Lang.t("牙帐"), Lang.t("汗庭")][k]
	if ["han", "korea", "wa"].has(cul):
		return [Lang.t("府衙"), Lang.t("府衙"), Lang.t("王府"), Lang.t("皇宫")][k]
	return [Lang.t("官署"), Lang.t("官署"), Lang.t("王宫"), Lang.t("皇宫")][k]


# ───────────── 风土：按地域（和年代）分的文化区，决定衣甲与城郭的样式 ─────────────

func culture_at(lon: float, lat: float) -> String:
	var cul := "han"
	if lon >= 97.0:
		if lon >= 129.8 and lat < 42.0:
			cul = "wa"
		elif lon >= 124.5 and lat < 41.5 and lat > 33.0:
			cul = "korea"
		elif lat >= 41.5 or (lat >= 40.5 and lon < 116.0):
			cul = "steppe"
		elif (lat < 22.5 and lon < 110.5) or (lon < 101.0 and lat < 26.5):
			cul = "sea"
	elif lon >= 92.5 and lat < 25.0:
		cul = "sea"
	elif lat < 33.5 and lat >= 28.3 and lon >= 78.0:
		cul = "tibet"
	elif lon >= 66.5 and lat < 35.2:
		cul = "india"
	elif (lat >= 43.5 and lon >= 45.0) or (lat >= 43.5 and lat < 49.0 and lon >= 28.6) or (lat >= 42.5 and lon >= 70.0 and lon < 82.0):
		cul = "steppe"
	elif lon >= 94.0:
		cul = "han"
	elif lon >= 63.0 and lat >= 35.5:
		cul = "xiyu"
	elif (lat < 29.5 and lon >= 35.0) or (lat < 32.0 and lon < 28.0):
		cul = "arab"
	elif lon < 41.5 or lat >= 49.0:
		cul = "rome"
		# 罗马化之外的北方：凯尔特、日耳曼、斯拉夫
		var late := scenario == "suitang" or scenario == "wudai"
		if scenario == "zhanguo":
			if lat >= 44.4 or (lon < 3.6 and lat >= 39.0) or (lon >= 14.0 and lon < 30.0 and lat >= 41.8) or (lon < 9.5 and lat < 38.0 and lat > 33.0):
				cul = "north"
			if lon >= 4.0 and lon < 12.0 and lat < 44.0 and lat >= 43.0:
				cul = "rome"
		elif scenario == "sanguo":
			if lat >= 55.0 or lon < -5.5 and lat >= 51.0 or (lon >= 8.5 and lat >= 49.2) or (lon >= 24.0 and lat >= 46.5):
				cul = "north"
		elif late and lat >= 45.8:
			cul = "north"
	else:
		cul = "persia"
	# 五代之时，两河、叙利亚、埃及、北非、安达卢斯已是大食风貌
	if scenario == "wudai" and ((cul == "rome" and lat < 36.5 and lon >= 30.0) or (cul == "persia" and lon < 49.0 and lat < 37.0)
			or (cul == "rome" and lon < 30.0 and lon >= 7.0 and lat < 38.5 and not (lon > 14.0 and lat > 34.0))
			or (cul == "rome" and lon < 7.0 and lat < 40.5)):
		cul = "arab"
	return cul


func culture_of(c: String) -> String:
	if not cities.has(c):
		return "han"
	return culture_at(float(cities[c].lon), float(cities[c].lat))


# 一支军队的装束跟着本国走（看国都在哪），不跟着战场走
func faction_culture(f: String, fallback_city := "") -> String:
	var cap := capital_of(f) if factions.has(f) else ""
	return culture_of(cap if cap != "" else fallback_city)


func look_of(f: String, fallback_city := "") -> String:
	return "%s:%s" % [faction_culture(f, fallback_city), scenario]


func needs_palace(b: Dictionary, r: Dictionary) -> bool:
	if not (b.type == "siege" and int(r.winner) == 0 and int(b.player_side) >= 0 and is_capital(str(b.to))):
		return false
	# 外城的守军杀光了、城里又没有守将：宫里没人可守，城直接到手
	return int(r.get("def_left", 0)) > 0 or not city_gens(str(b.to)).is_empty()


func finish_battle(r: Dictionary) -> void:
	var b: Dictionary = pending_battle
	pending_battle = null
	var sq_before := squad_size()
	plog("battle_end", {"type": str(b.type), "to": str(b.get("to", "")), "side": int(b.get("player_side", -1)), "won": int(r.winner) == int(b.get("player_side", -1)),
		"att": int(b.get("att_troops", 0)), "def": int(b.get("def_troops", 0)), "att_left": int(r.get("att_left", 0)), "def_left": int(r.get("def_left", 0)),
		"kills": int(r.get("kills", 0)), "gen_kills": int(r.get("gen_kills", 0)), "hp_pct": snappedf(float(r.get("hp_pct", 0.0)), 0.01), "down": bool(r.get("player_down", false)),
		"secs": (Time.get_ticks_msec() - _battle_t0) / 1000.0 if _battle_t0 > 0 else -1.0, "terrain": str(b.get("terrain", "")), "leads": bool(b.get("leads", false)), "squad_before": sq_before})
	_battle_t0 = 0
	if b.type == "arena":
		_apply_arena(b, r)
		return
	for cn in comps_fit():      # 同伴倒下了：养几天伤
		if float(r.get("gen_hp", {}).get(cn, 1.0)) <= 0.0:
			comp(cn)["w"] = float(rng.randi_range(5, 9))
			add_log(Lang.t("%s 负了伤。") % cn)
	if not autopilot:
		add_morale(8 if int(r.winner) == int(b.player_side) else -10)
	if r.has("squad"):      # 亲兵的伤亡与历练当场结算，后面若还有宫城之战，上阵的就是补过员的队伍
		apply_squad(r.squad, int(r.winner) == int(b.player_side))
	if needs_palace(b, r):
		pending_battle = {
			"type": "palace", "att_f": b.att_f, "def_f": b.def_f, "from": b.from, "to": b.to,
			# 兵力接着外城算：攻方把余部带进来（殿里一次站 16 人，其余在殿外候补）；禁卫就是外城退下来的残兵，至多一队
			"att_troops": clampi(int(r.att_left), 1, 80), "def_troops": mini(int(r.def_left), 10 + int(cities[b.to].size) * 2),
			"att_gens": b.att_gens, "def_gens": city_gens(str(b.to)).slice(0, 3),
			"player_side": b.player_side, "leads": b.leads, "then_end": b.then_end,
			"parent_b": b, "parent_r": r,
			"gen_hp": r.get("gen_hp", {}), "player_hp": r.get("hp_pct", 1.0),
		}
		# 外城被打倒的将领裹了伤再上：带着最低的血量出现在宫城（见 Battle 里的 gen_hp）
		changed.emit()
		return
	if b.type == "palace":
		# 把两场的战果并起来，按原来那场攻城战结算
		var pr: Dictionary = b.parent_r
		var att_won: bool = int(r.winner) == 0
		var loot: Array = pr.get("loot", []).duplicate()
		loot.append_array(r.get("loot", []))
		r = {
			"winner": r.winner, "kills": int(pr.kills) + int(r.kills), "gen_kills": int(pr.gen_kills) + int(r.gen_kills),
			"hp_pct": r.hp_pct, "player_down": bool(pr.player_down) or bool(r.player_down),
			"att_left": int(pr.att_left) if att_won else int(int(pr.att_left) * 0.5),
			"def_left": int(pr.def_left) if att_won else maxi(int(r.def_left), int(pr.def_left) - (int(b.def_troops) - int(r.def_left))),
			"loot": loot, "palace": true,
			"gens_down": pr.get("gens_down", []) + r.get("gens_down", []),
		}
		b = b.parent_b
	last_result = r
	if not b.get("allies", []).is_empty():      # 将领的部曲按全军的伤亡比例折损
		var mine_tot := int(b.att_troops) if int(b.player_side) == 0 else int(b.def_troops)
		var mine_left := int(r.att_left) if int(b.player_side) == 0 else int(r.def_left)
		var keep := clampf(float(mine_left) / maxf(1.0, float(mine_tot)), 0.0, 1.0)
		for ag in b.allies:
			if gens.has(ag):
				gens[ag]["men"] = int(gen_men(ag) * keep)
	var foe_size := int(b.att_troops) if int(b.player_side) == 1 else int(b.def_troops)
	gain_xp(int(r.kills) * 12 + int(r.get("gen_kills", 0)) * 60 + ((30 + foe_size / 2) if int(r.winner) == int(b.player_side) else 10))
	apply_battle(b, r)
	if b.get("own_army", false):      # 你带随军打下来的：人仍跟着你，城里只剩归降的残兵
		if int(r.winner) == 0 and cities[b.to].f == player.f:
			_downed = []
			_make_spoils({}, Lang.t("攻克%s") % str(b.to), int(b.def_troops), maxi(0, int(b.def_troops) - int(r.def_left)), float(b.get("def_vet", 0.0)), false, [])
			cities[b.to].troops = maxi(10, int(int(r.def_left) * 0.5))
			gain_lead(2)
			enter_city(str(b.to))
	if b.get("found", false):
		if faction_cities("player").is_empty():      # 没打下来：旗号没立住
			var tf2 := str(b.def_f)
			_forget_faction("player")
			var keep: Dictionary = player.get("diplo", {})
			player.f = ""
			player["diplo"] = keep
			notices.append(Lang.t("【%s】没有打下来，你的旗号没能立住，仍是在野之身。\n\n%s记下了这笔账：它的兵马见你就打，城也不再放你进去，要等这段恩怨淡了才行。") % [str(b.to), fname(tf2)])
		else:
			add_log(Lang.t("%s 攻下%s，自立为主！") % [player.name, str(b.to)])
			notices.append(Lang.t("你以在野之身攻下【%s】，据城自立为主！\n\n从此四邻皆是虎狼。每座城每月为你带来军资，可征兵、遣将、与各家宣战议和。\n撑不住时，也可以到“外交”里向一家强邻称臣，做它的附属国。") % str(b.to))
	_border_cache.clear()
	check_victory()
	plog("after_battle", plog_state())
	save_game()
	changed.emit()


func apply_battle(b: Dictionary, r: Dictionary) -> void:
	if b.type == "bandit" or b.type == "field":
		_apply_field(b, r)
		return
	var att_won: bool = r.winner == 0
	last_captured = []
	_downed = r.get("gens_down", [])
	var aname := fname(b.att_f)
	var dname := fname(b.def_f)
	if att_won:
		if b.def_f == "player" and is_lord():
			add_log(Lang.t("【失守】%s被%s军攻陷！") % [b.to, aname])
		else:
			add_log(Lang.t("%s军自%s攻克%s（原属%s）。") % [aname, b.from, b.to, dname])
		_def_vet = float(b.get("def_vet", 0.0)) + 0.1
		capture_city(b.to, b.att_f, int(r.att_left), int(r.def_left))
		cities[b.to]["vet"] = minf(5.0, float(b.get("att_vet", 0.0)) + 0.3)      # 进城的是打了胜仗的那支兵
		if b.att_f == "player" and int(b.player_side) == 0:
			# 你亲征得胜：随征的将领跟你一同进驻新城
			for g in b.att_gens:
				if gens.has(g) and gens[g].f == "player" and str(gens[g].get("gov", "")) == "":
					gens[g].city = b.to
		elif b.att_gens.size() > 1:
			var mover: String = b.att_gens[b.att_gens.size() - 1]
			if gens.has(mover) and gens[mover].f == b.att_f:
				gens[mover].city = b.to
	else:
		cities[b.to].troops = maxi(int(r.def_left), 6)
		cities[b.to]["vet"] = minf(5.0, float(b.get("def_vet", 0.0)) + 0.25)
		if cities.has(str(b.from)) and cities[b.from].f == b.att_f and not b.get("own_army", false):
			_merge_troops(str(b.from), int(r.att_left), float(b.get("att_vet", 0.0)) + 0.1)
		if b.def_f == "player" and is_lord():
			add_log(Lang.t("【守住】%s击退了%s军，守军余 %d 人。") % [b.to, aname, int(cities[b.to].troops)])
		else:
			add_log(Lang.t("%s军攻%s不克，败退%s。") % [aname, b.to, b.from])
		_take_captives(b.att_gens, str(b.def_f), str(b.to), 0.1)
	if b.has("legion"):
		_legion_after(b, att_won)
	if int(b.player_side) >= 0:
		_player_after_battle(b, r, att_won)


func _player_after_battle(b: Dictionary, r: Dictionary, att_won: bool) -> void:
	var side := int(b.player_side)
	var won: bool = int(r.winner) == side
	var m := 10 + int(r.kills) * 3 + int(r.gen_kills) * 40 + (20 if won else 0)
	if b.leads:
		m = int(m * 1.5)
	var g := int(r.kills) * 2 + (40 if won else 5)
	player.merit = int(player.merit) + m
	player.gold = int(player.gold) + g
	player.kills = int(player.kills) + int(r.kills)
	player.hp = clampi(int(float(r.hp_pct) * 100.0) + sk("aid") * 5, 10, 100)
	var head := ""
	if side == 0:
		head = (Lang.t("攻克【%s】！") % b.to) if won else (Lang.t("进攻【%s】失利，全军退回%s。") % [b.to, b.from])
		if r.get("palace", false) and not won:
			head = Lang.t("已破【%s】外城，却在宫城折戟，全军退回%s。") % [b.to, b.from]
	else:
		head = (Lang.t("【%s】守住了！") % b.to) if won else (Lang.t("【%s】陷落……") % b.to)
	var txt := Lang.t("%s\n\n亲手斩获 %d 人，击破敌将 %d 员\n功勋 +%d　军资 +%d") % [head, int(r.kills), int(r.gen_kills), m, g]
	txt += _battle_spoils(r)
	if is_lord():
		_morale(won)
	if not last_captured.is_empty():
		txt += Lang.t("\n俘获：%s（到“将领与俘虏”中发落）") % "、".join(last_captured)
	if r.player_down:
		txt += Lang.t("\n你身负重伤，被袍泽拼死救下。")
	notices.append(txt)
	if my_lord() != "":      # 并肩打过仗：主公记你的功，同阵的将领与你有了袍泽之谊
		bond_add(my_lord(), (3 if b.leads else 2) if won else 0)
		for pg in (b.att_gens if side == 0 else b.def_gens):
			if gens.has(pg) and str(gens[pg].f) == str(player.f) and pg != my_lord():
				bond_add(pg, 3 if won else 1)
	for eg in (b.def_gens if side == 0 else b.att_gens):      # 败在你手下的敌将记着这一阵
		if gens.has(eg) and won:
			bond_add(eg, -6 if r.get("gens_down", []).has(eg) else -3)
	if b.has("summon_id"):
		_summon_done(int(b.summon_id), "ok")
	if side == 0 and att_won and not is_gov() and cities[b.to].f == player.f:
		player.city = b.to
		if b.leads and not is_lord() and int(player.rank) >= 5:
			if bond(my_lord()) >= 0:
				player.gov = b.to
				add_log(Lang.t("%s 因功受封%s太守。") % [player.name, b.to])
				notices.append(Lang.t("主公论功行赏：封你为【%s太守】！\n\n你现在可以在此征兵、领兵出征，\n羽翼丰满之后，亦可……自立为主。") % b.to)
			else:
				notices.append(Lang.t("【%s】是你打下来的，%s却另委他人镇守。\n\n主公对你心存芥蒂（交情 %d·%s）——交情不为负，才肯把城交给你。") % [b.to, my_lord(), bond(my_lord()), bond_name(bond(my_lord()))])
	check_rank()


func capture_city(c: String, newf: String, garrison: int, def_left: int) -> void:
	var oldf: String = cities[c].f
	var was_capital := is_capital(c)
	var old_lord := lord_of(oldf)
	cities[c].f = newf
	cities[c].troops = maxi(garrison, 6)
	var left: Array = faction_cities(oldf)
	var old_gens: Array = []
	for g in gens:
		if gens[g].city == c and gens[g].f == oldf:
			old_gens.append(g)
	for g in gens.keys():      # 牢里的俘虏：是破城这一家的人就此获救，别的转到新主手里接着关。这一家灭了，它各处的俘虏一并移交
		if str(gens[g].get("held", "")) == oldf and (gens[g].city == c or left.is_empty()):
			var home := str(gens[g].get("from", ""))
			if home == newf and newf != "player":
				_join(g, newf, c)
				add_log(Lang.t("%s 被%s军从牢中救出。") % [g, fname(newf)])
			else:
				gens[g]["held"] = newf
				gens[g].city = c
				gens[g]["since"] = year * 12 + month
				if newf == "player":
					gens[g]["tried"] = -9999
					last_captured.append(g)
	if not left.is_empty():
		_take_captives(old_gens, newf, c, 0.25)
		old_gens = old_gens.filter(func(g): return gens.has(g) and gens[g].f == oldf)
		# 国都陷落：迁都到剩下的城里兵力最多的一座
		if was_capital:
			var cap := _best_capital(oldf)
			factions[oldf]["capital"] = cap
			add_log(Lang.t("%s国都%s陷落，迁都%s。") % [fname(oldf), c, cap])
			if oldf == "player":
				notices.append(Lang.t("国都【%s】陷落！\n\n你率残部迁都【%s】，重整旗鼓。") % [c, cap])
			elif player.started and player.f == oldf:
				notices.append(Lang.t("国都【%s】陷落，%s迁都【%s】。") % [c, fname(oldf), cap])
		var refuge := ""
		for n in adj[c]:
			if cities[n].f == oldf:
				refuge = n
				break
		if refuge == "" or was_capital:
			refuge = capital_of(oldf) if capital_of(oldf) != "" else left[0]
		_merge_troops(refuge, def_left, _def_vet)
		for g in old_gens:
			gens[g].city = capital_of(oldf) if g == old_lord else refuge
		if player.started and player.f == oldf and player.city == c:
			player.city = refuge
			if player.gov == c:
				player.gov = ""
				notices.append(Lang.t("你丢了【%s】，太守之位不保，随军退往%s。") % [c, refuge])
	else:
		# 最后一城陷落：势力灭亡，昭告天下
		var all_gens: Array = []
		for g in gens:
			if gens[g].f == oldf:
				all_gens.append(g)
		var dead_name := fname(oldf)
		_forget_faction(oldf)
		for g in all_gens:      # 国灭：上下人等尽数被俘
			_make_captive(g, newf, c, g == old_lord, _downed.has(g))
		add_log(Lang.t("【%s】为【%s】所灭。") % [dead_name, fname(newf)])
		if player.started:
			notices.append(Lang.t("【天下震动】\n\n%s%d月，%s陷落。\n【%s】为【%s】所灭！") % [year_text(), month, c, dead_name, fname(newf)])
		if oldf == "player":
			player.f = ""
			player["diplo"] = {}
			player.rank = 5
			player.hegemon = false
			notices.append(Lang.t("最后一座城池陷落，你的基业尽失……\n\n留得青山在：你以在野之身（将军衔）可另投明主，东山再起。"))
		elif player.f == oldf:
			player.f = ""
			player.gov = ""
			notices.append(Lang.t("主家【%s】覆灭，你流落在野。\n\n军衔与功勋仍在，可前往别处另投明主。") % dead_name)
	if cities[c].f == newf and capital_of(newf) == "":
		_fix_capital(newf)


# ───────────── 将领：性格、俘虏、忠诚、俸禄 ─────────────

func trait_of(g: String) -> String:
	if DB.GENERAL_TRAITS.has(g):
		return DB.GENERAL_TRAITS[g]
	var h := absi(hash(g)) % 100
	if h < 22:
		return "loyal"
	if h < 42:
		return "greedy"
	if h < 60:
		return "proud"
	if h < 85:
		return "easy"
	return "ambitious"


func trait_name(g: String) -> String:
	return DB.TRAITS[trait_of(g)][0]


# 招募金：招降成功时一次付清，本事越大越贵
func fee(g: String) -> int:
	return int((30 + (int(gens[g].war) + int(gens[g].lead)) / 2) / 5) * 5


func is_captive(g: String) -> bool:
	return gens.has(g) and str(gens[g].get("held", "")) != ""


func is_free_agent(g: String) -> bool:
	return gens.has(g) and str(gens[g].f) == "" and str(gens[g].get("held", "")) == ""


# 归入某势力麾下
func _join(g: String, f: String, city := "") -> void:
	gens[g].f = f
	gens[g]["held"] = ""
	gens[g]["gov"] = ""
	gens[g]["summon"] = false
	gens[g].erase("post")
	_convoy_end(g)
	gens[g].erase("hold")
	gens[g].erase("follow")
	if city != "":
		gens[g].city = city
	if f == "player":
		gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)), 40, 75)


func my_gens() -> Array:
	var out: Array = []
	for g in gens:
		if gens[g].f == "player":
			out.append(g)
	out.sort_custom(func(a, b): return int(gens[a].war) + int(gens[a].lead) > int(gens[b].war) + int(gens[b].lead))
	return out


func my_captives() -> Array:
	var out: Array = []
	for g in gens:
		if str(gens[g].get("held", "")) == "player":
			out.append(g)
	return out


# 流落在我方城中的在野人物
func my_free_agents() -> Array:
	var out: Array = []
	for g in gens:
		if is_free_agent(g) and cities.has(gens[g].city) and cities[gens[g].city].f == "player":
			out.append(g)
	return out


func income() -> int:
	var n := 0
	for c in faction_cities("player"):
		n += int(DB.CITY_INCOME[clampi(int(cities[c].size), 1, 3)])
		if capital_of("player") == c:
			n += DB.CAPITAL_INCOME
	for v in villages:      # 直辖的村子交租；封出去的归各将领
		if village_f(v) == "player" and village_owner(v) == "":
			n += 5 + int(pros(v) * 0.3)
	return n


# 忠诚的底线：没有赏赐和胜仗撑着，每月会朝这个数滑落 1 点
func loyalty_floor(g: String) -> int:
	return _loyalty_base(g) + (8 if not fiefs_of(g).is_empty() else 0)


func _loyalty_base(g: String) -> int:
	match trait_of(g):
		"loyal":
			return 70
		"easy":
			return 55
		"proud":
			return 58 if (int(player.war) >= int(gens[g].war) or player.hegemon) else 38
		"greedy":
			return 26
		"ambitious":
			return 18
	return 45


# 招降成功率
func recruit_chance(g: String, rich := false) -> float:
	var tr := trait_of(g)
	var p := float(DB.TRAITS[tr][2])
	var from := str(gens[g].get("from", ""))
	var home_alive: bool = from != "" and factions.has(from)
	p += bond(g) / 200.0      # 旧日的恩怨：有交情的好说话，结过梁子的难
	match tr:
		"loyal":
			if not home_alive:
				p += 0.25
		"greedy":
			if rich:
				p += 0.25
		"proud":
			if gens[g].get("beaten", false) or int(player.war) >= int(gens[g].war):
				p += 0.3
	if rich:
		p += 0.2
	if gens[g].get("was_lord", false):
		p -= 0.2
	if is_free_agent(g):
		p += 0.25
	var held := year * 12 + month - int(gens[g].get("since", year * 12 + month))
	p += minf(0.2, held * 0.02)      # 关得越久越容易松口
	return clampf(p, 0.02, 0.95)


func chance_text(p: float) -> String:
	if p >= 0.6:
		return Lang.t("易")
	if p >= 0.35:
		return Lang.t("中")
	if p >= 0.18:
		return Lang.t("难")
	return Lang.t("极难")


# 俘获（或擒获）一名人物。玩家为君主时留待发落；别的势力当场劝降，不从则放归或流落在野
func _make_captive(g: String, captor: String, city: String, was_lord := false, beaten := false) -> void:
	if not gens.has(g):
		return
	var from := str(gens[g].f)
	gens[g]["gov"] = ""
	if captor == "player":
		gens[g]["from"] = from
		gens[g]["held"] = "player"
		gens[g]["since"] = year * 12 + month
		gens[g]["tried"] = -9999
		gens[g]["was_lord"] = was_lord
		gens[g]["beaten"] = beaten
		gens[g].f = ""
		gens[g].city = city
		last_captured.append(g)
		return
	var p := 0.15 if was_lord else float(DB.TRAITS[trait_of(g)][2]) * 0.6 + 0.2
	if from != "" and factions.has(from) and not faction_cities(from).is_empty():
		if rng.randf() < p * 0.6:
			_join(g, captor, city)
			add_log(Lang.t("%s 兵败被俘，降了%s。") % [g, fname(captor)])
		else:
			gens[g].city = capital_of(from)      # 逃归或被放还
	elif rng.randf() < p:
		_join(g, captor, city)
		add_log(Lang.t("%s 归降%s。") % [g, fname(captor)])
	else:      # 主家已亡、又不肯降：押回去关着，不是放他走
		var jail := capital_of(captor) if capital_of(captor) != "" else city
		gens[g]["from"] = from
		gens[g]["held"] = captor
		gens[g]["since"] = year * 12 + month
		gens[g]["was_lord"] = was_lord
		gens[g].f = ""
		gens[g].city = jail
		add_log(Lang.t("%s 不肯归降，被%s押往%s囚禁。") % [g, fname(captor), jail])


# 每月：各家牢里的俘虏——关久了有人松口，偶尔有人逃脱；关他的那家亡了就重获自由
func _held_month() -> void:
	for g in gens.keys():
		var h := str(gens[g].get("held", ""))
		if h == "" or h == "player" or h == "party" or h == "comp":
			continue
		if not factions.has(h) or capital_of(h) == "":      # 关他的那家没了（正常在城破时就已移交，这里兜底）
			var to0 := _settle(g, h)
			if to0 != "":
				add_log(Lang.t("%s 趁乱脱身，投了%s。") % [g, fname(to0)])
			continue
		if not cities.has(gens[g].city) or str(cities[gens[g].city].f) != h:
			gens[g].city = capital_of(h)
		var p := 0.03 if gens[g].get("was_lord", false) else float(DB.TRAITS[trait_of(g)][2]) * 0.2 + 0.04
		var r := rng.randf()
		if r < p:
			_join(g, h, str(gens[g].city))
			add_log(Lang.t("%s 被囚日久，降了%s。") % [g, fname(h)])
		elif r > 0.98:
			var to1 := _settle(g, h)
			if to1 != "":
				add_log(Lang.t("%s 越狱出逃，投了%s。") % [g, fname(to1)])
			else:
				gens[g]["held"] = h
	for g in gens.keys():      # 旧存档里遗留的在野人物：各投一家
		if is_free_agent(g) and not (cities.has(gens[g].city) and str(cities[gens[g].city].f) == "player"):
			var to2 := _settle(g, "")
			if to2 != "":
				add_log(Lang.t("在野的%s出仕%s。") % [g, fname(to2)])


# 一个人眼下归谁（给人看）：在某家麾下，或被俘于某处
func gen_status(g: String) -> String:
	if not gens.has(g):
		return ""
	var h := str(gens[g].get("held", ""))
	if h == "party":
		return Lang.t("被俘·押在你军中")
	if h == "comp":
		return Lang.t("你的同伴")
	if h == "player":
		return Lang.t("被俘于%s（你的牢中）") % str(gens[g].city)
	if h != "":
		return Lang.t("被俘于%s（%s）") % [str(gens[g].city), fname(h)]
	if str(gens[g].f) == "":
		return Lang.t("无主")
	return fname(str(gens[g].f))


# 各家牢里关着的人（给人看）
func held_by(f: String) -> Array:
	var out: Array = []
	for g in gens:
		if str(gens[g].get("held", "")) == f:
			out.append(g)
	return out


# 一批战败的武将各自碰运气：p 为寻常几率，被玩家亲手击破的更难脱身
func _take_captives(names: Array, captor: String, city: String, p: float) -> void:
	if not factions.has(captor):
		return
	for g in names:
		if not gens.has(g) or gens[g].f == captor or g == lord_of(str(gens[g].f)):
			continue
		var beaten: bool = captor == "player" and _downed.has(g)
		if rng.randf() < (0.7 if beaten else p):
			_make_captive(g, captor, city, false, beaten)


# 君主对俘虏、在野人物、麾下将领的处置。返回要告诉玩家的话。
func act_recruit_gen(g: String, rich := false) -> String:
	if not is_lord() or not gens.has(g) or not (str(gens[g].get("held", "")) == "player" or is_free_agent(g)):
		return Lang.t("此人不在你掌握之中。")
	var now := year * 12 + month
	if int(gens[g].get("tried", NEVER)) == now:
		return Lang.t("%s 本月已经谈过，下月再说。") % g
	var cost := fee(g) * (2 if rich else 1)
	if int(player.gold) < cost:
		return Lang.t("军资不足：招募金需 %d 金（谈成才付）。") % cost
	var p := recruit_chance(g, rich)
	gens[g]["tried"] = now
	if rng.randf() < p:
		player.gold = int(player.gold) - cost
		gens[g]["loy"] = 50 + (12 if rich else 0) + (8 if trait_of(g) == "easy" else 0)
		_join(g, "player")
		add_log(Lang.t("%s 归降，投入你麾下。") % g)
		changed.emit()
		return Lang.t("【%s】沉吟良久，终于拜倒：“愿效犬马之劳。”\n\n武力 %d　统率 %d　性格：%s\n付招募金 %d 金") % [g, int(gens[g].war), int(gens[g].lead), trait_name(g), cost]
	changed.emit()
	return Lang.t("【%s】%s\n\n（性格：%s。没谈成不花钱；下月可以再试，关得越久越容易松口。）") % [g, [Lang.t("冷笑不语。"), Lang.t("别过头去：“要杀便杀。”"), Lang.t("只说还要再想想。")][rng.randi() % 3], trait_name(g)]


func act_release(g: String) -> String:
	if not is_captive(g) or str(gens[g].held) != "player":
		return Lang.t("此人不是你的俘虏。")
	var from := str(gens[g].get("from", ""))
	gens[g]["held"] = ""
	var went := _settle(g, "player")
	var where := Lang.t("回%s去了") % fname(from) if went == from else (Lang.t("投%s去了") % fname(went) if went != "" else Lang.t("不知所终"))
	for o in my_gens():      # 仁义之举，忠义之士看在眼里
		if trait_of(o) == "loyal":
			gens[o]["loy"] = mini(100, int(gens[o].get("loy", 50)) + 3)
	bond_add(g, 20)      # 不杀之恩
	add_log(Lang.t("你释放了%s。") % g)
	changed.emit()
	return Lang.t("你命人解开绳索，放【%s】离去。他%s。") % [g, where]


func act_execute(g: String) -> String:
	if not is_captive(g) or str(gens[g].held) != "player":
		return Lang.t("此人不是你的俘虏。")
	gens.erase(g)
	for o in my_gens():
		gens[o]["loy"] = maxi(0, int(gens[o].get("loy", 50)) - (8 if trait_of(o) == "loyal" else 4))
	add_log(Lang.t("你下令处斩%s。") % g)
	changed.emit()
	return Lang.t("【%s】伏诛。\n\n帐下诸将默然，人人自危（忠诚下降）。") % g


func act_gift(g: String) -> String:
	if not gens.has(g) or gens[g].f != "player":
		return Lang.t("此人不在你麾下。")
	if int(gens[g].get("loy", 50)) >= 100:
		return ""      # 忠诚已满，不必再赏，也不花钱
	if int(player.gold) < 50:
		return Lang.t("军资不足（赏赐需 50 金）。")
	player.gold = int(player.gold) - 50
	var up: int = {"greedy": 15, "loyal": 5}.get(trait_of(g), 8)
	gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + up)
	changed.emit()
	return ""


# ───────────── 太守与自由行动的将领 ─────────────

# ───────────── 太守：守土有责。自己截税募兵，守不住就来找你要援兵 ─────────────

# 这座城眼下的防务压力：邻近交战敌城能派出的兵、正朝这里来的敌军，与守军之比
func city_threat(c: String) -> int:
	var f := str(cities[c].f)
	var t := 0.0
	for n in adj[c]:
		var o := str(cities[n].f)
		if o != f and factions.has(o) and at_war(f, o):
			t = maxf(t, float(cities[n].troops) * 0.65)
	for p in World.parties:
		if p.kind == "army" and str(p.b.get("to", "")) == c and str(p.f) != f:
			t += float(p.men)
	return int(t)


func city_pressure(c: String) -> float:
	return city_threat(c) / maxf(1.0, float(cities[c].troops) * 1.15)


# 太守肯出几分力：看忠诚
func gov_zeal(g: String) -> float:
	var loy := int(gens[g].get("loy", 50))
	return 1.0 if loy >= 70 else (0.7 if loy >= 40 else 0.4)


func city_tax(c: String) -> int:
	return int(DB.CITY_INCOME[clampi(int(cities[c].size), 1, 3)]) + (DB.CAPITAL_INCOME if capital_of(str(cities[c].f)) == c else 0)


# 有待你批示的请示（太守求援之类）
func reqs() -> Array:
	if not player.has("reqs"):
		player["reqs"] = []
	return player.reqs


# 每月：各城太守看防务压力截税募兵；压力太大就上书求援
func _gov_month() -> void:
	var notes: Array = []
	var taken := 0
	for g in my_gens():
		if not is_gov_gen(g):
			continue
		var c := str(gens[g].gov)
		if not cities.has(c) or str(cities[c].f) != "player" or str(gens[g].city) != c:
			continue
		var pr := city_pressure(c)
		var zeal := gov_zeal(g)
		# 太平时截两成税，吃紧时五成，危急时八成；不忠的出工不出力
		var share := (0.2 if pr < 0.8 else (0.5 if pr < 1.3 else 0.8)) * zeal
		var room := int(cities[c].cap) - int(cities[c].troops)
		var gold := mini(int(city_tax(c) * share), int(player.gold) - taken)
		var n := mini(room, int(gold / RECRUIT_COST * (1.0 + int(gens[g].lead) / 200.0)))
		if n > 0:
			var spent := int(ceil(n * RECRUIT_COST / (1.0 + int(gens[g].lead) / 200.0)))
			_merge_troops(c, n, 0.0)
			taken += spent
			notes.append(Lang.t("%s（%s）+%d") % [c, g, n])
		# 募了兵还是顶不住：上书求援（两个月内不重复）
		if city_pressure(c) > 1.3 and mstamp() - int(gens[g].get("req_m", NEVER)) >= 2:
			gens[g]["req_m"] = mstamp()
			_gov_request(g, c)
	if taken > 0:
		player.gold = int(player.gold) - taken
		book("gov", -taken)
		add_log(Lang.t("太守截税募兵 %d 金：%s") % [taken, "、".join(notes.slice(0, 5)) + (Lang.t(" 等") if notes.size() > 5 else "")])


# 太守求援：他自己先想好几条路，由你批
func _gov_request(g: String, c: String) -> void:
	var need := maxi(20, int(city_threat(c) * 1.15) - int(cities[c].troops))
	var opts: Array = []
	# 一、从邻近有余力的自家城调兵
	var best := ""
	var spare := 0
	for n in adj[c]:
		if str(cities[n].f) != "player":
			continue
		var s := int(cities[n].troops) - maxi(40, int(city_threat(n) * 1.15))
		if s > spare:
			spare = s
			best = n
	if best != "" and spare >= 20:
		opts.append({"kind": "move", "from": best, "n": mini(spare, need)})
	# 二、拨钱让他就地募兵
	var cash := mini(400, int(ceil(need * RECRUIT_COST / 50.0)) * 50)
	var room := int(cities[c].cap) - int(cities[c].troops)
	if room >= 10 and cash >= 50:
		opts.append({"kind": "gold", "gold": cash, "n": mini(room, int(cash / RECRUIT_COST))})
	# 三、派一员不当太守的将领带部曲去协防（先挑离得近、兵多的）
	var helper := ""
	var hm := 0
	for h in my_gens():
		if is_gov_gen(h) or str(gens[h].city) == c or int(gens[h].get("loy", 50)) < 40:
			continue
		if (str(gens[h].city) == str(player.city) or adj[c].has(str(gens[h].city))) and gen_men(h) > hm:
			hm = gen_men(h)
			helper = h
	if helper != "" and hm >= 10:
		opts.append({"kind": "gen", "g": helper, "n": hm / 2})
	opts.append({"kind": "none"})
	reqs().append({"type": "gov_aid", "g": g, "c": c, "threat": city_threat(c), "troops": int(cities[c].troops), "opts": opts})
	add_log(Lang.t("%s太守%s上书求援。") % [c, g])
	changed.emit()


# 请示上的一条路，写给人看
func req_opt_text(q: Dictionary, o: Dictionary) -> String:
	match str(o.kind):
		"move":
			return Lang.t("从【%s】调 %d 人过去　（%s 现有 %d）") % [str(o.from), int(o.n), str(o.from), int(cities[str(o.from)].troops) if cities.has(str(o.from)) else 0]
		"gold":
			return Lang.t("拨 %d 金，让他就地募 %d 人") % [int(o.gold), int(o.n)]
		"gen":
			return Lang.t("派%s带部曲 %d 人前去协防") % [str(o.g), int(o.n)]
	return Lang.t("“自己想办法。”　（%s忠诚 -3）") % str(q.g)


func req_text(q: Dictionary) -> String:
	var g := str(q.g)
	var c := str(q.c)
	return Lang.t("【%s太守 %s 上书】\n\n“%s兵 %d，邻近敌军能来 %d 人，末将已尽力募兵，仍恐不支。\n恳请主公定夺。”\n\n（他忠诚 %d——%s）") % [c, g, c, int(cities[c].troops) if cities.has(c) else 0, int(q.threat), int(gens[g].get("loy", 50)) if gens.has(g) else 0,
		Lang.t("会死守到底") if gens.has(g) and gov_zeal(g) >= 1.0 else (Lang.t("守得还算尽心") if gens.has(g) and gov_zeal(g) >= 0.7 else Lang.t("未必肯拼命"))]


# 你批了第 i 条
func answer_req(i: int) -> String:
	if reqs().is_empty():
		return ""
	var q: Dictionary = reqs().pop_front()
	var g := str(q.g)
	var c := str(q.c)
	if not gens.has(g) or not cities.has(c) or str(cities[c].f) != "player":
		return Lang.t("这封上书已经过时了。")
	var o: Dictionary = q.opts[clampi(i, 0, q.opts.size() - 1)]
	var out := ""
	match str(o.kind):
		"move":
			var from := str(o.from)
			var n := mini(int(o.n), maxi(0, int(cities[from].troops) - 10)) if cities.has(from) and str(cities[from].f) == "player" else 0
			if n <= 0:
				return Lang.t("%s已无兵可调。") % from
			var v := vet(from)
			cities[from].troops = int(cities[from].troops) - n
			_merge_troops(c, n, v)
			out = Lang.t("自%s调兵 %d 人增援%s。") % [from, n, c]
		"gold":
			if int(player.gold) < int(o.gold):
				reqs().push_front(q)
				return Lang.t("府库不足 %d 金。") % int(o.gold)
			player.gold = int(player.gold) - int(o.gold)
			_merge_troops(c, mini(int(o.n), maxi(0, int(cities[c].cap) - int(cities[c].troops))), 0.0)
			out = Lang.t("拨 %d 金，%s在%s募得新兵。") % [int(o.gold), g, c]
		"gen":
			var h := str(o.g)
			if not gens.has(h) or str(gens[h].f) != "player":
				return Lang.t("%s已不在麾下。") % h
			var m := mini(int(o.n), gen_men(h))
			gens[h]["men"] = gen_men(h) - m
			gens[h].city = c
			gens[h]["summon"] = false
			gens[h].erase("post")
			_convoy_end(h)
			gens[h].erase("hold")
			gens[h].erase("follow")
			_merge_troops(c, m, 1.0)
			out = Lang.t("%s带部曲 %d 人赶赴%s协防。") % [h, m, c]
		_:
			gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - 3)
			out = Lang.t("%s领命退下，面有难色。（忠诚 -3，现 %d）") % [g, int(gens[g].loy)]
	if str(o.kind) != "none":
		gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + 2)
		out += Lang.t("\n%s感念主公体恤。（忠诚 +2，现 %d）") % [g, int(gens[g].loy)]
	add_log(out.split("\n")[0])
	changed.emit()
	return out


# 敌军兵临你的城下：太守肯出几分力，看忠诚
func _gov_stand(b: Dictionary) -> void:
	var c := str(b.to)
	var g := gov_of(c)
	if g == "" or str(gens[g].city) != c:
		return
	var loy := int(gens[g].get("loy", 50))
	if loy >= 70:      # 死守：发动城中丁壮上城
		var extra := int(int(b.def_troops) * 0.12)
		b.def_troops = int(b.def_troops) + extra
		_merge_troops(c, extra, 0.0)
		add_log(Lang.t("%s太守%s发动丁壮 %d 人上城死守。") % [c, g, extra])
	elif loy < 40:     # 不肯拼命：军心涣散，开战前就散了一批
		var lost := int(int(b.def_troops) * 0.12)
		b.def_troops = maxi(6, int(b.def_troops) - lost)
		cities[c].troops = maxi(6, int(cities[c].troops) - lost)
		add_log(Lang.t("%s太守%s无心死守，守军散去 %d 人。") % [c, g, lost])


func gov_of(c: String) -> String:
	for g in gens:
		if gens[g].f == "player" and str(gens[g].get("gov", "")) == c:
			return g
	return ""


func is_gov_gen(g: String) -> bool:
	return gens.has(g) and str(gens[g].get("gov", "")) != ""


# ───── 将领的部曲：麾下每员将领自带一支兵，随驾时与你合兵一处 ─────

# 带得了多少：统率越高越多
func gen_cap(g: String) -> int:
	return (30 + int(gens[g].lead)) if gens.has(g) else 0


func gen_men(g: String) -> int:
	if not gens.has(g):
		return 0
	return int(gens[g].get("men", gen_cap(g) / 2))


func host(list: Array) -> int:
	var n := 0
	for g in list:
		n += gen_men(g)
	return n


# 随驾的将领（至多 n 员），部曲多的排前头
func followers(n: int) -> Array:
	var l: Array = my_gens().filter(func(g): return is_follower(g)) if is_lord() else []
	l.sort_custom(func(x, y): return gen_men(x) > gen_men(y))
	return l.slice(0, n)


# 每月：在自家城里的将领补员
func _gens_muster() -> void:
	for g in my_gens():
		if cities.has(str(gens[g].city)) and cities[gens[g].city].f == "player":
			gens[g]["men"] = mini(gen_cap(g), gen_men(g) + 8 + int(gens[g].lead) / 10)


# 在你身边、愿意跟着你走的将领
func is_follower(g: String) -> bool:
	return gens.has(g) and gens[g].f == "player" and not is_gov_gen(g) and not is_posted(g) and with_me(g) and int(gens[g].get("loy", 50)) >= 40


# 人在你身边：跟着你走的（哪怕你进了别家的城、在野外），或与你同在一城
func with_me(g: String) -> bool:
	return gens.has(g) and (gens[g].get("follow", false) or gens[g].city == player.city)


# 奉你之命驻守某城，或正在赶去赴任的路上：不随驾、不自己挪窝
func is_posted(g: String) -> bool:
	return gens.has(g) and (str(gens[g].get("hold", "")) != "" or gens[g].has("post") or gens[g].has("convoy") or gens[g].has("tax"))


func role_text(g: String) -> String:
	if is_gov_gen(g):
		return Lang.t("%s太守（%s）") % [gens[g].gov, Lang.t("伺机进取") if gens[g].get("agg", false) else Lang.t("固守")]
	if gens[g].has("convoy"):
		return convoy_text(g)
	if gens[g].has("tax"):
		return taxman_text(g)
	if gens[g].has("post"):
		return Lang.t("奉命赶赴%s%s（现于%s）") % [str(gens[g].post.to), Lang.t("就任太守") if gens[g].post.gov else Lang.t("驻守"), gens[g].city]
	if gens[g].f == "player" and not legion_of(g).is_empty():
		return Lang.t("%s%s，驻%s") % [legion_name(legion_of(g)), Lang.t("主帅") if str(legion_of(g).leader) == g else Lang.t("部将"), gens[g].city]
	if str(gens[g].get("hold", "")) != "":
		return Lang.t("奉命驻守%s") % gens[g].city
	if gens[g].get("summon", false) and not with_me(g):
		return Lang.t("奉召赶来（现于%s）") % gens[g].city
	if with_me(g):
		return Lang.t("随驾") if is_follower(g) else Lang.t("在%s（心怀不满，不肯随行）") % gens[g].city
	return Lang.t("自行驻于%s") % gens[g].city


func act_appoint(g: String) -> String:
	if not is_lord() or not gens.has(g) or gens[g].f != "player":
		return Lang.t("此人不在你麾下。")
	var c: String = gens[g].city
	if not cities.has(c) or cities[c].f != "player":
		return Lang.t("%s不在你手中。") % c
	var cur := gov_of(c)
	if cur != "":
		gens[cur]["gov"] = ""
	gens[g]["gov"] = c
	gens[g]["summon"] = false
	gens[g].erase("post")
	_convoy_end(g)
	gens[g].erase("hold")
	gens[g].erase("follow")
	gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + 4)      # 委以重任
	add_log(Lang.t("你任命%s为%s太守。") % [g, c])
	changed.emit()
	return ""


func act_dismiss(g: String) -> String:
	if not is_gov_gen(g) or gens[g].f != "player":
		return Lang.t("此人并非太守。")
	gens[g]["gov"] = ""
	changed.emit()
	return ""


# 召到身边：此后每月朝你所在的城赶一程
func act_summon(g: String) -> String:
	if not gens.has(g) or gens[g].f != "player":
		return Lang.t("此人不在你麾下。")
	if is_gov_gen(g):
		return Lang.t("%s身为太守，须先免职才能调动。") % g
	if with_me(g) and not is_posted(g):
		return Lang.t("%s已在你身边。") % g
	gens[g]["summon"] = true
	gens[g].erase("post")
	_convoy_end(g)
	gens[g].erase("hold")
	changed.emit()
	return ""


# 远程差遣：令将领去你的某座城驻守或就任太守。每月沿己方城池赶一程，到了自动上任
func act_post(g: String, c: String, gov: bool) -> String:
	if not is_lord() or not gens.has(g) or gens[g].f != "player":
		return Lang.t("此人不在你麾下。")
	if not cities.has(c) or cities[c].f != "player":
		return Lang.t("%s不在你手中。") % c
	var here: String = gens[g].city
	if here != c and _step_toward(here, c) == "":
		return Lang.t("从%s到%s没有己方城池相连的路。") % [here, c]
	_convoy_end(g)
	gens[g]["gov"] = ""
	gens[g]["summon"] = false
	gens[g].erase("hold")
	gens[g].erase("follow")
	gens[g]["post"] = {"to": c, "gov": gov}
	if here == c:
		_post_arrive(g)
	else:
		add_log(Lang.t("你令%s前往%s%s，约 %d 天到。") % [g, c, Lang.t("就任太守") if gov else Lang.t("驻守"), post_days(here, c)])
		_road_start(g, c, "post")
	changed.emit()
	return ""


# 沿己方城池从 a 到 b 大约要走几天；走不通返回 -1
func post_days(a: String, b: String) -> int:
	var d := 0.0
	while a != b:
		var n := _step_toward(a, b)
		if n == "":
			return -1
		d += World.city_pos(a).distance_to(World.city_pos(n))
		a = n
	return int(ceil(d / World.BASE_SPEED))


# 沿己方城池从 a 到 b 要走几站；走不通返回 -1
func post_eta(a: String, b: String) -> int:
	if a == b:
		return 0
	return int(_hops_from(b, a).get(a, -1))


# 沿己方城池从 a 出发，到各城要走几站（走不到的不在表里）；给了 stop 就找到它为止
func _hops_from(a: String, stop := "") -> Dictionary:
	var d := {a: 0}
	var queue: Array = [a]
	var i := 0
	while i < queue.size():
		var c: String = queue[i]
		i += 1
		for n in adj[c]:
			if not d.has(n) and cities[n].f == "player":
				d[n] = int(d[c]) + 1
				if n == stop:
					return d
				queue.append(n)
	return d


func _post_arrive(g: String) -> void:
	var po: Dictionary = gens[g].post
	var c := str(po.to)
	gens[g].erase("post")
	_convoy_end(g)
	if po.gov:
		var cur := gov_of(c)
		if cur != "" and cur != g:
			gens[cur]["gov"] = ""
		gens[g]["gov"] = c
		gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + 4)
		add_log(Lang.t("%s 抵达%s，就任太守。") % [g, c])
	else:
		gens[g]["hold"] = c
		add_log(Lang.t("%s 抵达%s，就地驻守。") % [g, c])


# 奉召的将领该奔哪座城：你就在自家城里便是那座，否则是离你眼下位置最近的自家城
func _muster_city() -> String:
	if cities.has(str(player.city)) and cities[player.city].f == "player" and player.get("in_city", false):
		return str(player.city)
	var at: Vector2 = World.player_pos()
	var best := ""
	var bd := INF
	for c in faction_cities("player"):
		var d := Vector2(float(cities[c].lon), float(cities[c].lat)).distance_squared_to(at)
		if d < bd:
			bd = d
			best = c
	return best


# 从 a 城沿己方城池走向 b 城的下一站；走不通返回 ""
func _step_toward(a: String, b: String) -> String:
	if a == b:
		return ""
	var prev := {b: ""}
	var queue: Array = [b]
	var i := 0
	while i < queue.size():
		var c: String = queue[i]
		i += 1
		for n in adj[c]:
			if not prev.has(n) and cities[n].f == "player":
				prev[n] = c
				if n == a:
					return c
				queue.append(n)
	return ""


func _is_frontier(c: String) -> bool:
	for n in adj[c]:
		if cities[n].f != "player":
			return true
	return false


# 每月：不是太守的将领自己拿主意——赶去随驾，或去守边，或留在原地
func _free_gens_month() -> void:
	_convoy_memo.clear()
	_convoy_memo_on = true
	_free_gens_each()
	_convoy_memo_on = false
	_convoy_memo.clear()


func _free_gens_each() -> void:
	for g in my_gens():
		if is_gov_gen(g):
			if not cities.has(gens[g].gov) or cities[gens[g].gov].f != "player":
				gens[g]["gov"] = ""      # 城丢了，太守之职自然没了
			else:
				gens[g].city = gens[g].gov
			continue
		if road_party(g) != null:      # 正带队走在路上：由地图上那支队伍说了算
			continue
		gens[g].erase("road")
		var here: String = gens[g].city
		if not cities.has(here) or cities[here].f != "player":
			gens[g].city = capital_of("player")
			continue
		if gens[g].has("convoy"):
			_convoy_plan(g)
			continue
		if gens[g].has("tax"):
			_taxman_start(g)
			continue
		if gens[g].has("post"):      # 还没上路（被截回来了、路断过）：再出发
			var dest := str(gens[g].post.to)
			if not cities.has(dest) or cities[dest].f != "player":
				gens[g].erase("post")
				_convoy_end(g)
				add_log(Lang.t("%s已失，%s的差遣作罢。") % [dest, g])
			elif here == dest:
				_post_arrive(g)
			elif not _road_start(g, dest, "post"):
				gens[g].erase("post")
				_convoy_end(g)
				add_log(Lang.t("去%s的路断了，%s的差遣作罢。") % [dest, g])
			continue
		if str(gens[g].get("hold", "")) != "":
			if str(gens[g].hold) == here:
				continue
			gens[g].erase("hold")
		var loy := int(gens[g].get("loy", 50))
		if with_me(g):      # 在你身边的就一直跟着：你走到哪座自家的城，他的人也算在哪
			gens[g]["summon"] = false
			gens[g]["follow"] = true
			if cities.has(str(player.city)) and cities[player.city].f == "player":
				gens[g].city = player.city
			continue
		if gens[g].get("summon", false):
			# 奉召：一个月赶三站，奔离你最近的自家城；到了（或无路可通，只好绕道）就归队，你在野外、在别家城里也一样
			var goal := _muster_city()
			var hops := post_eta(here, goal) if goal != "" else -1
			if hops < 0 or hops <= 3:
				if goal != "":
					gens[g].city = goal
				gens[g]["summon"] = false
				gens[g]["follow"] = true
				add_log(Lang.t("%s 赶到，随驾听用。") % g)
			else:
				for i in 3:
					gens[g].city = _step_toward(str(gens[g].city), goal)
			continue
		var p := 0.7 if loy >= 70 else (0.45 if loy >= 50 else 0.15)
		if trait_of(g) == "proud":
			p += 0.1
		if rng.randf() < p:
			var nxt := _step_toward(here, str(player.city))
			if nxt != "":
				gens[g].city = nxt
		elif not _is_frontier(here) and rng.randf() < 0.35:
			# 腹地无事，自行去邻近的边城驻防
			for n in adj[here]:
				if cities[n].f == "player" and _is_frontier(n):
					gens[g].city = n
					break


# ───── 调兵：指定一员将领，由他自己挑兵力吃亏的边城，把内地的余兵一趟趟带过去；人和兵都沿己方城池走 ─────

const CONVOY_MIN := 20      # 少于这些不值得跑一趟

# 这座城挨着交战之敌，或有敌军正扑过来：是前线，兵不外调
func convoy_front(c: String) -> bool:
	if _convoy_memo_on:
		var k := "f:" + c
		if not _convoy_memo.has(k):
			_convoy_memo[k] = not legion_foes(c).is_empty() or city_threat(c) > 0
		return _convoy_memo[k]
	return not legion_foes(c).is_empty() or city_threat(c) > 0


# 月初几十员调兵的将领挨个盘算时，对面的兵力（别家的城、路上的敌军）是不变的：算一遍记下来，不必每人每城都把地图上的队伍数一遍
var _convoy_memo := {}
var _convoy_memo_on := false


# 边城对面压着多少兵：挨着的别家城里最强的一座（交战的全算，没开战的算一半），加上正朝这里来的敌军
func convoy_foe(c: String) -> int:
	if _convoy_memo_on and _convoy_memo.has(c):
		return _convoy_memo[c]
	var w := 0.0
	for n in adj[c]:
		var o := str(cities[n].f)
		if o == "player" or not factions.has(o):
			continue
		w = maxf(w, float(cities[n].troops) * (1.0 if at_war("player", o) else 0.5))
	for p in World.parties:
		if p.kind == "army" and str(p.b.get("to", "")) == c and str(p.f) != "player":
			w += float(p.men)
	if _convoy_memo_on:
		_convoy_memo[c] = int(w)
	return int(w)


# 正往 c 城送的兵：别的调兵队手上带着的，加上空着手正去收兵的那几队打算带的
func convoy_inbound(c: String, skip := "") -> int:
	var n := 0
	for g in gens:
		if g != skip and gens[g].has("convoy") and str(gens[g].convoy.to) == c:
			n += maxi(int(gens[g].convoy.men), int(gens[g].convoy.get("plan", 0)))
	return n


# c 城的守军（连同已在路上的）比对面少：吃亏
func convoy_short(c: String, skip := "") -> bool:
	return cities.has(c) and str(cities[c].f) == "player" and int(cities[c].troops) + convoy_inbound(c, skip) < convoy_foe(c)


# c 城还要多少兵：吃亏的补到对面的一倍二（至多容量三倍）；不吃亏的前线城接着屯，屯到容量两倍
func convoy_need(c: String, skip := "") -> int:
	if not cities.has(c) or str(cities[c].f) != "player":
		return 0
	var cap := int(cities[c].cap)
	var have := int(cities[c].troops) + convoy_inbound(c, skip)
	var foe := convoy_foe(c)
	if have < foe:
		return maxi(0, mini(foe * 6 / 5, cap * 3) - have)
	if convoy_front(c):
		return maxi(0, cap * 2 - have)
	return 0


# 调兵时这座城自己要留多少：四面都是自家城留两成（按容量算）；挨着别家的留四成，且不少于对面兵力的一倍二
func convoy_keep(c: String) -> int:
	if _convoy_memo_on:
		var k := "k:" + c
		if not _convoy_memo.has(k):
			_convoy_memo[k] = _convoy_keep(c)
		return _convoy_memo[k]
	return _convoy_keep(c)


func _convoy_keep(c: String) -> int:
	var cap := int(cities[c].cap)
	for n in adj[c]:
		if str(cities[n].f) != "player":
			return maxi(cap * 2 / 5, convoy_foe(c) * 6 / 5)
	return maxi(60, cap / 5)


# c 城能抽出多少兵送往 dest（边城、前线也抽，只是得先留够压住对面的）
func convoy_spare(c: String, dest: String) -> int:
	if c == dest or str(cities[c].f) != "player":
		return 0
	return maxi(0, int(cities[c].troops) - convoy_keep(c))


# 离 here 最近、有余兵可抽的城
func _convoy_source(here: String, dest: String) -> String:
	var best := ""
	var be := 0
	var bn := 0
	var hops := _hops_from(here)
	if not hops.has(dest):
		return ""
	for c in faction_cities("player"):
		if not hops.has(c):
			continue
		var n := convoy_spare(c, dest)
		if n < CONVOY_MIN:
			continue
		var e := int(hops[c])
		if best == "" or e < be or (e == be and n > bn):
			best = c
			be = e
			bn = n
	return best


# 可能要兵的城：对面压着兵的，或是前线。别的城怎么算都不缺，挑去处时不必看（城的先后次序不变）
func _convoy_cands() -> Array:
	if _convoy_memo_on and _convoy_memo.has("cands"):
		return _convoy_memo["cands"]
	var out: Array = []
	for c in faction_cities("player"):
		if convoy_foe(c) > 0 or convoy_front(c):
			out.append(c)
	if _convoy_memo_on:
		_convoy_memo["cands"] = out
	return out


# 将领自己挑去处：走得到的边城里最缺兵的一座（一样缺就挑近的）；need_src 时还得有地方抽得出兵
func _convoy_dest(g: String, need_src: bool) -> String:
	var here := str(gens[g].city)
	var mine: Array = _convoy_cands()
	if mine.is_empty():      # 没有哪座城对面压着兵：不必再寻路、数余兵
		return ""
	var hops := _hops_from(here)      # 一次算好到各城的站数；城多了不能逐城再去寻路
	var inb := {}      # 各城已在路上的兵
	for o in gens:
		if o != g and gens[o].has("convoy"):
			var t := str(gens[o].convoy.to)
			inb[t] = int(inb.get(t, 0)) + maxi(int(gens[o].convoy.men), int(gens[o].convoy.get("plan", 0)))
	var srcs := 0      # 走得到、抽得出兵的城有几座；只有一座时它自己不能当去处
	var only := ""
	if need_src:
		for c in faction_cities("player"):
			if hops.has(c) and convoy_spare(c, "") >= CONVOY_MIN:
				srcs += 1
				only = c
		if srcs == 0:
			return ""
	var best := ""
	var bn := 0
	var be := 0
	for c in mine:
		if not hops.has(c) or (need_src and srcs == 1 and only == c):
			continue
		var cap := int(cities[c].cap)
		var have := int(cities[c].troops) + int(inb.get(c, 0))
		var foe := convoy_foe(c)
		var n := 0
		if have < foe:      # 吃亏的城排在只是接着屯兵的前线城前头
			n = maxi(0, mini(foe * 6 / 5, cap * 3) - have)
			if n >= CONVOY_MIN:
				n += 1000000
		elif convoy_front(c):
			n = maxi(0, cap * 2 - have)
		if n < CONVOY_MIN:
			continue
		var e := int(hops[c])
		if best == "" or n > bn or (n == bn and e < be):
			best = c
			bn = n
			be = e
	return best


func act_convoy(g: String) -> String:
	if not is_lord() or not gens.has(g) or gens[g].f != "player" or str(gens[g].get("held", "")) != "":
		return Lang.t("此人不在你麾下。")
	if is_gov_gen(g):
		return Lang.t("%s身为太守，须先免职才能调动。") % g
	if not legion_of(g).is_empty():
		return Lang.t("%s已在%s中。") % [g, legion_name(legion_of(g))]
	_convoy_end(g)
	gens[g]["summon"] = false
	gens[g].erase("post")
	gens[g].erase("hold")
	gens[g].erase("follow")
	gens[g]["convoy"] = {"to": "", "men": 0, "vet": 0.0, "from": "", "total": 0, "idle": false}
	add_log(Lang.t("【调兵】你令%s调兵：哪座边城兵力吃亏，就把内地的余兵送去哪里。") % g)
	_convoy_plan(g)
	changed.emit()
	return ""


func act_convoy_stop(g: String) -> String:
	if not gens.has(g) or not gens[g].has("convoy"):
		return ""
	_convoy_end(g)
	add_log(Lang.t("【调兵】你令%s停止调兵。") % g)
	changed.emit()
	return ""


# 卸下调兵的差事：手上带着的兵就地并入所在的城
func _convoy_end(g: String) -> void:
	if not gens.has(g):
		return
	_road_stop(g)
	_taxman_pay(g)      # 代收村税的差事也一并卸下：身上的税钱先交了
	gens[g].erase("tax")
	if not gens[g].has("convoy"):
		return
	var cv: Dictionary = gens[g].convoy
	var here := str(gens[g].city)
	if int(cv.men) > 0 and cities.has(here) and str(cities[here].f) == "player":
		_merge_troops(here, int(cv.men), float(cv.vet))
	gens[g].erase("convoy")


func convoy_text(g: String) -> String:
	var cv: Dictionary = gens[g].convoy
	if int(cv.men) > 0:
		return Lang.t("调兵：正带 %d 人自%s往%s（刚过%s），累计已送 %d") % [int(cv.men), str(cv.from), str(cv.to), gens[g].city, int(cv.total)]
	if cv.get("idle", false) or str(cv.to) == "":
		return Lang.t("调兵：眼下前线各城都屯够了，或内地无余兵可调，在%s待命；累计已送 %d") % [gens[g].city, int(cv.total)]
	return Lang.t("调兵往%s：正去内地收拢余兵（刚过%s），累计已送 %d") % [str(cv.to), gens[g].city, int(cv.total)]


func _convoy_deliver(g: String) -> void:
	var cv: Dictionary = gens[g].convoy
	_merge_troops(str(cv.to), int(cv.men), float(cv.vet))
	cv.total = int(cv.total) + int(cv.men)
	add_log(Lang.t("【调兵】%s自%s带兵 %d 抵%s，%s现有守军 %d。") % [g, str(cv.from), int(cv.men), str(cv.to), str(cv.to), int(cities[cv.to].troops)])
	cv.men = 0


# 下一步去哪：手上有兵就送去目的地；没兵就挑一座最缺兵的边城，去最近的有余兵的城收；都没有就原地待命
func _convoy_plan(g: String) -> void:
	var cv: Dictionary = gens[g].convoy
	var here := str(gens[g].city)
	var dest := str(cv.to)
	var ok := dest != "" and cities.has(dest) and str(cities[dest].f) == "player"
	if int(cv.men) > 0:
		if ok and here == dest:
			_convoy_deliver(g)
		elif not ok or _step_toward(here, dest) == "":      # 原定的城丢了、路断了：带着兵改送别处，没处送就放下
			var alt := _convoy_dest(g, false)
			if alt != "" and alt != here and _step_toward(here, alt) != "":
				add_log(Lang.t("【调兵】%s去不成了，%s带着 %d 人改送%s。") % [dest, g, int(cv.men), alt])
				cv.to = alt
				dest = alt
			else:
				_merge_troops(here, int(cv.men), float(cv.vet))
				add_log(Lang.t("【调兵】去%s的路断了，%s把兵留在了%s。") % [dest, g, here])
				cv.men = 0
	var target := dest
	if int(cv.men) == 0:
		dest = _convoy_dest(g, true)
		cv.to = dest
		target = _convoy_source(here, dest) if dest != "" else ""
		cv["plan"] = mini(convoy_spare(target, dest), convoy_need(dest, g)) if target != "" and target != here else 0
		if target == here:
			var n := mini(convoy_spare(here, dest), convoy_need(dest, g))
			cities[here].troops = int(cities[here].troops) - n
			cv.men = n
			cv.vet = vet(here)
			cv.from = here
			target = dest
	cv.idle = target == ""
	if target == "" or not _road_start(g, target, "convoy"):
		cv.idle = true
		_road_stop(g)


# ───── 代收村税：指定一员将领带着部曲在地图上一个村一个村地跑，收上来的八成归你，两成归他 ─────

const TAXMAN_CUT := 0.2      # 将领自留的份

func act_taxman(g: String) -> String:
	if not gens.has(g) or gens[g].f != "player" or str(gens[g].get("held", "")) != "":
		return Lang.t("此人不在你麾下。")
	if is_gov_gen(g):
		return Lang.t("%s身为太守，须先免职才能调动。") % g
	if not legion_of(g).is_empty():
		return Lang.t("%s已在%s中。") % [g, legion_name(legion_of(g))]
	var here := str(gens[g].city)
	if not cities.has(here) or str(cities[here].f) != "player":
		return Lang.t("%s不在你手中。") % here
	_convoy_end(g)
	gens[g]["summon"] = false
	gens[g].erase("post")
	gens[g].erase("hold")
	gens[g].erase("follow")
	gens[g]["tax"] = {"total": 0, "kept": 0, "bag": 0, "n": 0}
	add_log(Lang.t("【代征】你令%s代收村税：收上来的八成上缴，两成归他。") % g)
	_taxman_start(g)
	changed.emit()
	return ""


func act_taxman_stop(g: String) -> String:
	if not gens.has(g) or not gens[g].has("tax"):
		return ""
	_convoy_end(g)
	add_log(Lang.t("【代征】你令%s不必再收税。") % g)
	changed.emit()
	return ""


func taxman_text(g: String) -> String:
	var tx: Dictionary = gens[g].tax
	var p = road_party(g)
	var tail: String = Lang.t("累计上缴 %d 金，自留 %d 金") % [int(tx.total), int(tx.kept)]
	if p == null:
		return Lang.t("代收村税（八二分成）：眼下没有攒够一个月的村税，在%s待命；%s") % [gens[g].city, tail]
	if str(p.get("vill", "")) == "":
		return Lang.t("代收村税（八二分成）：这一趟收完了，正带着 %d 金回%s；%s") % [int(tx.bag), str(p.home), tail]
	return Lang.t("代收村税（八二分成）：正去%s收税，身上带着 %d 金；%s") % [str(p.vill), int(tx.bag), tail]


# 把身上带着的税钱交上来：八成归你，两成归他
func _taxman_pay(g: String) -> void:
	if not gens[g].has("tax"):
		return
	var tx: Dictionary = gens[g].tax
	var sum := int(tx.bag)
	if sum <= 0:
		return
	var cut := int(sum * TAXMAN_CUT)
	tx.bag = 0
	tx.total = int(tx.total) + sum - cut
	tx.kept = int(tx.kept) + cut
	player.gold = int(player.gold) + sum - cut
	book("taxman", sum - cut)
	if cut >= 10:      # 有油水可捞，人也安心些
		gens[g]["loy"] = mini(100, int(gens[g].get("loy", 50)) + 1)
	add_log(Lang.t("【代征】%s跑了 %d 个村，收税 %d 金：上缴 %d 金，自留 %d 金。") % [g, int(tx.n), sum, sum - cut, cut])
	tx.n = 0


# 下一个去哪个村：归你收、攒够一个月、别的收税将领没盯上的里头，离得最近的
func _taxman_pick(g: String, from: Vector2) -> String:
	var busy := {}
	for p in World.parties:
		if p.kind == "convoy" and str(p.get("tag", "")) == "tax" and str(p.gens[0]) != g:
			busy[str(p.get("vill", ""))] = true
	var best := ""
	var bd := 0.0
	for v in villages:
		if busy.has(v) or not can_levy(v) or tax_due(v) < tax_month(v):
			continue
		var d := from.distance_to(Vector2(float(villages[v].lon), float(villages[v].lat)))
		if best == "" or d < bd:
			best = v
			bd = d
	return best


# 出城上路；没有村子可收就留在城里
func _taxman_start(g: String) -> bool:
	var here := str(gens[g].city)
	var v := _taxman_pick(g, World.city_pos(here))
	if v == "":
		return false
	var p = road_party(g)
	if p == null:
		p = World.add("convoy", "player", "", World.city_pos(here), 0, {"home": here, "gens": [g], "mounted": int(gens[g].war) >= 80})
	p["to"] = here
	p["hop"] = here
	p["tag"] = "tax"
	p["vill"] = v
	p["stay"] = 0.0
	gens[g]["road"] = true
	_road_sync(p)
	return true


# 地图上走一步：往村子去；到了住下，一天收一天的；收完换下一个村，都收完了带钱回城
func taxman_run(p: Dictionary, st: float) -> void:
	var g := str(p.gens[0])
	if not gens.has(g) or not gens[g].has("tax"):
		World.remove(p)
		return
	var tx: Dictionary = gens[g].tax
	var v := str(p.get("vill", ""))
	if v == "":
		var home := str(p.home)
		if not cities.has(home) or str(cities[home].f) != "player":
			home = capital_of("player")
			p.home = home
		if home == "" or (World._toward(p, World.city_pos(home), 1.0, st, false) and World.pos_of(p).distance_to(World.city_pos(home)) < 0.12):
			if home != "":
				gens[g].city = home
			_taxman_pay(g)
			_road_stop(g)
			changed.emit()
		return
	if not can_levy(v) or (tax_due(v) <= 0 and float(p.stay) <= 0.0):
		p.vill = _taxman_pick(g, World.pos_of(p))
		p.stay = 0.0
		return
	var at := Vector2(float(villages[v].lon), float(villages[v].lat))
	if World.pos_of(p).distance_to(at) > 0.06:
		World._toward(p, at, 1.0, st, false)
		return
	p.home = str(villages[v].city)
	gens[g].city = p.home
	p.stay = float(p.stay) + st
	while float(p.stay) >= 1.0 and tax_due(v) > 0:
		var one := mini(tax_due(v), tax_rate(v))
		villages[v]["due"] = tax_due(v) - one
		tx.bag = int(tx.bag) + one
		p.stay = float(p.stay) - 1.0
	if tax_due(v) <= 0:
		tx.n = int(tx.n) + 1
		p.vill = _taxman_pick(g, at)
		p.stay = 0.0
		changed.emit()


# ───── 路上的队伍：调兵、赴任的将领带着兵在地图上一城一城地走，看得见，也会被截 ─────

func road_party(g: String):
	for p in World.parties:
		if p.kind == "convoy" and not p.gens.is_empty() and str(p.gens[0]) == g:
			return p
	return null


# 带在路上的兵（不算将领自己的部曲）
func road_load(p: Dictionary) -> int:
	var g := str(p.gens[0])
	return int(gens[g].convoy.men) if gens.has(g) and gens[g].has("convoy") else 0


func _road_sync(p: Dictionary) -> void:
	var g := str(p.gens[0])
	var n := road_load(p)
	p.men = gen_men(g) + n
	p.vet = (float(gens[g].convoy.vet) * n + 1.0 * gen_men(g)) / float(maxi(1, int(p.men))) if n > 0 else 1.0


# 从将领所在的城出发，沿己方城池去 to；已经在路上就改个去向
func _road_start(g: String, to: String, tag: String) -> bool:
	var here := str(gens[g].city)
	var hop := _step_toward(here, to)
	if hop == "":
		return false
	var p = road_party(g)
	if p == null:
		p = World.add("convoy", "player", "", World.city_pos(here), 0, {"home": here, "gens": [g], "mounted": int(gens[g].war) >= 80})
	p["to"] = to
	p["hop"] = hop
	p["tag"] = tag
	gens[g]["road"] = true
	_road_sync(p)
	return true


func _road_stop(g: String) -> void:
	var p = road_party(g)
	if p != null:
		World.remove(p)
	gens[g].erase("road")


# 走到了下一座城
func road_reached(p: Dictionary) -> void:
	var g := str(p.gens[0])
	var c := str(p.hop)
	p.home = c
	gens[g].city = c
	if c != str(p.to):
		var nx := _step_toward(c, str(p.to))
		if nx == "":
			road_blocked(p)
		else:
			p.hop = nx
		return
	if gens[g].has("convoy"):
		_convoy_plan(g)
		if road_party(g) != null:
			_road_sync(road_party(g))
	elif gens[g].has("post"):
		_post_arrive(g)
	else:
		_road_stop(g)
	changed.emit()


# 前头那座城丢了，或路断了：退回刚离开的城；连那座也丢了，带的兵就散了
func road_blocked(p: Dictionary) -> void:
	var g := str(p.gens[0])
	var home := str(p.home)
	var n := road_load(p)
	if cities.has(home) and str(cities[home].f) == "player":
		gens[g].city = home
		if n > 0:
			_merge_troops(home, n, float(gens[g].convoy.vet))
			gens[g].convoy.men = 0
			add_log(Lang.t("【调兵】前路被断，%s带兵退回%s。") % [g, home])
		_road_stop(g)      # 差事还在：下个月看情形再走
	else:
		gens[g].city = capital_of("player")
		if n > 0:
			gens[g].convoy.men = 0
			notices.append(Lang.t("【败报】\n\n%s带的 %d 人前后两座城都丢了，进退无路，兵都散了。%s只身逃回%s。") % [g, n, g, str(gens[g].city)])
		gens[g].erase("post")
		_convoy_end(g)
	changed.emit()


# 路上撞见了敌军或山贼：按兵力、统率了结。赢了接着走；输了带的兵散尽，将领退回刚离开的城
func road_clash(p: Dictionary, o: Dictionary) -> void:
	var g := str(p.gens[0])
	var who: String = World.label(o)
	var load := road_load(p)
	var ret := gen_men(g)
	var mine: float = World.strength(p) * (1.0 + int(gens[g].lead) / 150.0) * rng.randf_range(0.8, 1.2)
	var theirs: float = World.strength(o) * (1.0 + (best_lead(o.gens) / 150.0 if not o.get("gens", []).is_empty() else 0.0)) * rng.randf_range(0.8, 1.2)
	var what := Lang.t("调兵队") if gens[g].has("convoy") else (Lang.t("收税队") if gens[g].has("tax") else Lang.t("一行"))
	if mine >= theirs:
		var loss := mini(int(int(o.men) * 0.3), load + ret - 1)
		var l1 := int(loss * load / float(maxi(1, load + ret)))
		if load > 0:
			gens[g].convoy.men = load - l1
		gens[g]["men"] = maxi(0, ret - (loss - l1))
		if o.kind == "army":
			o.men = int(o.men) - int(int(p.men) * 0.4)
			o.b.att_troops = int(o.men)
			o.cool = 3.0
			if int(o.men) < 20:
				World.remove(o)
		else:
			World.remove(o)
		_road_sync(p)
		add_log(Lang.t("【截击】%s的%s在%s附近遇上%s（%d 人），击退来敌，折了 %d 人。") % [g, what, str(p.home), who, int(o.men), loss])
	else:
		var hit := int(int(p.men) * 0.25)
		o.men = maxi(3, int(o.men) - hit)
		if o.kind == "army":
			o.b.att_troops = int(o.men)
		o.cool = 3.0
		gens[g]["men"] = ret / 2
		gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - 2)
		var home := str(p.home)
		gens[g].city = home if cities.has(home) and str(cities[home].f) == "player" else capital_of("player")
		if load > 0:      # 带的兵折一半，剩下的跟着退进城
			_merge_troops(str(gens[g].city), load / 2, float(gens[g].convoy.vet))
			gens[g].convoy.men = 0
		_road_stop(g)
		if gens[g].has("tax"):
			var bag := int(gens[g].tax.bag)
			gens[g].tax.bag = 0
			gens[g].tax.n = 0
			notices.append(Lang.t("【败报】\n\n%s的收税队在%s附近被%s（%d 人）截住，寡不敌众。\n收上来的 %d 金全被抢走，部曲折了一半，%s退回%s。") % [g, home, who, int(o.men), bag, g, str(gens[g].city)])
		else:
			notices.append(Lang.t("【败报】\n\n%s的%s在%s附近被%s（%d 人）截住，寡不敌众。\n带的 %d 人折了一半，部曲也折了一半，余部随%s退回%s。") % [g, what, home, who, int(o.men), load, g, str(gens[g].city)])
	changed.emit()


# 你亲自出征时谁跟着去：本城的太守留守，其余将领按忠诚决定；邻城的忠心之将也可能赶来
# 返回 [随征, 推托不去]
func _campaign_gens(c: String) -> Array:
	var joined: Array = []
	var declined: Array = []
	for g in city_gens(c):
		if is_gov_gen(g) or is_posted(g):
			continue
		var loy := int(gens[g].get("loy", 50))
		var p := 1.0 if loy >= 60 else (0.75 if loy >= 40 else 0.3)
		if rng.randf() < p:
			joined.append(g)
		else:
			declined.append(g)
	for n in adj[c]:
		if cities[n].f != "player":
			continue
		for g in city_gens(n):
			if not is_gov_gen(g) and not is_posted(g) and int(gens[g].get("loy", 50)) >= 60 and rng.randf() < 0.5:
				gens[g].city = c
				joined.append(g)
	joined.sort_custom(func(a, b): return int(gens[a].war) + int(gens[a].lead) > int(gens[b].war) + int(gens[b].lead))
	return [joined.slice(0, 4), declined]


# 每月：收税；忠诚朝底线滑落；离心者出走
func _court_month() -> void:
	player.gold = int(player.gold) + income()
	var ctax := 0
	for c in faction_cities("player"):
		ctax += city_tax(c)
	book("tax", ctax)
	book("vrent", income() - ctax)
	var landed := {}      # 有食邑的人：一次数完，不必每人把所有村子翻一遍
	for v in villages:
		landed[village_owner(v)] = true
	for g in my_gens():
		var loy := int(gens[g].get("loy", 50))
		var fl := _loyalty_base(g) + (8 if landed.has(g) else 0)
		if loy > fl:
			loy -= 1
		elif loy < fl:
			loy += 1
		gens[g]["loy"] = loy
		if loy < 25 and rng.randf() < 0.12:
			# 出走：投奔邻近的别家，没有就流落在野
			var dest := ""
			for n in adj[gens[g].city]:
				if cities[n].f != "player":
					dest = n
					break
			if dest != "":
				_join(g, str(cities[dest].f), dest)
				add_log(Lang.t("%s 弃你而去，投了%s。") % [g, fname(cities[dest].f)])
				notices.append(Lang.t("【将领出走】\n\n%s 对你心怀不满，连夜出奔，投了%s。\n（忠诚过低。可在“将领与俘虏”中赏赐。）") % [g, fname(cities[dest].f)])
			else:
				gens[g]["from"] = ""
				var to3 := _settle(g, "player")
				add_log(Lang.t("%s 挂印而去，投了%s。") % [g, fname(to3)])
				notices.append(Lang.t("【将领出走】\n\n%s 对你心怀不满，挂印而去，投了%s。") % [g, fname(to3)])


# 胜败牵动军心
func _morale(won: bool) -> void:
	for g in my_gens():
		gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)) + (3 if won else -2), 0, 100)


# 每年正月：到了登场年份的人物出仕
func _arrivals() -> void:
	for g in gens.keys():
		if is_free_agent(g) and cities.has(gens[g].city):
			var owner := str(cities[gens[g].city].f)
			if owner != "player" and rng.randf() < 0.4:
				_join(g, owner)
				add_log(Lang.t("在野的%s出仕%s。") % [g, fname(owner)])
	for a in era.get("later", []):
		if int(a[0]) != year or gens.has(a[1]):
			continue
		var f := str(a[2])
		var c := str(a[3])
		if f == "" or not factions.has(f) or faction_cities(f).is_empty():
			# 原定的主家不在了：投奔家乡所在城的主人，再不然去最大的一家
			f = ""
			if cities.has(c):
				f = str(cities[c].f)
			else:
				for ff in factions:
					if f == "" or faction_cities(ff).size() > faction_cities(f).size():
						f = ff
		if f == "" or not factions.has(f):
			continue
		if not cities.has(c) or cities[c].f != f:
			c = capital_of(f)
		if c == "":
			continue
		gens[a[1]] = {"f": f, "city": c, "war": int(a[4]), "lead": int(a[5])}
		add_log(Lang.t("%s 出仕%s，现于%s。") % [a[1], fname(f), c])
		if player.started and player.f == f:
			notices.append(Lang.t("【人才来投】\n\n%s 前来投效我军，现于%s。\n武力 %d　统率 %d") % [a[1], c, int(a[4]), int(a[5])])


func check_rank() -> void:
	if is_lord() or is_gov():
		return
	while int(player.rank) < DB.RANKS.size() - 1 and int(player.merit) >= int(DB.RANKS[int(player.rank) + 1][1]):
		player.rank = int(player.rank) + 1
		var rk: Array = DB.RANKS[int(player.rank)]
		add_log(Lang.t("%s 晋升为%s。") % [player.name, rk[0]])
		var extra := ""
		bond_add(my_lord(), 3)
		if player.f != "":
			var got := grant_squad(10 + int(player.rank) * 4 + maxi(0, bond(my_lord()) / 10))
			if got > 0:
				extra = Lang.t("\n主公拨给你新兵 %d 名。") % got
		if player.f != "" and bond(my_lord()) >= 0:
			var fv := _grant_fief()
			if fv != "":
				extra += Lang.t("\n主公把【%s】封给了你：每月租税 %d 金。") % [fv, fief_rent(fv)]
		if int(player.rank) == DB.LEAD_RANK:
			extra += Lang.t("\n从此可自行领兵出征，不必再看上官脸色。")
		elif int(player.rank) == DB.RANKS.size() - 1:
			extra += Lang.t("\n亲自领兵攻下一城，即可受封太守。")
		notices.append(Lang.t("积功晋升：【%s】\n\n可带亲兵 %d 人。%s") % [rk[0], squad_cap(), extra])


func check_victory() -> void:
	if not is_lord():
		return
	var n := faction_cities("player").size()
	if n >= cities.size() and not player.unified:
		player.unified = true
		notices.append(Lang.t("天下一统！\n\n%s%d月，%s 自一介士卒起于行伍，终扫平群雄，四海归一。") % [year_text(), month, player.name])
	elif n >= 10 and not player.hegemon:
		player.hegemon = true
		notices.append(Lang.t("坐拥十城——你已是威震天下的【一方霸主】！\n\n可以继续征战，直至一统天下。"))


# ───────────── 遣将出征 ─────────────

# 胜算（攻守战力之比）
func odds(c: String, target: String, leaders: Array) -> float:
	var pa := int(cities[c].troops) * 0.65 * (1.0 + best_lead(leaders) / 150.0) * (1.0 + 0.07 * vet(c))
	var pd := maxf(float(cities[target].troops), 6.0) * (1.0 + best_lead(city_gens(target)) / 150.0) * (1.0 + 0.07 * vet(target)) * 1.15
	if is_capital(target):
		pd *= 1.1
	return pa / pd


func odds_text(x: float) -> String:
	if x >= 1.5:
		return Lang.t("胜算很大")
	if x >= 1.15:
		return Lang.t("胜算较大")
	if x >= 0.9:
		return Lang.t("五五开")
	if x >= 0.65:
		return Lang.t("胜算较小")
	return Lang.t("凶多吉少")


# 本城可以派出去的将领（统率高的在前；太守也能带兵，打完回任）
func dispatch_gens(c: String) -> Array:
	var out: Array = []
	for g in city_gens(c):
		if gens[g].f == "player" and int(gens[g].get("loy", 50)) >= 40:
			out.append(g)
	out.sort_custom(func(a, b): return int(gens[a].lead) > int(gens[b].lead))
	out = out.slice(0, 3)
	out.sort_custom(func(a, b): return is_gov_gen(a) and not is_gov_gen(b))      # 太守排前，进驻新城的是别人
	return out


# 一支不由你亲率的军队出征：在大地图上行军，到了按数值结算，回报战果
func _send_army(c: String, target: String, leaders: Array, own_idea: bool) -> void:
	_rel_add(str(cities[target].f), -30)
	launch_army(c, target, leaders, "gov" if own_idea else "dispatch")


func _dispatch_report(b: Dictionary, r: Dictionary, own_idea: bool) -> void:
	var won: bool = int(r.winner) == 0
	var leaders: Array = b.att_gens
	var chief: String = leaders[0] if not leaders.is_empty() else Lang.t("无名之将")
	var dn := fname(str(b.def_f))
	for g in leaders:
		if gens.has(g) and gens[g].f == "player":
			gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)) + (3 if won else -1), 0, 100)
	var how := Lang.t("见有机可乘，自行") if own_idea else Lang.t("奉命")
	var txt := ""
	if won:
		txt = Lang.t("【捷报】\n\n%s %s率兵 %d 自%s出征，攻克%s的【%s】！\n入城之兵 %d。") % [chief, how, int(b.att_troops), b.from, dn, b.to, int(cities[b.to].troops)]
		if not last_captured.is_empty():
			txt += Lang.t("\n俘获：%s（到“将领与俘虏”中发落）") % "、".join(last_captured)
		# 太守自己打下来的城：他移镇新的前线，旧城交给留守的人
		if own_idea and gens.has(chief) and is_gov_gen(chief) and cities.has(str(b.to)) and str(cities[str(b.to)].f) == "player":
			var old := str(gens[chief].gov)
			gens[chief]["gov"] = str(b.to)
			gens[chief].city = str(b.to)
			var heir := ""
			for g2 in city_gens(old):
				if g2 != chief and not is_gov_gen(g2) and int(gens[g2].get("loy", 50)) >= 40 and (heir == "" or int(gens[g2].lead) > int(gens[heir].lead)):
					heir = g2
			if heir != "":
				gens[heir]["gov"] = old
				txt += Lang.t("\n\n%s移镇【%s】，继续经营前线；%s由%s留守，接任太守。") % [chief, str(b.to), old, heir]
			else:
				txt += Lang.t("\n\n%s移镇【%s】，继续经营前线；%s眼下没有太守，可另行任命。") % [chief, str(b.to), old]
			add_log(Lang.t("%s移镇%s。") % [chief, str(b.to)])
	else:
		txt = Lang.t("【败报】\n\n%s %s率兵 %d 自%s进攻%s的【%s】，不克而还。\n残兵 %d 退回%s。") % [chief, how, int(b.att_troops), b.from, dn, b.to, int(r.att_left), b.from]
	notices.append(txt)


func act_dispatch(target: String) -> String:
	var c: String = player.city
	if not is_lord() or cities[c].f != "player":
		return Lang.t("只有君主可在自己的城池遣将出征。")
	if not adj[c].has(target) or cities[target].f == "player":
		return Lang.t("只能进攻相邻的敌城。")
	if allied(str(cities[target].f)):
		return Lang.t("%s是盟友的城池。要打，须先在“外交”中毁约。") % target
	if int(int(cities[c].troops) * 0.65) < 40:
		return Lang.t("%s兵力不足，无力出征。") % c
	var ld := dispatch_gens(c)
	if ld.is_empty():
		return Lang.t("%s城中没有肯领命的将领。\n（忠诚 40 以上的将领才会替你带兵；可把人召到身边。）") % c
	if factions.has(str(cities[target].f)) and not at_war("player", str(cities[target].f)):
		return Lang.t("你并未与%s开战。先到“外交”里宣战。") % fname(str(cities[target].f))
	add_log(Lang.t("你命%s自%s出兵，进攻%s。") % [ld[0], c, target])
	_send_army(c, target, ld, false)
	notices.append(Lang.t("%s领命，率军自%s开拔，进攻【%s】。\n\n大军行至城下方才开战，胜负自有战报。") % [ld[0], c, target])
	changed.emit()
	return ""


func act_stance(g: String) -> String:
	if not is_gov_gen(g) or gens[g].f != "player":
		return Lang.t("此人并非太守。")
	gens[g]["agg"] = not gens[g].get("agg", false)
	changed.emit()
	return ""


# 每月：奉命“伺机进取”的太守，看准了就自己出兵
func _gov_campaigns() -> void:
	for g in my_gens():
		if not is_gov_gen(g) or not gens[g].get("agg", false):
			continue
		var c: String = gens[g].gov
		if not cities.has(c) or cities[c].f != "player" or gens[g].city != c or int(cities[c].troops) < 80:
			continue
		if int(gens[g].get("loy", 50)) < 40 or rng.randf() > 0.5:
			continue
		var ld: Array = [g]
		for o in dispatch_gens(c):
			if o != g and ld.size() < 3:
				ld.append(o)
		var need := 1.0 if ["proud", "ambitious"].has(trait_of(g)) else 1.2      # 心高气傲的更敢赌
		var best := ""
		for n in adj[c]:
			var f := str(cities[n].f)
			if f == "player" or allied(f) or (factions.has(f) and not at_war("player", f)):
				continue
			var x := odds(c, n, ld)
			if x > need:
				need = x
				best = n
		if best != "":
			add_log(Lang.t("%s太守%s自行出兵，进攻%s。") % [c, g, best])
			_send_army(c, best, ld, true)


# ───────────── 外交 ─────────────

const PACT_MONTHS := 24


func dip(f: String) -> Dictionary:
	if not player.has("diplo"):
		player["diplo"] = {}
	if not player.diplo.has(f):
		player.diplo[f] = {"rel": 0, "pact": 0, "cool": 0}
	return player.diplo[f]


func allied(f: String) -> bool:
	if player.f != "player" or f == "player" or not factions.has(f):
		return false
	if bound("player", f):
		return true      # 宗主与附属国：互不攻伐、互相救援，与盟友同
	return player.get("diplo", {}).has(f) and int(player.diplo[f].pact) > 0


# 你个人与一家势力的关系：做君主时是邦交，在野、在人麾下时是你自己结下的恩怨
func _rel_add(f: String, d: int) -> void:
	if f == "" or f == "player" or f == str(player.f) or not factions.has(f):
		return
	var was := int(dip(f).rel)
	dip(f).rel = clampi(was + d, -100, 100)
	var now := int(dip(f).rel)
	if now != was and player.get("started", false):
		var note := ""
		if str(player.f) == "" and now <= GRUDGE and was > GRUDGE:
			note = Lang.t("——它开始通缉你了")
		add_log(Lang.t("与%s一家的关系 %s%d（现 %d·%s）%s") % [fname(f), "+" if now > was else "", now - was, now, rel_name(now), note])


func rel_name(v: int) -> String:
	if v >= 60:
		return Lang.t("亲厚")
	if v >= 25:
		return Lang.t("友善")
	if v > -25:
		return Lang.t("平淡")
	if v > -60:
		return Lang.t("交恶")
	return Lang.t("仇深")


func borders(a: String, b: String) -> bool:
	for e in edges:
		var x := str(cities[e[0]].f)
		var y := str(cities[e[1]].f)
		if (x == a and y == b) or (x == b and y == a):
			return true
	return false


# 别家势力，城多的在前
func other_factions() -> Array:
	var out: Array = []
	for f in factions:
		if f != "player" and not faction_cities(f).is_empty():
			out.append(f)
	out.sort_custom(func(a, b): return faction_cities(a).size() > faction_cities(b).size())
	return out


# 对方肯不肯结盟：看交情、看有没有共同的强邻、看除了你它还有没有别的出路
func ally_chance(f: String) -> float:
	var p := 0.3 + int(dip(f).rel) / 150.0
	var mine := faction_cities("player").size()
	var theirs := faction_cities(f).size()
	var other_nb := 0
	var threat := false
	for o in factions:
		if o == f or o == "player" or not borders(o, f):
			continue
		other_nb += 1
		if faction_cities(o).size() > theirs:
			threat = true
	if threat:
		p += 0.2
	if not borders(f, "player"):
		p += 0.1      # 远交近攻：不接壤的好谈
	elif other_nb == 0:
		p -= 0.3      # 它只能朝你扩张
	if theirs >= mine * 3:
		p -= 0.15     # 瞧不上你
	elif mine >= theirs * 2:
		p += 0.1      # 畏你兵威
	if allied(f):
		p += 0.25     # 续盟
	return clampf(p, 0.03, 0.92)


func act_envoy_gift(f: String) -> String:
	if not is_lord() or not factions.has(f):
		return Lang.t("无从遣使。")
	if int(player.gold) < 100:
		return Lang.t("军资不足（送礼需 100 金）。")
	player.gold = int(player.gold) - 100
	_rel_add(f, 15)
	if overlord(f) == "player":
		factions[f]["vloy"] = mini(100, vassal_loy(f) + 5)
	add_log(Lang.t("你遣使向%s送礼。") % fname(f))
	changed.emit()
	return ""


func act_ally(f: String) -> String:
	if not is_lord() or not factions.has(f):
		return Lang.t("无从遣使。")
	var d := dip(f)
	if int(d.cool) > 0:
		return Lang.t("%s刚回绝过你，%d 个月后再议。") % [fname(f), int(d.cool)]
	var renew := allied(f)
	if rng.randf() < ally_chance(f):
		make_peace("player", f, 1, true)
		d.pact = PACT_MONTHS
		d.rel = maxi(int(d.rel), 40)
		add_log(Lang.t("你与%s%s，为期两年。") % [fname(f), Lang.t("续盟") if renew else Lang.t("结盟")])
		changed.emit()
		return Lang.t("【盟约】\n\n%s答应与你%s，为期 %d 个月。\n\n盟约期内两家互不侵犯；\n敌军来犯你与盟友接壤的城池时，盟友可能发兵相助。") % [fname(f), Lang.t("续盟") if renew else Lang.t("结盟"), PACT_MONTHS]
	d.cool = 3
	d.rel = maxi(-100, int(d.rel) - 3)
	changed.emit()
	return Lang.t("%s婉拒了你的%s之请。\n\n（多送几次礼，或等它被强邻逼急了再谈。）") % [fname(f), Lang.t("续盟") if renew else Lang.t("结盟")]


# 背盟：天下人都看着
func act_break(f: String) -> String:
	if not allied(f):
		return Lang.t("两家并无盟约。")
	var d := dip(f)
	d.pact = 0
	d.rel = -60
	d.cool = 12
	for o in factions:
		if o != f:
			_rel_add(o, -15)
	for g in my_gens():
		gens[g]["loy"] = maxi(0, int(gens[g].get("loy", 50)) - (10 if trait_of(g) == "loyal" else 4))
	add_log(Lang.t("你撕毁了与%s的盟约。") % fname(f))
	changed.emit()
	return Lang.t("【背盟】\n\n你撕毁了与%s的盟约。\n\n各家对你的观感都差了一截，麾下将领也颇有微词（重义之人尤甚）。") % fname(f)


func _diplo_month() -> void:
	if not player.has("diplo"):
		player["diplo"] = {}
	for f in player.diplo.keys():
		if not factions.has(f):
			player.diplo.erase(f)
			continue
		var d: Dictionary = player.diplo[f]
		d.cool = maxi(0, int(d.cool) - 1)
		if int(d.pact) > 0:
			d.pact = int(d.pact) - 1
			if int(d.rel) < 70:
				d.rel = int(d.rel) + 1
			if int(d.pact) == 0:
				add_log(Lang.t("与%s的盟约期满。") % fname(f))
				notices.append(Lang.t("【盟约期满】\n\n你与%s的盟约到期了。\n从此两家各凭本事；想续，就到“外交”里再遣使。") % fname(f))
			elif int(d.pact) == 3:
				notices.append(Lang.t("与%s的盟约还剩 3 个月。可到“外交”里续盟。") % fname(f))
		elif int(d.rel) != 0:
			d.rel = int(d.rel) - signi(int(d.rel))


# 敌军来犯：接壤的盟友可能发兵相助
func _ally_aid(b: Dictionary) -> void:
	for n in adj[b.to]:
		var f := str(cities[n].f)
		if not allied(f) or f == str(b.att_f) or int(cities[n].troops) < 60:
			continue
		if rng.randf() > 0.6 + int(dip(f).rel) / 250.0:
			continue
		var send := int(int(cities[n].troops) * 0.25)
		cities[n].troops = int(cities[n].troops) - send
		b.def_troops = int(b.def_troops) + send
		b["aid"] = Lang.t("盟友%s自%s发兵 %d 来援！") % [fname(f), n, send]
		add_log(Lang.t("%s军自%s发兵 %d，助守%s。") % [fname(f), n, send, b.to])
		return


# ───────────── 月末结算与 AI ─────────────

func plan_attack(f: String) -> Array:
	var best: Array = []
	var best_score := 0.85
	for c in faction_cities(f):
		var pl := plan_from(f, c)
		if not pl.is_empty() and float(pl[1]) > best_score:
			best_score = float(pl[1])
			best = [c, pl[0]]
	return best


# 从 c 城出兵打哪座邻城最有把握：[目标, 胜算]；没有可打的返回 []。
# extra：另外会来的援兵；share：府库的钱几路大军分着用；leaders：领兵的将（不给就看城里的）；skip：这些城别家军团已经在打
func plan_from(f: String, c: String, extra := 0, share := 1, leaders: Array = [], skip: Array = []) -> Array:
	var t := int(cities[c].troops)
	if t < 100 or c == player.gov:
		return []
	var force := t * 0.65 + extra
	if f != "player":      # 算上府库能临阵募来的兵
		force += minf(force, treasury(f) * 0.5 / RECRUIT_COST / maxi(1, share))
	var pa := force * (1.0 + best_lead(city_gens(c) if leaders.is_empty() else leaders) / 150.0)
	var best: Array = []
	for n in adj[c]:
		if cities[n].f == f or (cities[n].f == "player" and allied(f)) or skip.has(n):
			continue
		if str(cities[n].f) != "" and factions.has(str(cities[n].f)) and not at_war(f, str(cities[n].f)):
			continue      # 没有宣战的不打
		var pd := maxf(float(cities[n].troops), 6.0) * (1.0 + best_lead(city_gens(n)) / 150.0) * 1.15
		var score := pa / pd
		if best.is_empty() or score > float(best[1]):
			best = [n, score]
	return best


# ───────────── 军团：几员将领合为一军，各守一条战线，自己找仗打 ─────────────

var legion_max := 8          # 一家至多同时有几个军团（大国才到得了这个数）

# 军团数上限：不到 3 城 1 个，不到 7 城 2 个，7 城 3 个，此后每多 10 城添 1 个，封顶 legion_max
func legion_cap(n_cities: int) -> int:
	if n_cities < 3:
		return 1
	if n_cities < 7:
		return 2
	return mini(legion_max, 3 + (n_cities - 7) / 10)

# 别国一个军团编多少员将：小国三员，每多五城添一员（你自己的军团不设上限）
var legion_grow := true      # 关掉就回到每团固定三员（推演对照用）
func legion_ai_size(f: String) -> int:
	return 3 + (faction_cities(f).size() / 5 if legion_grow else 0)


var ai_legions := true      # 关掉就回到每家每月至多一路出兵（推演对照用）
const LEGION_REST := 2      # 吃了败仗歇几个月

func legions(f: String) -> Array:
	return factions[f].get("legions", []) if factions.has(f) else []


func legion_of(g: String) -> Dictionary:
	if not gens.has(g):
		return {}
	for lg in legions(str(gens[g].f)):
		if lg.gens.has(g) and (str(gens[g].f) != "player" or str(gens[g].get("hold", "")) == str(lg.base)):      # 你另有差遣（召回、改派）就算离了军团
			return lg
	return {}


func legion_name(lg: Dictionary) -> String:
	return Lang.t("%s军团") % str(lg.leader)


# 这一家能编进军团的将领：不是君主、不是太守、没被俘、还没编入别的军团；能打的在前
func _legion_free(f: String) -> Array:
	var taken := {}
	for lg in legions(f):
		for g in lg.gens:
			taken[g] = true
	var out: Array = []
	for g in gens:
		if str(gens[g].f) == f and g != lord_of(f) and not is_gov_gen(g) and str(gens[g].get("held", "")) == "" and not taken.has(g) \
				and cities.has(str(gens[g].city)) and str(cities[gens[g].city].f) == f:
			out.append(g)
	out.sort_custom(func(a, b): return int(gens[a].war) + int(gens[a].lead) * 2 > int(gens[b].war) + int(gens[b].lead) * 2)
	return out


# 与交战之敌接壤的己方城（战线），兵多的在前
func war_fronts(f: String) -> Array:
	var out: Array = []
	for c in faction_cities(f):
		if c == player.gov:
			continue
		for n in adj[c]:
			var o := str(cities[n].f)
			if o != f and (o == "" or not factions.has(o) or at_war(f, o)) and not (o == "player" and allied(f)):
				out.append(c)
				break
	out.sort_custom(func(a, b): return int(cities[a].troops) > int(cities[b].troops))
	return out


func _legion_army(f: String, lg: Dictionary):
	for p in World.parties:
		if p.kind == "army" and str(p.f) == f and int(p.get("legion", -1)) == int(lg.id):
			return p
	return null


# 每月：整编军团（阵亡被俘的除名，没了主将就另推一人，无仗可打就解散），再让每个军团各自出兵
func _legion_month(f: String) -> void:
	if not factions[f].has("legions"):
		factions[f]["legions"] = []
	var ls: Array = factions[f].legions
	var warring := not wars_of(f).is_empty()
	for lg in ls.duplicate():
		lg.gens = lg.gens.filter(func(g): return gens.has(g) and str(gens[g].f) == f and str(gens[g].get("held", "")) == "" and not is_gov_gen(g) and g != lord_of(f))
		var marching: bool = _legion_army(f, lg) != null
		if lg.gens.is_empty() or (not warring and not marching):
			ls.erase(lg)
			continue
		if not lg.gens.has(lg.leader):
			lg.leader = lg.gens[0]
		lg.rest = maxi(0, int(lg.get("rest", 0)) - 1)
	if not warring:
		return
	var want := legion_cap(faction_cities(f).size())
	var fronts := war_fronts(f)
	var based := {}
	for lg in ls:
		based[str(lg.base)] = true
	# 新编：战线上还没有军团驻着的城，挑最能打的将去领一军
	for c in fronts:
		if ls.size() >= want:
			break
		if based.has(c):
			continue
		var free := _legion_free(f)
		if free.is_empty():
			break
		var mine: Array = free.slice(0, clampi(free.size() / (want - ls.size()), 1, legion_ai_size(f)))
		factions[f]["leg_n"] = int(factions[f].get("leg_n", 0)) + 1
		var lg := {"id": int(factions[f].leg_n), "leader": mine[0], "gens": mine, "base": c, "rest": 0}
		for g in mine:
			gens[g].city = c
		ls.append(lg)
		based[c] = true
		if _legion_news(f):
			add_log(Lang.t("【军团】%s以%s为帅，统%s，屯于%s。") % [fname(f), str(lg.leader), "、".join(mine.slice(1)) if mine.size() > 1 else Lang.t("本部兵马"), c])
	# 补员：闲着的将每月往人最少的军团里补一员，国越大军团越厚
	var spare := _legion_free(f)
	var thin: Array = ls.filter(func(x): return _legion_army(f, x) == null and x.gens.size() < legion_ai_size(f))
	thin.sort_custom(func(a, b): return a.gens.size() < b.gens.size())
	if legion_grow and not spare.is_empty() and not thin.is_empty():
		thin[0].gens.append(spare[0])
		gens[spare[0]].city = str(thin[0].base)
	# 出兵：各军团自己看自己那条战线
	var hit: Array = []      # 已有军团在打的城
	for p in World.parties:
		if p.kind == "army" and str(p.f) == f:
			hit.append(str(p.b.to))
	for lg in ls:
		if _legion_army(f, lg) != null or int(lg.rest) > 0:
			continue
		var base := str(lg.base)
		if not cities.has(base) or str(cities[base].f) != f or not fronts.has(base):
			# 驻地丢了，或这里已不是前线：移防到没有军团的战线上去
			var moved := false
			for c in fronts:
				if not based.has(c):
					based.erase(base)
					lg.base = c
					based[c] = true
					for g in lg.gens:
						gens[g].city = c
					moved = true
					break
			if not moved and (not cities.has(base) or str(cities[base].f) != f):
				lg.base = capital_of(f) if capital_of(f) != "" else faction_cities(f)[0]
			continue
		if rng.randf() > (0.5 if treasury(f) >= 60 else 0.15):
			continue
		# 邻近各城可抽调来会的兵
		var aid: Array = []
		var extra := 0
		for n in adj[base]:
			if str(cities[n].f) == f and int(cities[n].troops) >= 90 and not based.has(n) and n != player.gov and aid.size() < 2:
				aid.append(n)
				extra += int(int(cities[n].troops) * 0.35)
		var pl := plan_from(f, base, extra, ls.size(), lg.gens, hit)
		if pl.is_empty():
			pl = plan_from(f, base, extra, ls.size(), lg.gens)      # 只剩别的军团在打的城：合击
		if pl.is_empty() or float(pl[1]) <= 0.85:
			continue
		var cost := int(int(cities[base].troops) * 0.65 * MARCH_COST)
		if treasury(f) < cost:
			continue
		factions[f]["gold"] = treasury(f) - cost
		for n in aid:
			var take := int(int(cities[n].troops) * 0.35)
			var v := vet(n)
			cities[n].troops = int(cities[n].troops) - take
			_merge_troops(base, take, v)
		for g in lg.gens:
			gens[g].city = base
		var target := str(pl[0])
		var army: Dictionary = launch_army(base, target, lg.gens.duplicate())
		army["legion"] = int(lg.id)
		army["legion_name"] = legion_name(lg)
		army.b["legion"] = int(lg.id)
		hit.append(target)
		_army_levy(f, army, ls.size())
		if _legion_news(f) and not (is_lord() and str(cities[target].f) == "player"):
			add_log(Lang.t("【军团】%s%s %d 人自%s出兵，进攻%s。") % [fname(f), legion_name(lg), int(army.men), base, target])
		_army_sent(f, army, base)


# ───── 你的军团：诏令几员将领合为一军，从一座边城出发讨伐一家；军资自理，不够了向你伸手 ─────

func my_legions() -> Array:
	return legions("player") if is_lord() else []


func my_legion(id: int) -> Dictionary:
	for lg in my_legions():
		if int(lg.id) == id:
			return lg
	return {}


# c 城挨着哪几家正与你交战的势力
func legion_foes(c: String) -> Array:
	var out: Array = []
	if cities.has(c):
		for n in adj[c]:
			var o := str(cities[n].f)
			if o != "player" and factions.has(o) and at_war("player", o) and not out.has(o):
				out.append(o)
	return out


# 可作军团驻地的边城：挨着交战之敌（给了 foe 就只算挨着这一家的）
func legion_bases(foe := "") -> Array:
	var out: Array = []
	for c in faction_cities("player"):
		var fs := legion_foes(c)
		if (foe == "" and not fs.is_empty()) or fs.has(foe):
			out.append(c)
	return out


func _legion_station(g: String, c: String) -> void:
	gens[g]["gov"] = ""
	gens[g]["summon"] = false
	gens[g].erase("post")
	_convoy_end(g)
	gens[g].erase("follow")
	gens[g]["hold"] = c
	gens[g].city = c


func act_legion_form(g: String, base: String, foe: String) -> String:
	if not is_lord() or not gens.has(g) or gens[g].f != "player" or str(gens[g].get("held", "")) != "":
		return Lang.t("此人不在你麾下。")
	if is_gov_gen(g):
		return Lang.t("%s身为太守，守土有责；先免去太守之职再编军团。") % g
	if not legion_of(g).is_empty():
		return Lang.t("%s已在%s中。") % [g, legion_name(legion_of(g))]
	if my_legions().size() >= legion_cap(faction_cities("player").size()):
		return Lang.t("以你现在的疆土，至多节制 %d 个军团。") % legion_cap(faction_cities("player").size())
	if not cities.has(base) or cities[base].f != "player":
		return Lang.t("%s不在你手中。") % base
	if not legion_foes(base).has(foe):
		return Lang.t("%s并不与交战中的%s接壤。") % [base, fname(foe)]
	if not factions.player.has("legions"):
		factions.player["legions"] = []
	factions.player["leg_n"] = int(factions.player.get("leg_n", 0)) + 1
	var lg := {"id": int(factions.player.leg_n), "leader": g, "gens": [g], "base": base, "foe": foe, "gold": 0, "rest": 0, "asked": -99}
	factions.player.legions.append(lg)
	_legion_station(g, base)
	add_log(Lang.t("【军团】你诏令%s为帅，屯兵%s，讨伐%s。") % [g, base, fname(foe)])
	changed.emit()
	return ""


func act_legion_join(g: String, id: int) -> String:
	var lg := my_legion(id)
	if lg.is_empty() or not gens.has(g) or gens[g].f != "player" or str(gens[g].get("held", "")) != "":
		return Lang.t("此人不在你麾下。")
	if is_gov_gen(g):
		return Lang.t("%s身为太守，守土有责；先免去太守之职再编军团。") % g
	if not legion_of(g).is_empty():
		return Lang.t("%s已在%s中。") % [g, legion_name(legion_of(g))]
	lg.gens.append(g)
	_legion_station(g, str(lg.base))
	add_log(Lang.t("【军团】%s编入%s，赴%s听用。") % [g, legion_name(lg), str(lg.base)])
	changed.emit()
	return ""


func act_legion_fund(id: int, n: int) -> String:
	var lg := my_legion(id)
	if lg.is_empty():
		return ""
	if int(player.gold) < n:
		return Lang.t("府库不足 %d 金。") % n
	player.gold = int(player.gold) - n
	lg.gold = int(lg.gold) + n
	book("legion", -n)
	changed.emit()
	return ""


# foe 这一家有哪些城挨着你的地盘（军团够得着的）
func legion_aims(foe: String) -> Array:
	var out: Array = []
	for c in faction_cities(foe):
		for n in adj[c]:
			if str(cities[n].f) == "player":
				out.append(c)
				break
	return out


# 从 list 里挑一座离军团现驻地最近的城
func _legion_nearest(lg: Dictionary, list: Array) -> String:
	var base := str(lg.base)
	var best := ""
	var best_d := 9999
	for c in list:
		var d := post_eta(base, c) if cities.has(base) and cities[base].f == "player" else 0
		if d < 0:
			d = 99
		if d < best_d:
			best_d = d
			best = c
	return best


func _legion_drop_offer(lg: Dictionary) -> void:
	for o in offers().duplicate():
		if str(o.kind) == "legion" and int(o.id) == int(lg.id):
			offers().erase(o)
	lg["asked"] = -99
	lg["why"] = ""


# 改讨伐对象：换一家正与你交战的；驻地够不着就移到挨着它的边城去
func act_legion_foe(id: int, foe: String) -> String:
	var lg := my_legion(id)
	if lg.is_empty():
		return ""
	if _legion_army("player", lg) != null:
		return Lang.t("%s正在征途，回师之后才能改令。") % legion_name(lg)
	if not factions.has(foe) or not at_war("player", foe):
		return Lang.t("你与%s并未交战。") % fname(foe)
	if str(lg.foe) == foe:
		return Lang.t("%s本就在讨伐%s。") % [legion_name(lg), fname(foe)]
	if legion_bases(foe).is_empty():
		return Lang.t("你的地盘与%s并不接壤，军团无路进兵。") % fname(foe)
	lg.foe = foe
	lg.erase("aim")
	_legion_drop_offer(lg)
	var msg := Lang.t("【军团】你令%s改讨%s。") % [legion_name(lg), fname(foe)]
	if not legion_foes(str(lg.base)).has(foe):
		var nb := _legion_nearest(lg, legion_bases(foe))
		_legion_rebase(lg, nb)
		msg = Lang.t("【军团】你令%s改讨%s，移驻%s。") % [legion_name(lg), fname(foe), nb]
	add_log(msg)
	changed.emit()
	return ""


# 指定主攻的城（c 为空：撤销，由军团自行择敌）；驻地不挨着就移到挨着它的边城去
func act_legion_aim(id: int, c: String) -> String:
	var lg := my_legion(id)
	if lg.is_empty():
		return ""
	if _legion_army("player", lg) != null:
		return Lang.t("%s正在征途，回师之后才能改令。") % legion_name(lg)
	if c == "":
		lg.erase("aim")
		_legion_drop_offer(lg)
		add_log(Lang.t("【军团】你令%s自行择敌而攻。") % legion_name(lg))
		changed.emit()
		return ""
	if not cities.has(c) or str(cities[c].f) != str(lg.foe):
		return Lang.t("%s不是%s的城。") % [c, fname(str(lg.foe))]
	var near: Array = adj[c].filter(func(n): return str(cities[n].f) == "player")
	if near.is_empty():
		return Lang.t("%s不挨着你的地盘，军团够不着。") % c
	lg["aim"] = c
	_legion_drop_offer(lg)
	var msg := Lang.t("【军团】你令%s主攻%s。") % [legion_name(lg), c]
	if not near.has(str(lg.base)):
		var nb := _legion_nearest(lg, near)
		_legion_rebase(lg, nb)
		msg = Lang.t("【军团】你令%s主攻%s，移驻%s。") % [legion_name(lg), c, nb]
	add_log(msg)
	changed.emit()
	return ""


# 解散：军资缴回府库，将领留在驻地驻守
func act_legion_disband(id: int) -> String:
	var lg := my_legion(id)
	if lg.is_empty():
		return ""
	if _legion_army("player", lg) != null:
		return Lang.t("%s正在征途，回师之后才能解散。") % legion_name(lg)
	_legion_end(lg, Lang.t("【军团】你下诏解散%s，诸将留驻%s。") % [legion_name(lg), str(lg.base)])
	changed.emit()
	return ""


func _legion_end(lg: Dictionary, why: String) -> void:
	if int(lg.gold) > 0:
		player.gold = int(player.gold) + int(lg.gold)
		book("legion", int(lg.gold))
	factions.player.legions.erase(lg)
	add_log(why)


func legion_text(lg: Dictionary) -> String:
	var st := Lang.t("整军待发")
	var army = _legion_army("player", lg)
	if army != null:
		st = Lang.t("正率 %d 人进攻%s") % [int(army.men), str(army.b.to)]
	elif not at_war("player", str(lg.foe)):
		st = Lang.t("两家已罢兵，按兵不动")
	elif int(lg.get("rest", 0)) > 0:
		st = Lang.t("新败休整（还要 %d 个月）") % int(lg.rest)
	elif str(lg.get("why", "")) != "":
		st = str(lg.why)
	var foe_txt := fname(str(lg.foe))
	if str(lg.get("aim", "")) != "":
		foe_txt += Lang.t("（主攻%s）") % str(lg.aim)
	return Lang.t("【%s】讨伐%s　驻%s（守军 %d）
将领：%s
军资 %d 金　%s") % [legion_name(lg), foe_txt, str(lg.base),
		int(cities[lg.base].troops) if cities.has(str(lg.base)) else 0, "、".join(lg.gens), int(lg.gold), st]


func _legion_rebase(lg: Dictionary, c: String) -> void:
	lg.base = c
	for g in lg.gens:
		if gens.has(g) and gens[g].f == "player":
			_legion_station(g, c)


# 每月：各军团自己找仗打。军资够就开拔、募兵；不够就上书请款
func _my_legion_month() -> void:
	if not is_lord():
		return
	for lg in my_legions().duplicate():
		var army = _legion_army("player", lg)
		if army != null:
			continue
		var base := str(lg.base)
		lg.gens = lg.gens.filter(func(g): return gens.has(g) and gens[g].f == "player" and str(gens[g].get("held", "")) == "" and not is_gov_gen(g) and str(gens[g].get("hold", "")) == base)
		if lg.gens.is_empty():
			_legion_end(lg, Lang.t("【军团】%s已无将可领，就此解散。") % legion_name(lg))
			continue
		if not lg.gens.has(lg.leader):
			lg.leader = lg.gens[0]
		var foe := str(lg.foe)
		if not factions.has(foe) or faction_cities(foe).is_empty():
			_legion_end(lg, Lang.t("【军团】%s已亡，%s功成解散，诸将留驻%s。") % [fname(foe), legion_name(lg), base])
			continue
		lg["why"] = ""
		if not at_war("player", foe):
			continue
		lg.rest = maxi(0, int(lg.get("rest", 0)) - 1)
		if int(lg.rest) > 0:
			continue
		# 你指定的主攻之城：易手了就作罢；驻地不挨着它就先移过去
		var aim := str(lg.get("aim", ""))
		if aim != "" and (not cities.has(aim) or str(cities[aim].f) != foe):
			add_log(Lang.t("【军团】%s已不在%s手中，%s改为自行择敌。") % [aim, fname(foe), legion_name(lg)])
			lg.erase("aim")
			aim = ""
		if aim != "" and cities.has(base) and cities[base].f == "player" and not adj[base].has(aim):
			var near: Array = adj[aim].filter(func(n): return str(cities[n].f) == "player")
			if not near.is_empty():
				var nb := _legion_nearest(lg, near)
				_legion_rebase(lg, nb)
				add_log(Lang.t("【军团】%s移驻%s，准备进攻%s。") % [legion_name(lg), nb, aim])
				continue
		# 驻地丢了、或这里已碰不到敌人：移到挨着敌人的边城去
		if not cities.has(base) or cities[base].f != "player" or not legion_foes(base).has(foe):
			var best := ""
			var best_d := 9999
			for c in legion_bases(foe):
				var d := post_eta(base, c) if cities.has(base) and cities[base].f == "player" else 0
				if d < 0:
					d = 99
				if d < best_d:
					best_d = d
					best = c
			if best != "":
				_legion_rebase(lg, best)
				add_log(Lang.t("【军团】%s移驻%s，继续讨伐%s。") % [legion_name(lg), best, fname(foe)])
			else:
				lg["why"] = Lang.t("与%s已不接壤，无路进兵") % fname(foe)
				if not cities.has(base) or cities[base].f != "player":
					_legion_rebase(lg, capital_of("player") if capital_of("player") != "" else faction_cities("player")[0])
			continue
		var troops := int(cities[base].troops)
		if troops < 100:
			lg["why"] = Lang.t("%s守军不足百人，无兵可带") % base
			continue
		var force := int(troops * 0.65)
		var mult := 1.0 + best_lead(lg.gens) / 150.0
		var target := ""
		var need := 0.0
		for n in adj[base]:
			if str(cities[n].f) != foe:
				continue
			var pd := maxf(float(cities[n].troops), 6.0) * (1.0 + best_lead(city_gens(n)) / 150.0) * 1.15
			if n == aim or (target != aim and pd < need) or target == "":      # 有指定的主攻就打它，否则挑最弱的
				need = pd
				target = n
		var levy := maxi(0, int(ceil(need * 1.05 / mult)) - force)      # 要有一成以上的胜算才动
		if levy > force:
			lg["why"] = Lang.t("%s守备太强，啃不动，等%s多屯些兵") % [target, base]
			continue
		var cost := int(force * MARCH_COST) + int(levy * RECRUIT_COST)
		if int(lg.gold) < cost:
			lg["why"] = Lang.t("欲攻%s，军资尚缺 %d 金") % [target, cost - int(lg.gold)]
			var pending := false
			for o in offers():
				if str(o.kind) == "legion" and int(o.id) == int(lg.id):
					pending = true
			if not pending and mstamp() - int(lg.get("asked", -99)) >= 3:
				lg["asked"] = mstamp()
				offers().append({"kind": "legion", "f": "", "id": int(lg.id), "gold": int(ceil((cost - int(lg.gold)) / 50.0)) * 50, "to": target, "levy": levy})
			continue
		lg.gold = int(lg.gold) - cost
		var extra := mini(int(int(lg.gold) * 0.5 / RECRUIT_COST), force - levy)      # 余钱再多募些，稳一点
		lg.gold = int(lg.gold) - int(extra * RECRUIT_COST)
		_rel_add(foe, -5)
		var p: Dictionary = launch_army(base, target, lg.gens.duplicate())
		p.men = int(p.men) + levy + extra
		p.b.att_troops = int(p.men)
		p["legion"] = int(lg.id)
		p["legion_name"] = legion_name(lg)
		p.b["legion"] = int(lg.id)
		add_log(Lang.t("【军团】%s率 %d 人（新募 %d）自%s出兵，进攻%s的%s。") % [legion_name(lg), int(p.men), levy + extra, base, fname(foe), target])


# 这一家的军团动向要不要报给你：你自己这一家，或正与你这一家交战的
func _legion_news(f: String) -> bool:
	return player.started and str(player.f) != "" and (f == str(player.f) or at_war(f, str(player.f)))


# 府库里的余钱拿来临阵募兵：守城的兵有定数，出征的兵看钱袋子——有钱的一家才啃得动硬城
func _army_levy(f: String, army: Dictionary, share := 1) -> void:
	var levy := mini(int(treasury(f) * 0.5 / RECRUIT_COST / maxi(1, share)), int(army.men))
	if levy > 0:
		army.men = int(army.men) + levy
		army.b.att_troops = int(army.men)
		factions[f]["gold"] = treasury(f) - int(levy * RECRUIT_COST)


func _army_sent(f: String, army: Dictionary, from: String) -> void:
	_summon_check(army)
	if is_lord() and cities.has(str(army.b.to)) and str(cities[army.b.to].f) == "player":
		add_log(Lang.t("【敌袭】%s军 %d 人自%s出兵，直奔你的%s！") % [fname(f), int(army.men), from, str(army.b.to)])


# 军团打完一仗：胜了全军进驻新城、以此为新的驻地接着打；败了回原驻地休整
func _legion_after(b: Dictionary, att_won: bool) -> void:
	var f := str(b.att_f)
	for lg in legions(f):
		if int(lg.id) != int(b.get("legion", -1)):
			continue
		if att_won and cities.has(str(b.to)) and str(cities[b.to].f) == f:
			lg.base = str(b.to)
			for g in lg.gens:
				if gens.has(g) and str(gens[g].f) == f and str(gens[g].get("held", "")) == "":
					gens[g].city = str(b.to)
		else:
			lg.rest = LEGION_REST
		if f == "player":
			var won: bool = att_won and str(lg.base) == str(b.to)
			for g in lg.gens:
				if gens.has(g) and gens[g].f == "player":
					gens[g]["loy"] = clampi(int(gens[g].get("loy", 50)) + (3 if won else -1), 0, 100)
					if won:
						gens[g]["hold"] = str(b.to)
			if won:
				var spoil := 60 * int(cities[b.to].get("size", 1))      # 破城所获，充作军资
				lg.gold = int(lg.gold) + spoil
				notices.append(Lang.t("【捷报】\n\n%s攻克%s的【%s】！\n入城之兵 %d，缴获 %d 金充作军资。全军移驻%s，继续进兵。") % [legion_name(lg), fname(str(b.def_f)), str(b.to), int(cities[b.to].troops), spoil, str(b.to)])
			else:
				notices.append(Lang.t("【败报】\n\n%s攻【%s】不克，退回%s休整 %d 个月。") % [legion_name(lg), str(b.to), str(lg.base), LEGION_REST])


# 时间流逝 days 天：部队行军，跨月时做月末结算。有战事或遭遇要你决断时提前停下
func advance(days: float) -> void:
	var left := days
	var st_max := 0.25 if (player.started and not autopilot) else 1.0
	while left > 0.0001:
		var st := minf(left, st_max)
		left -= st
		day += st
		_heal(st)
		_upkeep(st)
		World.step(st)
		if day >= 31.0:
			day -= 30.0
			_month_tick()
		if autopilot and World.encounter != null:
			World.encounter.cool = 3.0
			World.encounter = null
		if pending_battle != null or World.encounter != null:
			break


# 在城里做一件事花掉 days 天
func spend(days: float) -> void:
	advance(days)
	if pending_battle == null:
		save_game()
	changed.emit()


func end_month() -> void:
	advance(30.0)
	changed.emit()


func _month_tick() -> void:
	month += 1
	if month > 12:
		month = 1
		year += 1
		if year == 0:      # 没有公元 0 年
			year = 1
		_arrivals()
	_realm_economy()
	for c in cities:      # 各地又有人肯应募了
		var vmax := 20 + int(cities[c].size) * 20
		cities[c]["vol"] = mini(vmax, int(cities[c].get("vol", 10 + int(cities[c].size) * 10)) + 6 + int(cities[c].size) * 6)
	for v in villages:
		villages[v]["vol"] = mini(int(36 * pros(v) / 50.0), int(villages[v].get("vol", 20)) + int(12 * pros(v) / 50.0))      # 村子越富，肯应募的越多
	if player.started:
		_book_roll()
		player.hp = mini(100, int(player.hp) + 8)
		if is_lord():
			_court_month()
			_free_gens_month()
			_gens_muster()
			_gov_month()
			_diplo_month()
			_gov_campaigns()
			_tribute_month()
			_trade_month()
			_vassal_loy_month()
			_my_legion_month()
			_diplo_offers()
		elif is_gov():
			_diplo_month()
			player.gold = int(player.gold) + stipend()
			book("stipend", stipend())
		elif player.f != "":
			_diplo_month()
			# 俸禄随主公的交情浮动：仇视减半，莫逆翻倍
			player.gold = int(player.gold) + stipend()
			book("stipend", stipend())
			if not autopilot:      # 在别人麾下：每月按人头拨七成的口粮（驮得动才领得走）
				var ration := mini(int(ceil(food_per_day() * 21.0)), maxi(0, cargo_cap() - cargo_used()))
				if ration > 0:
					if not player.has("goods"):
						player["goods"] = {}
					player.goods["grain"] = grain() + ration
					add_log(Lang.t("主公拨下口粮 %d 份。") % ration)
	if player.started and str(player.f) == "":
		_diplo_month()      # 在野：与各家的私怨也会慢慢淡下去
	plog("month", plog_state())
	_war_month()
	_vassal_month()
	_fief_month()
	_held_month()
	if player.started:
		_pay_wages()      # 先入账、后发饷：当月的税、俸禄、食邑都到手了再扣
	for f in factions.keys():
		if f == "player" or not factions.has(f):
			continue
		if faction_cities(f).is_empty():
			continue
		if ai_legions:
			_legion_month(f)      # 有将可用的一家：编成军团，各线各打各的
		if not legions(f).is_empty():
			continue
		# 无将可编的：府库有钱、又在交战，就不断出兵去打；没钱只能偶尔出兵
		if wars_of(f).is_empty() or rng.randf() > (0.5 if treasury(f) >= 60 else 0.15):
			continue
		var plan := plan_attack(f)
		if plan.is_empty():
			continue
		if c_busy(plan[0], plan[1]):
			continue
		var cost := int(int(cities[plan[0]].troops) * 0.65 * MARCH_COST)      # 开拔要钱：粮秣、赏赐
		if treasury(f) < cost:
			continue
		factions[f]["gold"] = treasury(f) - cost
		var army: Dictionary = _campaign(f, plan[0], plan[1]) if (faction_cities(f).size() >= 3 and rng.randf() < 0.4) else launch_army(plan[0], plan[1])
		_army_levy(f, army)
		_army_sent(f, army, plan[0])
	if my_lord() != "" and bond(my_lord()) <= -50:      # 主公容不下你了
		var ex := my_lord()
		add_log(Lang.t("%s 被%s逐出军中。") % [player.name, ex])
		notices.append(Lang.t("【逐出】\n\n%s对你忍无可忍（交情 %d·%s），一纸军令把你逐出军中。\n\n你成了在野之身；军衔与随军还在，可另投明主。") % [ex, bond(ex), bond_name(bond(ex))])
		player["summon"] = {}
		player.f = ""
		player.gov = ""
	_border_cache.clear()
	check_victory()
	if pending_battle == null:
		save_game()
	changed.emit()


# 这两座城之间是否已有大军在路上
func c_busy(from: String, to: String) -> bool:
	for p in World.parties:
		if p.kind == "army" and (str(p.b.to) == to or str(p.home) == from):
			return true
	return false


# ───────────── 存档 ─────────────

func slot_path(n: int) -> String:
	return "%s%d.json" % [save_prefix, n]


func slot_exists(n: int) -> bool:
	return FileAccess.file_exists(slot_path(n))


func has_save() -> bool:
	for n in range(1, SLOTS + 1):
		if slot_exists(n):
			return true
	return false


# 第一个空栏位；全满返回 0
func first_free_slot() -> int:
	for n in range(1, SLOTS + 1):
		if not slot_exists(n):
			return n
	return 0


# 栏位的一行说明；空栏位返回 ""
func slot_text(n: int) -> String:
	if not slot_exists(n):
		return ""
	var data = JSON.parse_string(FileAccess.get_file_as_string(slot_path(n)))
	if typeof(data) != TYPE_DICTIONARY or not data.has("player"):
		return Lang.t("（存档损坏）")
	var pl: Dictionary = data.player
	var sid := str(data.get("scenario", "sanguo"))
	var label := Lang.t(str(SC.ERAS[sid].label)) if SC.ERAS.has(sid) else ""
	var y := int(data.year)
	var yt := (Lang.t("前%d年") % -y) if y < 0 else (Lang.t("%d年") % y)
	var pf := str(pl.get("f", ""))
	var rk := str(DB.RANKS[clampi(int(pl.get("rank", 0)), 0, DB.RANKS.size() - 1)][0])
	var mine := ""
	if pf == "player":
		rk = Lang.t("霸主") if pl.get("hegemon", false) else Lang.t("诸侯")
		var n_c := 0
		for c in data.cities:
			if str(data.cities[c].f) == "player":
				n_c += 1
		mine = Lang.t("　%d 城") % n_c
	elif str(pl.get("gov", "")) != "":
		rk = Lang.t("%s太守") % str(pl.gov)
	var fn := Lang.t("在野")
	if pf != "" and data.factions.has(pf):
		fn = str(data.factions[pf].name)
	return Lang.t("%s %s%d月　%s【%s】%s%s") % [label, yt, int(data.month), str(pl.get("name", "")), rk, fn, mine]


func delete_slot(n: int) -> void:
	if slot_exists(n):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(slot_path(n)))


# 早先只有一个存档：挪到 1 号栏位
func _migrate_legacy() -> void:
	if FileAccess.file_exists(LEGACY_SAVE) and not slot_exists(1):
		var f := FileAccess.open(slot_path(1), FileAccess.WRITE)
		if f != null:
			f.store_string(FileAccess.get_file_as_string(LEGACY_SAVE))
			f.close()


# 旧存档里没有后来才加进剧本的地方（比如西域以西）：照开局的样子补进去
func _add_new_lands(base_f: Dictionary, base_c: Dictionary, base_g: Dictionary) -> void:
	var known := {}      # 存档那时就已经在剧本里的势力
	for c in base_c:
		if cities.has(c):
			known[base_c[c].f] = true
			cities[c].lon = base_c[c].lon      # 城址若在剧本里挪过，跟着挪
			cities[c].lat = base_c[c].lat
	var added: Array = []
	for c in base_c:
		if cities.has(c):
			continue
		var f: String = base_c[c].f
		cities[c] = base_c[c]
		added.append(c)
		if not known.has(f) and not factions.has(f):
			factions[f] = base_f[f]
	if added.is_empty():
		return
	# 原主已亡的新城：并给相邻城池的主人
	for c in added:
		if factions.has(cities[c].f):
			continue
		var owner := ""
		for e in era.edges:
			var o := ""
			if e[0] == c:
				o = e[1]
			elif e[1] == c:
				o = e[0]
			if o != "" and cities.has(o) and factions.has(cities[o].f):
				owner = cities[o].f
				break
		if owner == "":
			owner = factions.keys()[0]
		cities[c].f = owner
	for g in base_g:
		if not gens.has(g) and added.has(base_g[g].city):
			gens[g] = base_g[g]
			if not factions.has(gens[g].f):
				gens[g].f = cities[gens[g].city].f
	add_log(Lang.t("天下舆图西扩：新添 %d 座城池。") % added.size())


# n < 0 表示存到当前栏位
func save_game(n := -1) -> void:
	if autopilot or not player.started:
		return
	if n > 0:
		slot = n
	var f := FileAccess.open(slot_path(slot), FileAccess.WRITE)
	if f == null:
		return
	var mine := (Lang.t("　%d 城") % faction_cities("player").size()) if is_lord() else ""
	var meta := Lang.t("%s %s%d月　%s【%s】%s%s") % [era.label, year_text(), month, player.name, rank_name(), fname(player.f), mine]
	f.store_string(JSON.stringify({
		"meta": meta, "scenario": scenario, "year": year, "month": month, "factions": factions, "cities": cities,
		"gens": gens, "player": player, "log": log_lines,
		"day": day, "world": World.dump(), "villages": villages,
	}))
	f.close()


func load_game(n := -1) -> bool:
	if n < 0:
		n = slot
	if not slot_exists(n):
		return false
	var data = JSON.parse_string(FileAccess.get_file_as_string(slot_path(n)))
	if typeof(data) != TYPE_DICTIONARY or not data.has("cities"):
		return false
	new_game(str(data.get("scenario", "sanguo")))
	var base_f: Dictionary = factions.duplicate(true)
	var base_c: Dictionary = cities.duplicate(true)
	var base_g: Dictionary = gens.duplicate(true)
	year = int(data.year)
	month = int(data.month)
	day = float(data.get("day", 1.0))
	World.restore(data.get("world", {}))
	for v in data.get("villages", {}):
		if villages.has(v):
			villages[v]["vol"] = int(data.villages[v].get("vol", 20))
			for k in ["pros", "owner", "raided"]:
				if data.villages[v].has(k):
					villages[v][k] = data.villages[v][k]
	factions = data.factions
	cities = data.cities
	gens = data.gens
	log_lines = data.log
	for k in data.player:
		player[k] = data.player[k]
	# JSON 把数字都读成浮点，这里转回整数
	for k in ["rank", "merit", "war", "hp", "gold", "kills"]:
		player[k] = int(player[k])
	# 旧存档没有行囊：补一套基础兵器
	if not data.player.has("items"):
		player.items = ["iron_dao", "wood_spear", "pu_dao", "hunt_bow"]
	# 旧存档按兵种记经验：折算到每个兵头上
	var old_xp: Dictionary = player.get("troop_xp", {})
	player.erase("troop_xp")
	if player.squad.is_empty() and not old_xp.is_empty():
		for e in squad():
			e.xp = int(old_xp.get(e.k, 0))
	for e in player.squad:
		e.xp = int(e.xp)
		e.kills = int(e.get("kills", 0))
	for k in player.explored:
		player.explored[k] = int(player.explored[k])
	for k in ["w3", "w4", "head", "boots"]:      # 旧存档没有这几个栏位
		if not player.eq.has(k):
			player.eq[k] = ""
	if player.eq.has("shield"):      # 盾原先单占一栏，如今放进兵器栏
		var old_sh := str(player.eq.shield)
		player.eq.erase("shield")
		for k in ["w3", "w4"]:
			if old_sh != "" and str(player.eq[k]) == "":
				player.eq[k] = old_sh
				old_sh = ""
	if int(data.player.get("troop_v", 0)) < 2:      # 旧存档：三级以上的老兵当时没有路线可选，都算走第一条
		for e in player.squad:
			if level_of(int(e.xp)) >= 3 and not e.has("br"):
				e["br"] = 0
		player["troop_v"] = 2
	if not data.player.has("pos"):      # 旧存档：人就在所在的城里
		player["pos"] = []
		player["in_city"] = true
		player["army"] = {}
	player["army"] = {}
	player["lead"] = int(player.get("lead", 10 + int(player.rank) * 8))
	if not player.has("goods"):
		player["goods"] = {}
	for g in player.goods:
		player.goods[g] = int(player.goods[g])
	if not player.has("village"):
		player["village"] = ""
	if not player.has("diplo"):
		player["diplo"] = {}
	for f in player.diplo:
		for k in player.diplo[f]:
			player.diplo[f][k] = int(player.diplo[f][k])
	var old_scale := false
	for c in cities:
		if int(cities[c].get("cap", 0)) > 2000:
			old_scale = true
	for c in cities:
		for k in ["troops", "size", "cap"]:
			cities[c][k] = int(cities[c][k])
		if old_scale:      # 早先城里的兵以千计，如今与随军同一量级
			cities[c].troops = maxi(6, int(cities[c].troops) / 50)
			cities[c].cap = maxi(120, int(cities[c].cap) / 50)
		cities[c]["vet"] = float(cities[c].get("vet", 0.0))
	if old_scale:
		for wp in World.parties:
			if wp.kind == "army":
				wp.men = maxi(10, int(wp.men) / 50)
				if wp.has("b"):
					wp.b.att_troops = maxi(10, int(wp.b.att_troops) / 50)
					wp.b.def_troops = maxi(6, int(wp.b.def_troops) / 50)
	_add_new_lands(base_f, base_c, base_g)
	for f in factions:
		_fix_capital(f)
	# 道路按存档里实际存在的城重建（旧存档的城比现在的剧本少）
	adj.clear()
	edges = []
	for c in cities:
		adj[c] = []
	for e in era.edges:
		if cities.has(e[0]) and cities.has(e[1]):
			edges.append(e)
			adj[e[0]].append(e[1])
			adj[e[1]].append(e[0])
	for g in gens:
		gens[g].war = int(gens[g].war)
		gens[g].lead = int(gens[g].lead)
	slot = n
	_border_cache.clear()
	changed.emit()
	return true
