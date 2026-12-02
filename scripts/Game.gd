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
		"pos": [], "in_city": true, "army": {}, "village": "", "goods": {}, "face": [], "lead": 10,
	}
	_make_villages()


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
		if gens[g].city == c and gens[g].f == cities[c].f:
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
	notices.append(Lang.t("【练兵】\n\n%s守军操练一月，如今是：%s（%.1f）。") % [c, vet_name(vet(c)), vet(c)])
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
	return {"k": k, "xp": 0, "kills": 0, "name": SURNAMES[rng.randi() % SURNAMES.length()] + GIVEN[rng.randi() % GIVEN.size()]}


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
		lv_sum += level_of(int(sq[worst].xp))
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
	return str(DB.TROOP_TREE[e.k][level_of(int(e.xp))][0])


# 战后结算每个上阵亲兵：阵亡的从名册上除名（要补人得花钱再招），活下来的按各自斩获得经验
# res: [{i 名册序号, alive, kills}]
func apply_squad(res: Array, won: bool) -> void:
	var sq: Array = player.squad
	var gone: Array = []
	var ups: Array = []
	var hurt := 0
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
			if level_of(int(e.xp)) >= 2:
				add_log(Lang.t("%s%s战死。") % [soldier_rank(e), e.name])
			continue
		var before := level_of(int(e.xp))
		e.xp = int(e.xp) + 4 + int(it.kills) * 6 + (3 if won else 0) + sk("train")
		e.kills = int(e.get("kills", 0)) + int(it.kills)
		var after := level_of(int(e.xp))
		if after > before:
			ups.append("%s→%s" % [e.name, DB.TROOP_TREE[e.k][after][0]])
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
	if not parts.is_empty():
		squad_note = (squad_note + "；" if squad_note != "" else "") + "；".join(parts)


# ───────────── 等级、属性、技能 ─────────────

func plv() -> int:
	return int(player.get("lv", 1))


func xp_need() -> int:
	return 60 + plv() * 50


func attr(a: String) -> int:
	return int(player.get(a, 10))


func sk(id: String) -> int:
	return int(player.get("skills", {}).get(id, 0))


func skill_cap(id: String) -> int:
	return clampi(attr(str(DB.SKILLS[id][1])) / 5, 1, 10)


# 打仗得经验；够了就升级，每级 1 点属性、2 点技能，到人物页里分配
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


func act_attr(a: String) -> String:
	if int(player.get("ap", 0)) <= 0:
		return Lang.t("没有属性点了。升级才有。")
	player.ap = int(player.ap) - 1
	player[a] = attr(a) + int(DB.ATTRS[a][1])
	changed.emit()
	return ""


func act_skill(id: String) -> String:
	if int(player.get("sp", 0)) <= 0:
		return Lang.t("没有技能点了。升级才有。")
	if sk(id) >= skill_cap(id):
		return Lang.t("%s已到上限 %d 级：先把%s提上去。") % [str(DB.SKILLS[id][0]), skill_cap(id), str(DB.ATTRS[DB.SKILLS[id][1]][0])]
	if not player.has("skills"):
		player["skills"] = {}
	player.sp = int(player.sp) - 1
	player.skills[id] = sk(id) + 1
	changed.emit()
	return ""


# 遣散一名某兵种某等级的随军（挑没负伤里资历最浅的）
func act_dismiss_troop(k: String, lv: int) -> String:
	var pick := -1
	for i in player.squad.size():
		var e: Dictionary = player.squad[i]
		if str(e.k) == k and level_of(int(e.xp)) == lv and (pick < 0 or int(e.xp) < int(player.squad[pick].xp)):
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
	return "%s·%s" % [DB.TROOPS[a[0]], DB.TROOP_TREE[a[0]][clampi(int(a[1]), 0, 5)][0]]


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


# 把人放回去（回他原来那一家；那一家没了就流落在野）
func _cap_send_home(g: String) -> String:
	var from := str(gens[g].get("from", ""))
	gens[g]["held"] = ""
	if from != "" and factions.has(from) and not faction_cities(from).is_empty():
		gens[g].f = from
		gens[g].city = capital_of(from)
	else:
		gens[g].f = ""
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
	if int(gens[g].get("tried", -9999)) == now:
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
			player.squad.append(e)
			ok += 1
	prisoners()[key] = int(prisoners()[key]) - n
	if int(prisoners()[key]) <= 0:
		prisoners().erase(key)
	changed.emit()
	return Lang.t("%d 名%s里，%d 人愿意跟你，其余 %d 人趁夜逃了。") % [n, pris_name(key), ok, n - ok]


# ───────────── 军饷、粮草、士气 ─────────────

const WAGE := [1, 2, 3, 5, 8, 12]      # 各等级的兵每七天的饷

func weekly_wage() -> int:
	var w := 0.0
	for e in player.squad:
		w += float(WAGE[level_of(int(e.xp))]) * (1.5 if str(e.k) == "cav" else 1.0)
	for c in comps():
		w += float(c.wage)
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
		if day_stamp() - int(player.get("desert_note", -99)) >= 7:
			player["desert_note"] = day_stamp()
			notices.append(Lang.t("【军心涣散】\n\n昨夜有 %d 人开了小差。士气只有 %d。\n发足军饷、备足粮草、打几场胜仗、犒赏三军，都能把士气提上来。") % [n, morale()])
	player["week_acc"] = int(player.get("week_acc", 0)) + 1
	if int(player.week_acc) >= 7:
		player.week_acc = 0
		var w := weekly_wage()
		if w > 0:
			if int(player.gold) >= w:
				player.gold = int(player.gold) - w
				add_log(Lang.t("发饷 %d 金。") % w)
			else:
				var owe := w - int(player.gold)
				player.gold = 0
				add_morale(-12)
				notices.append(Lang.t("【欠饷】\n\n这七天的军饷要 %d 金，还差 %d 金发不出来。士气 -12。") % [w, owe])


func day_stamp() -> int:
	return (year * 12 + month) * 30 + int(day)


# 杀猪宰羊，犒赏三军
func feast_cost() -> int:
	return 20 + squad_size() * 2


func act_feast() -> String:
	if int(player.gold) < feast_cost():
		return Lang.t("军资不足（犒赏要 %d 金）。") % feast_cost()
	if day_stamp() - int(player.get("feast_day", -99)) < 10:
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
			return Lang.t("%s收下 %d 金，抱拳道：“从今往后，听凭驱使。”\n（同伴随你上阵，每七天另支 %d 金。）") % [nm, int(d.fee), int(d.wage)]
	return ""


func act_dismiss_comp(nm: String) -> String:
	var c := comp(nm)
	if c.is_empty():
		return ""
	comps().erase(c)
	if gens.has(nm) and str(gens[nm].get("held", "")) == "comp":
		gens[nm]["held"] = ""
		gens[nm].f = ""
		gens[nm].city = str(player.city)
	changed.emit()
	return Lang.t("%s拱了拱手，自去了。") % nm


# ───────────── 擂台 ─────────────

func arena_done() -> bool:
	return int(cities[player.city].get("arena_m", -1)) == year * 12 + month


func act_arena(n: int) -> String:
	if not player.get("in_city", false) or in_village():
		return Lang.t("擂台只在城里有。")
	if int(player.hp) < 30:
		return Lang.t("体力不支，先休整几日吧。")
	if arena_done():
		return Lang.t("这个月的擂已经摆过了，下个月再来。")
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
		cities[c]["arena_m"] = year * 12 + month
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
	if int(cities[c].get("merc_m", -1)) == stamp:
		return {}
	var r := RandomNumberGenerator.new()
	r.seed = hash("merc|%s|%d" % [c, stamp])
	if r.randf() < 0.2:
		return {}      # 这个月没人来
	var k: String = ["dao", "spear", "bow", "cav"][r.randi() % 4]
	var lv := 1 + r.randi() % 3
	var n := r.randi_range(4, 8) + int(cities[c].size) * 2
	var each := int(hire_cost(k) * (2.0 + lv * 1.5))
	return {"k": k, "lv": lv, "n": n, "each": each, "name": "%s·%s" % [DB.TROOPS[k], DB.TROOP_TREE[k][lv][0]]}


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
	var stamp := year * 12 + month
	if int(cities[c].get("drink_m", -1)) == stamp:
		return Lang.t("这个月你已经请过一回了。")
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
	if now - int(player.explored.get(c, -99)) < 6:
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
		add_log(Lang.t("你在%s寻访一月，一无所获。") % c)
		notices.append(Lang.t("【寻访】\n\n你在%s转了一个月，一无所获。") % c)
	spend(1)
	return ""


func act_drill() -> String:
	if squad_size() <= 0:
		return Lang.t("你还没有亲兵可练（升至伍长后方有部曲）。")
	if int(player.gold) < 20:
		return Lang.t("军资不足（操练一月需 20 金）。")
	player.gold = int(player.gold) - 20
	var ups := 0
	for e in squad():
		var before := level_of(int(e.xp))
		e.xp = int(e.xp) + 5
		if level_of(int(e.xp)) > before:
			ups += 1
	add_log(Lang.t("你操练亲兵一月。"))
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
		add_log(Lang.t("你苦练一月，未有寸进。"))
	spend(1)
	return ""


# 歇一晚：一天，体力 +30（体力平时也会自己慢慢恢复，在城里、村里快得多）
func act_rest() -> String:
	player.hp = mini(100, int(player.hp) + 30)
	spend(1)
	return ""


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


# 这家势力的部队见了你会不会动手、它的城肯不肯放你进去
func hostile(f: String) -> bool:
	if f == "" or not factions.has(f) or player.f == "" or f == player.f or allied(f):
		return false
	return borders_cached(f, str(player.f))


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
	if is_lord():
		_rel_add(str(p.f), -20)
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
	if is_lord() and cities[c].f == "player":      # 随驾的将领跟着走
		for g in my_gens():
			if gens[g].city == player.city and is_follower(g):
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
	if player.f == "":
		return Lang.t("你是在野之身，攻下城来也无人可归——先投一家，或据城自立之后再来。")
	if cities[target].f == player.f:
		return Lang.t("%s是我方城池。") % target
	if allied(str(cities[target].f)):
		return Lang.t("%s是盟友的城池。要打，须先在“外交”中毁约。") % target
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
	var force := int(int(cities[c].troops) * 0.65)
	if force < 40:
		return Lang.t("%s兵力不足，无力出征。") % c
	var boss: String = fname(player.f)
	var gs := city_gens(c)
	if not gs.is_empty():
		boss = gs[0]
	if force < int(cities[target].troops) * 0.7:
		return Lang.t("你向%s请战，被驳回：“敌众我寡，不可轻动。”\n（升至校尉后可自行领兵。）") % boss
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


func _army_home(p: Dictionary) -> void:
	var b: Dictionary = p.b
	for c in [str(b.to), str(b.from)]:
		if cities.has(c) and cities[c].f == b.att_f:
			_merge_troops(c, int(p.men), float(p.vet))
			return


# 大军抵达目标城下
func army_arrive(p: Dictionary) -> void:
	var b: Dictionary = p.b
	var to := str(b.to)
	var af := str(b.att_f)
	if not factions.has(af) or not cities.has(to):
		return
	if cities[to].f == af or (cities[to].f == "player" and allied(af)) or (af == "player" and allied(str(cities[to].f))):
		_army_home(p)      # 城已易手或已结盟：收兵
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
		_rel_add(af, -10)
		_ally_aid(b)
	var here: bool = player.started and pending_battle == null and player.f != ""
	if here and player.f == b.def_f and player.get("in_city", false) and player.city == to and not in_village():
		b.player_side = 1
		b.leads = is_lord() or is_gov()
		pending_battle = b
		return
	if here and player.f == af and af != "player" and not player.get("in_city", false) and World.player_pos().distance_to(World.city_pos(to)) < 1.6:
		b.player_side = 0
		b.leads = false
		pending_battle = b
		return
	var r := auto_resolve(b)
	apply_battle(b, r)
	if str(p.tag) != "":
		_dispatch_report(b, r, str(p.tag) == "gov")


# 撞上敌对部队：摆开阵势打一场野战
func fight_party(p: Dictionary) -> void:
	var my_gens_here: Array = []
	if is_lord():
		my_gens_here = followers(3)
	var near := World.nearest_city(World.player_pos())
	pending_battle = {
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
	for g in gens:
		if gens[g].city == c and gens[g].f == oldf:
			if refuge != "" and (g == lord_of(oldf) or rng.randf() < 0.5):
				gens[g].city = refuge
			else:
				gens[g]["loy"] = 55
				_join(g, "player")
	player.f = "player"
	player.gov = ""
	player["diplo"] = {}
	if factions.has(oldf):
		dip(oldf).rel = -50
	add_log(Lang.t("%s 据%s自立，天下又多一路诸侯！") % [player.name, c])
	notices.append(Lang.t("你据【%s】自立为主！\n\n从此%s军视你为叛逆，四邻皆是虎狼。\n每座城每月为你带来军资，可征兵、调兵、亲自领兵出征。\n坐拥十城，即为一方霸主。") % [c, fname(oldf)])
	spend(1)
	return ""


func act_leave() -> String:
	if is_lord():
		return Lang.t("君主无处可去。")
	add_log(Lang.t("你挂印而去，离开了%s军。") % fname(player.f))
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
	return b.type == "siege" and int(r.winner) == 0 and int(b.player_side) >= 0 and is_capital(str(b.to))


func finish_battle(r: Dictionary) -> void:
	var b: Dictionary = pending_battle
	pending_battle = null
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
			"att_troops": 16, "def_troops": 10 + int(cities[b.to].size) * 2,
			"att_gens": b.att_gens, "def_gens": city_gens(str(b.to)).slice(0, 3),
			"player_side": b.player_side, "leads": b.leads, "then_end": b.then_end,
			"parent_b": b, "parent_r": r,
			"gen_hp": r.get("gen_hp", {}), "player_hp": r.get("hp_pct", 1.0),
		}
		var hurt: Dictionary = pending_battle.gen_hp      # 外城已被击破的将领不再出现在宫城
		for k in ["att_gens", "def_gens"]:
			pending_battle[k] = pending_battle[k].filter(func(g): return float(hurt.get(g, 1.0)) > 0.0)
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
			"def_left": int(pr.def_left) if att_won else int(pr.def_left) + 16,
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
	_border_cache.clear()
	check_victory()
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
		add_log(Lang.t("%s军攻%s不克，败退%s。") % [aname, b.to, b.from])
		_take_captives(b.att_gens, str(b.def_f), str(b.to), 0.1)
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
	if side == 0 and att_won and not is_gov() and cities[b.to].f == player.f:
		player.city = b.to
		if b.leads and not is_lord() and int(player.rank) >= 5:
			player.gov = b.to
			add_log(Lang.t("%s 因功受封%s太守。") % [player.name, b.to])
			notices.append(Lang.t("主公论功行赏：封你为【%s太守】！\n\n你现在可以在此征兵、领兵出征，\n羽翼丰满之后，亦可……自立为主。") % b.to)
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
	for g in gens.keys():      # 城中关押的俘虏趁乱脱身
		if str(gens[g].get("held", "")) == oldf and gens[g].city == c:
			var home := str(gens[g].get("from", ""))
			gens[g]["held"] = ""
			if home != "" and factions.has(home) and not faction_cities(home).is_empty():
				gens[g].f = home
				gens[g].city = capital_of(home)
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
		factions.erase(oldf)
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
	return n


# 忠诚的底线：没有赏赐和胜仗撑着，每月会朝这个数滑落 1 点
func loyalty_floor(g: String) -> int:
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
	else:
		gens[g].f = ""
		gens[g]["held"] = ""
		gens[g].city = city
		add_log(Lang.t("%s 不肯归降，流落在野。") % g)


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
	if int(gens[g].get("tried", -9999)) == now:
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
	var where := Lang.t("流落在野")
	if from != "" and factions.has(from) and not faction_cities(from).is_empty():
		gens[g].f = from
		gens[g].city = capital_of(from)
		where = Lang.t("回%s去了") % fname(from)
	for o in my_gens():      # 仁义之举，忠义之士看在眼里
		if trait_of(o) == "loyal":
			gens[o]["loy"] = mini(100, int(gens[o].get("loy", 50)) + 3)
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
	return gens.has(g) and gens[g].f == "player" and not is_gov_gen(g) and gens[g].city == player.city and int(gens[g].get("loy", 50)) >= 40


func role_text(g: String) -> String:
	if is_gov_gen(g):
		return Lang.t("%s太守（%s）") % [gens[g].gov, Lang.t("伺机进取") if gens[g].get("agg", false) else Lang.t("固守")]
	if gens[g].get("summon", false) and gens[g].city != player.city:
		return Lang.t("奉召赶来（现于%s）") % gens[g].city
	if gens[g].city == player.city:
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
	if gens[g].city == player.city:
		return Lang.t("%s已在你身边。") % g
	gens[g]["summon"] = true
	changed.emit()
	return ""


# 从 a 城沿己方城池走向 b 城的下一站；走不通返回 ""
func _step_toward(a: String, b: String) -> String:
	if a == b:
		return ""
	var prev := {b: ""}
	var queue: Array = [b]
	while not queue.is_empty():
		var c: String = queue.pop_front()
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
	for g in my_gens():
		if is_gov_gen(g):
			if not cities.has(gens[g].gov) or cities[gens[g].gov].f != "player":
				gens[g]["gov"] = ""      # 城丢了，太守之职自然没了
			else:
				gens[g].city = gens[g].gov
			continue
		var here: String = gens[g].city
		if not cities.has(here) or cities[here].f != "player":
			gens[g].city = capital_of("player")
			continue
		var loy := int(gens[g].get("loy", 50))
		if here == player.city:
			gens[g]["summon"] = false
			continue
		var p := 0.7 if loy >= 70 else (0.45 if loy >= 50 else 0.15)
		if trait_of(g) == "proud":
			p += 0.1
		if gens[g].get("summon", false) or rng.randf() < p:
			var nxt := _step_toward(here, str(player.city))
			if nxt != "":
				gens[g].city = nxt
				if nxt == player.city:
					gens[g]["summon"] = false
					add_log(Lang.t("%s 赶到%s，随驾听用。") % [g, nxt])
		elif not _is_frontier(here) and rng.randf() < 0.35:
			# 腹地无事，自行去邻近的边城驻防
			for n in adj[here]:
				if cities[n].f == "player" and _is_frontier(n):
					gens[g].city = n
					break


# 你亲自出征时谁跟着去：本城的太守留守，其余将领按忠诚决定；邻城的忠心之将也可能赶来
# 返回 [随征, 推托不去]
func _campaign_gens(c: String) -> Array:
	var joined: Array = []
	var declined: Array = []
	for g in city_gens(c):
		if is_gov_gen(g):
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
			if not is_gov_gen(g) and int(gens[g].get("loy", 50)) >= 60 and rng.randf() < 0.5:
				gens[g].city = c
				joined.append(g)
	joined.sort_custom(func(a, b): return int(gens[a].war) + int(gens[a].lead) > int(gens[b].war) + int(gens[b].lead))
	return [joined.slice(0, 4), declined]


# 每月：收税；忠诚朝底线滑落；离心者出走
func _court_month() -> void:
	player.gold = int(player.gold) + income()
	for g in my_gens():
		var loy := int(gens[g].get("loy", 50))
		var fl := loyalty_floor(g)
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
				gens[g].f = ""
				add_log(Lang.t("%s 挂印而去。") % g)
				notices.append(Lang.t("【将领出走】\n\n%s 对你心怀不满，挂印而去。") % g)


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
		if player.f != "":
			var got := grant_squad(10 + int(player.rank) * 4)
			if got > 0:
				extra = Lang.t("\n主公拨给你新兵 %d 名。") % got
		if int(player.rank) == DB.LEAD_RANK:
			extra = Lang.t("\n从此可自行领兵出征，不必再看上官脸色。")
		elif int(player.rank) == DB.RANKS.size() - 1:
			extra = Lang.t("\n亲自领兵攻下一城，即可受封太守。")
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
			if f == "player" or allied(f):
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
	return player.f == "player" and f != "player" and factions.has(f) and player.get("diplo", {}).has(f) and int(player.diplo[f].pact) > 0


func _rel_add(f: String, d: int) -> void:
	if player.f != "player" or f == "player" or not factions.has(f):
		return
	dip(f).rel = clampi(int(dip(f).rel) + d, -100, 100)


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
	var best_score := 0.95
	for c in faction_cities(f):
		var t := int(cities[c].troops)
		if t < 100 or c == player.gov:
			continue
		var pa := t * 0.65 * (1.0 + best_lead(city_gens(c)) / 150.0)
		for n in adj[c]:
			if cities[n].f == f or (cities[n].f == "player" and allied(f)):
				continue
			var pd := maxf(float(cities[n].troops), 6.0) * (1.0 + best_lead(city_gens(n)) / 150.0) * 1.15
			var score := pa / pd
			if score > best_score:
				best_score = score
				best = [c, n]
	return best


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
	for c in cities:
		var t := int(cities[c].troops)
		if t < int(cities[c].cap):
			_merge_troops(c, mini(int(cities[c].cap), t + 3 + int(t * 0.03)) - t, 0.0)      # 新补的都是新兵
	for c in cities:      # 各地又有人肯应募了
		var vmax := 20 + int(cities[c].size) * 20
		cities[c]["vol"] = mini(vmax, int(cities[c].get("vol", 10 + int(cities[c].size) * 10)) + 6 + int(cities[c].size) * 6)
	for v in villages:
		villages[v]["vol"] = mini(36, int(villages[v].get("vol", 20)) + 12)
	if player.started:
		player.hp = mini(100, int(player.hp) + 8)
		if is_lord():
			_court_month()
			_free_gens_month()
			_gens_muster()
			_diplo_month()
			_gov_campaigns()
		elif is_gov():
			player.gold = int(player.gold) + 100
		elif player.f != "":
			player.gold = int(player.gold) + 5 + int(player.rank) * 5
			if not autopilot:      # 在别人麾下：每月按人头拨七成的口粮（驮得动才领得走）
				var ration := mini(int(ceil(food_per_day() * 21.0)), maxi(0, cargo_cap() - cargo_used()))
				if ration > 0:
					if not player.has("goods"):
						player["goods"] = {}
					player.goods["grain"] = grain() + ration
					add_log(Lang.t("主公拨下口粮 %d 份。") % ration)
	for f in factions.keys():
		if f == "player" or not factions.has(f):
			continue
		if rng.randf() > 0.13:
			continue
		var plan := plan_attack(f)
		if plan.is_empty():
			continue
		if c_busy(plan[0], plan[1]):
			continue
		launch_army(plan[0], plan[1])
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
