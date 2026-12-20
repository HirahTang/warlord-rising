extends Control
# 战略界面：地图 + 右侧人物/城池/行动面板 + 战报。

const MapViewScript = preload("res://scripts/Map3D.gd")

var map
var date_lbl: Label
var me_lbl: Label
var city_lbl: Label
var actions: VBoxContainer
var hint_lbl: Label
var log_lbl: Label
var start_overlay: Control = null
var msg_overlay: Control = null
var selected := ""
var mode := ""
var first_btn: Button = null
var stick_cd := 0.0
var sel_slot := 0
var sel_gen := ""
var pick_legion := -1      # 正在给哪个军团改令（改讨伐对象、指定主攻）
var court_legion := -1     # 将领面板只看哪个军团（-1 全看）
var sel_peer := ""
var world_tab := 0      # 天下形势：0 战与和 / 1 人脉恩怨
var sel_wf := ""
var sel_wp := ""
var gift_focus := ""
var side_scroll: ScrollContainer
var keep_scroll := -1
var legion_base := ""       # 组建军团：已选定的出发城（挨着不止一家敌国时还要再选讨伐谁）
var kill_confirm := ""
var diplo_roll := false      # 外交页：正看着天下将领名录
var diplo_more := false      # 外交页：正看着“更多手段”
var post_mode := ""      # 正在给所选将领挑去处："hold" 驻守 / "gov" 太守
var sel_f := ""
var break_confirm := ""
var del_confirm := 0
var slot_overlay: Control = null
var near := ""            # 走到了哪座城的城下
var near_v := ""          # 走到了哪个村口
var near_p := -1          # 身边可以搭话的队伍
var legend: RichTextLabel
var trade_focus := ""
var inv_win = null         # 装备与买卖的窗口
# 募兵、将领、外交、存档、容貌：各开一个居中的窗口（内容仍由原来的函数填，只是换了地方）
const INV_MODES := {"bag": "inv", "shop": "shop", "trade": "trade", "spoils": "spoils", "char": "char", "party": "squad", "prisoners": "pris", "econ": "econ"}
const WIN_MODES := {"city": "", "arena": "擂台", "tavern": "酒肆", "hire": "募兵", "court": "将领与俘虏", "peers": "主公与同僚", "world": "天下形势", "camp": "营中事务", "diplo": "外交", "saves": "系统", "face": "容貌"}
var list_win: Control = null
var win_title: Label
var win_left: VBoxContainer
var side_actions: VBoxContainer
var side_hint: Label
var side_scr: ScrollContainer
var win_mode := ""
var side_panel: PanelContainer
var bar: PanelContainer
var bar_info: Label
var prompt_lbl: Label
var win_pic: Control
var win_acts: VBoxContainer
var portraits: Array = []      # 头像里的人物模型：每帧让他们动一动
var sel_troop := "spear"
var dest = null            # 点击行军的去处（经纬度）
var dest_kind := ""        # city / village / party / 空 = 地上一点
var dest_id = null
var face_view: SubViewportContainer = null
var face_model = null
var face_spin := 0.0


func _ready() -> void:
	Game.plog("session", {"scenario": str(Game.scenario), "started": bool(Game.player.get("started", false)), "lang": str(Lang.lang)})
	theme = Game.theme
	mouse_filter = Control.MOUSE_FILTER_IGNORE      # 鼠标点在空处时交给底下的三维地图
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = false
	Sfx.music("map")
	_build()
	if Game.town_goto != "":      # 从城里走到某家铺子，回到这里开那个界面
		mode = Game.town_goto
		Game.town_goto = ""
	Game.changed.connect(refresh)
	if not Game.player.started:
		_start_view()
		_show_start()
	else:
		selected = Game.player.city
		map.zoom = 2.0
		map.follow(World.player_pos())
	refresh()


func _label(parent: Node, size := 18, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _panel_style(col: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = Color("#8a6d3b")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	return sb


func _build() -> void:
	map = MapViewScript.new()
	add_child(map)
	map.city_clicked.connect(_on_city)
	map.village_clicked.connect(func(v): _go_to(Vector2(float(Game.villages[v].lon), float(Game.villages[v].lat)), "village", v))
	map.party_clicked.connect(func(id):
		var tp = World.find(int(id))
		if tp != null:
			_go_to(World.pos_of(tp), "party", int(id)))
	map.ground_clicked.connect(func(ll): _go_to(ll, "", null))

	var side := PanelContainer.new()
	side_panel = side
	side.position = Vector2(1200, 10)
	side.size = Vector2(390, 880)
	side.add_theme_stylebox_override("panel", _panel_style(Color(0.1, 0.08, 0.06, 0.93)))
	add_child(side)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true      # 手柄把焦点移到看不见的按钮上时，面板跟着滚过去
	side.clip_contents = true
	side.add_child(scroll)
	side_scroll = scroll
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 8)
	scroll.add_child(vb)
	date_lbl = _label(vb, 26, Color("#ffd98a"))
	me_lbl = _label(vb, 17)
	vb.add_child(HSeparator.new())
	city_lbl = _label(vb, 16, Color("#e8dcc0"))
	vb.add_child(HSeparator.new())
	hint_lbl = _label(vb, 15, Color("#ffe08a"))
	actions = VBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	vb.add_child(actions)
	side_actions = actions
	side_hint = hint_lbl
	side_scr = side_scroll

	legend = RichTextLabel.new()
	legend.bbcode_enabled = true
	legend.position = Vector2(10, 10)
	legend.size = Vector2(200, 340)
	legend.fit_content = true
	legend.scroll_active = false
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.add_theme_font_size_override("normal_font_size", 15)
	legend.add_theme_stylebox_override("normal", _panel_style(Color(0.1, 0.08, 0.06, 0.8)))
	add_child(legend)
	var logp := PanelContainer.new()
	logp.position = Vector2(10, 716)
	logp.size = Vector2(470, 174)
	logp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logp.add_theme_stylebox_override("panel", _panel_style(Color(0, 0, 0, 0.55)))
	add_child(logp)
	log_lbl = _label(logp, 14, Color("#f0e6d0"))
	log_lbl.custom_minimum_size = Vector2(300, 0)
	log_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	# 行军时屏幕底下的一条：日子、军资、队伍，和几个常用的页面
	prompt_lbl = Label.new()
	prompt_lbl.position = Vector2(490, 772)
	prompt_lbl.size = Vector2(1100, 60)
	prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_lbl.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	prompt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prompt_lbl.add_theme_font_size_override("font_size", 20)
	prompt_lbl.add_theme_color_override("font_color", Color("#ffe9b0"))
	prompt_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	prompt_lbl.add_theme_constant_override("outline_size", 6)
	add_child(prompt_lbl)
	bar = PanelContainer.new()
	bar.position = Vector2(490, 838)
	bar.size = Vector2(1100, 52)
	var bsb := _panel_style(Color(0.1, 0.08, 0.06, 0.93))
	bsb.set_content_margin_all(6)
	bar.add_theme_stylebox_override("panel", bsb)
	add_child(bar)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	bar.add_child(hb)
	bar_info = Label.new()
	bar_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_info.add_theme_font_size_override("font_size", 17)
	bar_info.add_theme_color_override("font_color", Color("#ffd98a"))
	bar_info.clip_text = true
	hb.add_child(bar_info)
	for spec in [["人物 C", "char"], ["行囊 I", "bag"], ["部曲 P", "party"], ["收支 B", "econ"], ["俘虏", "prisoners"], ["将领 K", "court"], ["外交 L", "diplo"], ["扎营 T", "camp"], ["形势 M", "world"], ["系统", "saves"]]:
		var bb := Button.new()
		bb.text = Lang.fix(Lang.t(str(spec[0])))
		bb.custom_minimum_size = Vector2(84, 38)
		bb.focus_mode = Control.FOCUS_NONE
		var md: String = spec[1]
		bb.set_meta("mode", md)
		bb.pressed.connect(func(): _open_page(md))
		hb.add_child(bb)


# 左栏里对所选那一项的操作
func _sel_btn(text: String, cb: Callable, enabled := true) -> Button:
	var b := _btn(text, cb, enabled)
	b.reparent(win_acts)
	return b


# 表格的一行：cells = [[文字, 宽, 颜色?], …]；cb 为空就是表头
func _trow(cells: Array, cb := Callable(), sel := false) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(0, 38)
	b.toggle_mode = true
	b.button_pressed = sel
	b.clip_contents = true
	if not cb.is_valid():
		b.disabled = true
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 28)
	else:
		b.pressed.connect(cb)
	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 6)
	b.add_child(hb)
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 12
	for c in cells:
		var l := Label.new()
		l.text = Lang.fix(str(c[0]))
		l.custom_minimum_size = Vector2(float(c[1]), 0)
		l.clip_text = true
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.size_flags_vertical = Control.SIZE_EXPAND_FILL
		l.add_theme_font_size_override("font_size", 15 if not cb.is_valid() else 17)
		l.add_theme_color_override("font_color", c[2] if c.size() > 2 else (Color("#b8ad98") if not cb.is_valid() else Color("#f0e6d0")))
		hb.add_child(l)
	actions.add_child(b)
	if cb.is_valid() and (first_btn == null or sel):
		first_btn = b
	return b


func _bar_text() -> String:
	var p: Dictionary = Game.player
	var wn: int = Game.wounded_size()
	return Lang.fix(Lang.t("%s　金 %d　兵 %d/%d%s　士气 %d　粮 %d 天　%d 级%s") % [Game.date_text(), int(p.gold), Game.squad_size(), Game.squad_cap(),
		(Lang.t("（伤 %d）") % wn) if wn > 0 else "", Game.morale(), mini(999, Game.food_days()), Game.plv(), Lang.t("★") if int(p.get("ap", 0)) + int(p.get("sp", 0)) > 0 else ""])


func _open_page(md: String) -> void:
	if msg_overlay != null or start_overlay != null or not Game.player.started:
		return
	kill_confirm = ""
	break_confirm = ""
	if md == "saves":
		sel_slot = Game.slot
		del_confirm = 0
	_set_mode(md)


# 点地图：往那儿走。点在城、村、队伍上，走到了就进去 / 搭话
func _go_to(ll: Vector2, kind: String, id) -> void:
	if msg_overlay != null or start_overlay != null or not _travelling():
		return
	dest = ll
	dest_kind = kind
	dest_id = id
	map.set_dest(ll)


func _stop_dest() -> void:
	dest = null
	dest_kind = ""
	dest_id = null
	map.set_dest(null)


func _btn(text: String, cb: Callable, enabled := true) -> Button:
	var b := Button.new()
	b.text = Lang.fix(text)
	b.disabled = not enabled
	b.custom_minimum_size = Vector2(0, 36)
	# 字多就折行，不把面板撑出窗口（中文没有空格，按字折；英文按词折）
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if Lang.en() else TextServer.AUTOWRAP_ARBITRARY
	if Lang.en():
		b.add_theme_font_size_override("font_size", 16)
	b.pressed.connect(func(): Game.plog("btn", {"t": text.substr(0, 40), "mode": mode}))
	b.pressed.connect(cb)
	actions.add_child(b)
	if first_btn == null and enabled:
		first_btn = b
	return b


func _do(result: String) -> void:
	mode = ""
	if result != "":
		Game.plog("result", {"t": result.replace("\n", " ").substr(0, 80)})
	if result != "":
		Game.notices.append(result)
	refresh()


# 这一页的内容该填到哪里：窗口，还是右侧面板
func _win_key() -> String:
	if mode == "" and Game.player.started and Game.player.get("in_city", false):
		return "city"
	return mode if (WIN_MODES.has(mode) and mode != "city") else ""


func _route_lists() -> void:
	if _win_key() == "":
		if list_win != null:
			list_win.queue_free()
			list_win = null
			face_view = null
			face_model = null
		actions = side_actions
		hint_lbl = side_hint
		side_scroll = side_scr
		return
	if list_win == null:
		list_win = ColorRect.new()
		(list_win as ColorRect).color = Color(0, 0, 0, 0.55)
		add_child(list_win)
		list_win.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		var pc := PanelContainer.new()
		pc.add_theme_stylebox_override("panel", _panel_style(Color(0.11, 0.085, 0.06, 0.985)))
		pc.position = Vector2(240, 60)
		pc.size = Vector2(1120, 780)
		list_win.add_child(pc)
		var vb := VBoxContainer.new()
		vb.add_theme_constant_override("separation", 10)
		pc.add_child(vb)
		var head := HBoxContainer.new()
		vb.add_child(head)
		win_title = _label(head, 28, Color("#ffd98a"))
		win_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cb := Button.new()
		cb.text = Lang.fix(Lang.t("关闭　（Esc）"))
		cb.custom_minimum_size = Vector2(150, 38)
		cb.focus_mode = Control.FOCUS_NONE
		cb.pressed.connect(_back)
		head.add_child(cb)
		vb.add_child(HSeparator.new())
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 24)
		hb.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vb.add_child(hb)
		# 左栏：上面的画像和说明多了就上下滚，底下的按钮始终露在外头
		var lcol := VBoxContainer.new()
		lcol.custom_minimum_size = Vector2(456, 640)
		lcol.add_theme_constant_override("separation", 10)
		hb.add_child(lcol)
		var lsc := ScrollContainer.new()
		lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		lsc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lcol.add_child(lsc)
		win_left = VBoxContainer.new()
		win_left.custom_minimum_size = Vector2(440, 0)
		win_left.add_theme_constant_override("separation", 12)
		lsc.add_child(win_left)
		win_pic = CenterContainer.new()
		win_left.add_child(win_pic)
		var wh := _label(win_left, 17, Color("#ffe9b0"))
		wh.custom_minimum_size = Vector2(430, 0)
		win_acts = VBoxContainer.new()
		win_acts.add_theme_constant_override("separation", 6)
		lcol.add_child(win_acts)
		var sc := ScrollContainer.new()
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.follow_focus = true
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.custom_minimum_size = Vector2(600, 640)
		hb.add_child(sc)
		var wa := VBoxContainer.new()
		wa.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wa.add_theme_constant_override("separation", 6)
		sc.add_child(wa)
		list_win.set_meta("actions", wa)
		list_win.set_meta("hint", wh)
		list_win.set_meta("scroll", sc)
		for c in side_actions.get_children():
			c.queue_free()
		side_hint.text = Lang.fix(Lang.t("（窗口已打开：Esc 关闭）"))
	for c in win_pic.get_children():
		c.queue_free()
	for c in win_acts.get_children():
		c.queue_free()
	actions = list_win.get_meta("actions")
	hint_lbl = list_win.get_meta("hint")
	side_scroll = list_win.get_meta("scroll")
	if _win_key() == "city":
		var pl: Dictionary = Game.player
		win_title.text = Lang.fix(str(pl.village) if Game.in_village() else Lang.t("%s　·　%s") % [str(pl.city), Game.fname(str(Game.cities[pl.city].f))])
	else:
		win_title.text = Lang.fix(Lang.t(str(WIN_MODES[mode])))


func _set_mode(m: String) -> void:
	if m != mode:
		Game.plog("mode", {"to": m, "from": mode})
	if mode == "spoils" and m != "spoils":      # 离开战场：没带走的留在原地
		Game.spoils_done()
	if m == "":
		Game.trade_caravan = -1
	if m == "" and Game.town_return:      # 从城里的铺子进来的：办完事回到街上
		Game.town_return = false
		Game.save_game()
		get_tree().change_scene_to_file("res://scenes/Town.tscn")
		return
	mode = m
	refresh()


# 装备、市集、货物都在同一个窗口里，各占一页
func _open_win() -> void:
	var p: Dictionary = Game.player
	var avail: Array = ["char", "inv"]
	var inside: bool = p.get("in_city", false)
	if inside and not Game.in_village() and Game.trade_caravan < 0:
		avail.append("shop")
	if inside or Game.trade_caravan >= 0:
		avail.append("trade")
	avail.append("squad")
	avail.append("econ")
	avail.append("pris")
	if mode == "spoils":
		avail = ["spoils", "char", "inv", "squad", "pris"]
	if inv_win == null:
		inv_win = load("res://scripts/InvWindow.gd").new()
		add_child(inv_win)
		inv_win.closed.connect(func(): _set_mode(""))
	if win_mode != mode:
		win_mode = mode
		inv_win.open(str(INV_MODES[mode]), avail)
	else:
		inv_win.tabs_avail = avail
		inv_win.refresh()
	hint_lbl.text = Lang.fix(Lang.t("数字键换页，方向键选格子，回车确定，Esc 关闭。\n手柄：十字键选格子，A 确定，B 关闭。"))
	_btn(Lang.t("关闭"), func(): _set_mode("")).focus_mode = Control.FOCUS_NONE


func _go_town() -> void:
	Game.save_game()
	get_tree().change_scene_to_file("res://scenes/Town.tscn")


func refresh() -> void:
	var p: Dictionary = Game.player
	_route_lists()
	# 行囊、将领这类长列表：点完按钮后停在原来的位置，不跳回顶上
	var scroll_to := side_scroll.scroll_vertical if (keep_scroll == -2 and mode != "") else 0
	keep_scroll = -1
	date_lbl.add_theme_font_size_override("font_size", 21 if Lang.en() else 26)
	date_lbl.text = Lang.fix("%s　%s" % [Lang.t(str(Game.era.label)), Game.date_text()])
	if p.started:
		var next := ""
		if not Game.is_lord() and not Game.is_gov() and int(p.rank) < DB.RANKS.size() - 1:
			next = " / %d" % int(DB.RANKS[int(p.rank) + 1][1])
		me_lbl.text = Lang.t("%s　【%s】\n所属：%s　　所在：%s\n功勋 %d%s　　斩获 %d\n武力 %d　体力 %d　军资 %d") % [
			p.name, Game.rank_name(), Game.fname(p.f), p.city,
			int(p.merit), next, int(p.kills),
			int(p.war), int(p.hp), int(p.gold)]
		me_lbl.text = Lang.fix(me_lbl.text)
		var eq: Dictionary = p.eq
		me_lbl.text += Lang.fix(Lang.t("\n随身 %s\n盔 %s　甲 %s　胫 %s　骑 %s") % [Game.hand_names(), Game.item_name(str(eq.get("head", ""))), Game.item_name(str(eq.armor)), Game.item_name(str(eq.get("boots", ""))), Game.item_name(str(eq.horse))])
		me_lbl.text += Lang.fix(Lang.t("\n统率 %d　随军 %d / %d") % [int(p.get("lead", 10)), Game.squad_size(), Game.squad_cap()])
		if Game.my_lord() != "":
			me_lbl.text += Lang.fix(Lang.t("\n主公 %s：%s（%d）") % [Game.my_lord(), Game.bond_name(Game.bond(Game.my_lord())), Game.bond(Game.my_lord())])
		if Game.summon_text() != "":
			me_lbl.text += "\n" + Lang.fix(Game.summon_text())
	else:
		me_lbl.text = Lang.fix(Lang.t("一介布衣，尚未从军。"))

	if selected != "" and Game.cities.has(selected):
		var ci = Game.cities[selected]
		var gs: Array = Game.city_gens(selected)
		var gl := ""
		for g in gs:
			var tag := Lang.t("（君主）") if g == Game.lord_of(ci.f) else ""
			gl += Lang.t("\n　%s%s　武%d 统%d") % [g, tag, int(Game.gens[g].war), int(Game.gens[g].lead)]
		if selected == p.city and Game.is_lord() and ci.f == "player":
			gl = Lang.t("\n　%s（君主·你）") % p.name + gl
		if gl == "":
			gl = Lang.t("\n　（无名守将）")
		city_lbl.text = Lang.t("【%s】　%s%s\n兵力 %d　%s（训练 %.1f）\n将领：%s\n通往：%s") % [
			selected, Game.fname(ci.f) + (Lang.t("军") if ci.f != "" else "") + (Lang.t("（盟友）") if Game.allied(str(ci.f)) else ""), Lang.t("　★国都") if Game.is_capital(selected) else "",
			int(ci.troops), Game.vet_name(Game.vet(selected)), Game.vet(selected), gl, "、".join(Game.adj[selected])]
		city_lbl.text = Lang.fix(city_lbl.text)
	else:
		city_lbl.text = Lang.fix(Lang.t("点击地图上的城池查看详情。\n滚轮缩放，按住拖动。"))

	var trav: bool = _travelling()
	side_panel.visible = not p.started or ["attack", "transfer", "capital", "post"].has(mode)
	bar.visible = p.started and (trav or mode != "" or p.get("in_city", false))
	prompt_lbl.visible = trav
	if p.started:
		bar_info.text = _bar_text()
		for bb in bar.get_child(0).get_children():
			if bb is Button:
				bb.visible = Game.is_lord() or not ["court", "diplo"].has(str(bb.get_meta("mode")))
	for c in actions.get_children():
		c.queue_free()
	first_btn = null
	if not INV_MODES.has(mode) and inv_win != null:
		inv_win.queue_free()
		inv_win = null
		win_mode = ""
	if mode != "face" and face_view != null:
		if is_instance_valid(face_view):
			face_view.queue_free()
		face_view = null
		face_model = null
	map.targets = []
	hint_lbl.text = Lang.fix("")
	if not p.started:
		hint_lbl.text = Lang.fix(Lang.t("在地图上点一座城作为起点。\n投军：从行伍做起，随本国大军征战，积功升迁。\n在野：带着几名同乡自由闯荡，剿匪扬名，日后择主而事。\n滚轮缩小、按住拖动：往西还有西域、天竺、波斯，直到地中海。"))
		if selected != "":
			_btn(Lang.t("在【%s】投军（%s军）") % [selected, Game.fname(Game.cities[selected].f)], func(): _begin(Game.enlist(selected)))
			_btn(Lang.t("以在野之身从【%s】出发") % selected, func(): _begin(Game.begin_at(selected)))
	elif INV_MODES.has(mode):
		_open_win()
	elif mode == "saves":
		_build_saves()
	elif mode == "hire":
		_build_hire()
	elif mode == "tavern":
		_build_tavern()
	elif mode == "arena":
		_build_arena()
	elif mode == "face":
		_build_face()
	elif mode == "court":
		_build_court()
	elif mode == "peers":
		_build_peers()
	elif mode == "world":
		_build_world()
	elif mode == "camp":
		_build_camp()
	elif mode == "diplo":
		_build_diplo()
	elif mode == "capital":
		var cur: String = Game.capital_of("player")
		for n in Game.capital_choices("player"):
			if n != cur:
				map.targets.append(n)
		hint_lbl.text = Lang.fix(Lang.t("现在的国都：%s。\n国都只能设在你最大的城池里，迁都耗时五天，你也随之移驾。\n国都若被攻破，还有一场殿堂之战可以翻盘。") % cur)
		if map.targets.is_empty():
			hint_lbl.text += Lang.fix(Lang.t("\n（没有别的城可选：最大的城只有%s）") % cur)
		for n in map.targets:
			_btn(Lang.t("迁都【%s】　%s 兵%d") % [n, ["", Lang.t("小城"), Lang.t("中城"), Lang.t("大城")][int(Game.cities[n].size)], int(Game.cities[n].troops)], _on_city.bind(n))
		_btn(Lang.t("取消"), func(): _set_mode(""))
	elif mode == "post":
		if post_mode == "lfoe" or post_mode == "laim":
			var plg: Dictionary = Game.my_legion(pick_legion)
			if plg.is_empty():
				_set_mode.call_deferred("court")
			elif post_mode == "lfoe":
				hint_lbl.text = Lang.fix(Lang.t("%s现在讨伐%s。改讨哪一家？\n只能选正与你交战、且与你接壤的；驻地够不着就移到挨着它的边城去。出征途中不能改令。") % [Game.legion_name(plg), Game.fname(str(plg.foe))])
				_btn(Lang.t("取消　（Esc）"), func(): _set_mode("court"))
				for fo in Game.wars_of("player"):
					if fo == str(plg.foe) or not Game.factions.has(fo):
						continue
					var ok: bool = not Game.legion_bases(fo).is_empty()
					_btn((Lang.t("讨伐%s　（%d 城）") % [Game.fname(fo), Game.faction_cities(fo).size()]) + ("" if ok else Lang.t("　不接壤")), func():
						mode = "court"
						_court_keep(Game.act_legion_foe(pick_legion, fo)), ok)
			else:
				hint_lbl.text = Lang.fix(Lang.t("在地图上点一座%s的城（亮圈的），%s就专攻这一座。\n只能选挨着你地盘的；驻地不挨着就先移过去。城一易手，军团又自行择敌。") % [Game.fname(str(plg.foe)), Game.legion_name(plg)])
				_btn(Lang.t("取消　（Esc）"), func(): _set_mode("court"))
				for n in Game.legion_aims(str(plg.foe)):
					map.targets.append(n)
					if map.targets.size() > 8:
						continue
					_btn(Lang.t("主攻【%s】　兵%d") % [n, int(Game.cities[n].troops)], _on_city.bind(n))
		elif not Game.is_lord() or not Game.gens.has(sel_gen) or Game.gens[sel_gen].f != "player":
			_set_mode.call_deferred("court")
		elif post_mode == "legion2":
			hint_lbl.text = Lang.fix(Lang.t("%s为帅，自【%s】出兵。\n这里挨着不止一家敌国——讨伐哪一家？") % [sel_gen, legion_base])
			_btn(Lang.t("取消　（Esc）"), func(): _set_mode("court"))
			for fo in Game.legion_foes(legion_base):
				_btn(Lang.t("讨伐%s　（%d 城）") % [Game.fname(fo), Game.faction_cities(fo).size()], func():
					mode = "court"
					_court_keep(Game.act_legion_form(sel_gen, legion_base, fo)))
		elif post_mode == "legion":
			hint_lbl.text = Lang.fix(Lang.t("在地图上点一座边城（亮圈的），%s就以此为驻地组建军团。\n只能选挨着交战之敌的己方城。军团带走驻地六成半的守军，自己找仗打；军资不够会向你请饷。") % sel_gen)
			_btn(Lang.t("取消　（Esc）"), func(): _set_mode("court"))
			for n in Game.legion_bases():
				map.targets.append(n)
				if map.targets.size() > 6:
					continue
				var fs: Array = Game.legion_foes(n).map(func(x): return Game.fname(x))
				_btn(Lang.t("【%s】兵%d　邻%s") % [n, int(Game.cities[n].troops), "、".join(fs)], _on_city.bind(n))
		else:
			var at: String = Game.gens[sel_gen].city
			var gm: bool = post_mode == "gov"
			var rows: Array = []
			for n in Game.cities:
				if Game.cities[n].f == "player":
					var eta: int = Game.post_days(at, n)
					if eta >= 0 and not (gm and Game.gov_of(n) == sel_gen):
						rows.append([eta, n])
			rows.sort_custom(func(a, b): return a[0] < b[0])
			hint_lbl.text = Lang.fix(Lang.t("在地图上点你的一座城（亮圈的），令%s前往%s。\n%s现于%s，带着部曲沿己方城池在地图上行军，到了自动上任；路上可能被敌军、山贼截击。可拖动、缩放地图。") % [sel_gen, Lang.t("就任太守") if gm else Lang.t("驻守"), sel_gen, at])
			if rows.size() > 6:
				hint_lbl.text += Lang.fix(Lang.t("\n下面只列最近的 6 座，其余 %d 座请在地图上点。") % (rows.size() - 6))
			_btn(Lang.t("取消　（Esc）"), func(): _set_mode("court"))      # 放最上面：城多时列表会顶出屏幕
			for r in rows:
				var n: String = r[1]
				map.targets.append(n)
				if map.targets.size() > 6:      # 城多了右栏放不下：远的只在地图上选
					continue
				var gv: String = Game.gov_of(n)
				_btn(Lang.t("【%s】兵%d 邻敌%d%s　%s") % [n, int(Game.cities[n].troops), Game.city_threat(n), (" ★" + gv) if gv != "" else "",
					Lang.t("本城") if r[0] == 0 else Lang.t("约 %d 天") % r[0]], _on_city.bind(n))
	elif mode != "":
		var c: String = p.city
		for n in Game.adj[c]:
			var own: bool = Game.cities[n].f == p.f
			if mode == "attack" and not own:
				map.targets.append(n)
			elif mode == "transfer" and own:
				map.targets.append(n)
		hint_lbl.text = Lang.fix({"attack": Lang.t("遣将：由城中将领带兵去打，大军在地图上行军，到了按兵力、统率、训练度结算。\n太守还可在“将领与俘虏”中令其伺机进取，自己找仗打。") if Game.is_lord() else Lang.t("向本城主将请战：准了就由主将发兵，你出城随军同去。\n没开战的邻国打不得——可以进言劝主公宣战（一个月一次）。"),
			"transfer": Lang.t("点击相邻的己方城池，调去一半兵力。")}[mode])
		if map.targets.is_empty():
			hint_lbl.text += Lang.fix(Lang.t("\n（没有可选的城池）"))
		for n in map.targets:
			var ally_tag := Lang.t("·盟友") if Game.allied(str(Game.cities[n].f)) else ""
			if mode == "transfer":
				_btn(Lang.t("%s【%s】　%s%s 兵%d") % [Lang.t("调兵至"), n, Game.fname(Game.cities[n].f), ally_tag, int(Game.cities[n].troops)], _on_city.bind(n))
			elif Game.is_lord():
				var ld: Array = Game.dispatch_gens(c)
				_btn(Lang.t("遣%s攻【%s】　%s 兵%d（%s）") % [ld[0] if not ld.is_empty() else Lang.t("将"), n, Game.fname(Game.cities[n].f) + ally_tag, int(Game.cities[n].troops),
					Game.odds_text(Game.odds(c, n, ld))], _on_city.bind(n), not ld.is_empty() and ally_tag == "")
			elif Game.factions.has(str(Game.cities[n].f)) and not Game.at_war(str(p.f), str(Game.cities[n].f)):
				var uf := str(Game.cities[n].f)
				var uc: float = Game.urge_chance(uf)
				_btn(Lang.t("【%s】属%s，两家未开战——进言：劝主公向%s宣战　（%s，约 %d%%）") % [n, Game.fname(uf), Game.fname(uf), Game.chance_text(uc), roundi(uc * 100)], func(): _do(Game.act_urge_war(uf)), uc > 0.0)
			else:
				_btn(Lang.t("请战：进攻【%s】　%s 兵%d") % [n, Game.fname(Game.cities[n].f), int(Game.cities[n].troops)], _on_city.bind(n))
		if mode == "attack" and Game.is_lord() and Game.dispatch_gens(c).is_empty():
			hint_lbl.text += Lang.fix(Lang.t("\n（此城没有忠诚 40 以上的将领，无人可遣。）"))
		_btn(Lang.t("取消"), func(): _set_mode(""))
	elif not p.get("in_city", false):
		_build_travel()
	else:
		selected = p.city
		_build_city()
		if not Game.in_village():      # 城镇菜单的左边：这座城的情形
			hint_lbl.text = city_lbl.text + "\n\n" + hint_lbl.text

	var n_show := 7
	var all_lines: Array = Game.log_lines
	if Lang.en():
		all_lines = all_lines.filter(func(x): return not Lang.is_chinese_sentence(str(x)))
	var lines: Array = all_lines.slice(maxi(0, all_lines.size() - n_show))
	log_lbl.text = Lang.fix("\n".join(lines))
	map.selected = selected
	map.block_tip = _win_key() != "" or INV_MODES.has(mode) or msg_overlay != null
	map.queue_redraw()
	# 天下大势：各家城数
	var counts := {}
	for c in Game.cities:
		counts[Game.cities[c].f] = int(counts.get(Game.cities[c].f, 0)) + 1
	var fs: Array = counts.keys()
	fs.sort_custom(func(a, b): return counts[a] > counts[b])
	var lg := "[center][color=#ffd98a]%s[/color][/center]\n" % Lang.t("天下大势")
	for f in fs.slice(0, 12):
		lg += "[color=#%s]■[/color] %s  [color=#b8ad98]%d[/color]\n" % [Game.fcolor(f).to_html(false), Lang.fix(Game.fname(f)), counts[f]]
	if fs.size() > 12:
		lg += "[color=#8a8070]%s[/color]" % (Lang.t("…… 另有 %d 家") % (fs.size() - 12))
	legend.text = lg
	_focus_actions.call_deferred()
	if scroll_to > 0:
		_restore_scroll.call_deferred(scroll_to)
	_pump.call_deferred()


# 将领与俘虏：先点人，再选怎么办
func _build_court() -> void:
	var mine: Array = Game.my_gens()
	var caps: Array = Game.my_captives()
	var free: Array = Game.my_free_agents()
	if sel_gen == "" or not Game.gens.has(sel_gen) or not (mine.has(sel_gen) or caps.has(sel_gen) or free.has(sel_gen)):
		sel_gen = ""
	var flg: Dictionary = Game.my_legion(court_legion)
	if flg.is_empty():
		court_legion = -1
	var txt := Lang.t("府库 %d 金　月入 %d\n（小城 90、中城 150、大城 230，国都另加 60）") % [int(Game.player.gold), Game.income()]
	if sel_gen != "":
		var gg: Dictionary = Game.gens[sel_gen]
		var tr: Array = DB.TRAITS[Game.trait_of(sel_gen)]
		txt += Lang.t("\n\n【%s】武 %d　统 %d　现于%s\n性格 %s：%s") % [sel_gen, int(gg.war), int(gg.lead), gg.city, tr[0], Lang.t(str(tr[1]))]
		if mine.has(sel_gen):
			txt += Lang.t("\n%s\n忠诚 %d（无人过问会滑向 %d）") % [Game.role_text(sel_gen), int(gg.get("loy", 50)), Game.loyalty_floor(sel_gen)]
			if Game.is_gov_gen(sel_gen) and Game.cities.has(str(gg.gov)):
				var pc: float = Game.city_pressure(str(gg.gov))
				txt += Lang.t("\n%s守军 %d，邻敌能来 %d 人——防务%s；每月截本城税 %d%% 募兵") % [str(gg.gov), int(Game.cities[str(gg.gov)].troops), Game.city_threat(str(gg.gov)),
					Lang.t("太平") if pc < 0.8 else (Lang.t("吃紧") if pc < 1.3 else Lang.t("危急")), roundi((0.2 if pc < 0.8 else (0.5 if pc < 1.3 else 0.8)) * Game.gov_zeal(sel_gen) * 100)]
			txt += Lang.t("\n封地：%s") % ("、".join(Game.fiefs_of(sel_gen)) if not Game.fiefs_of(sel_gen).is_empty() else Lang.t("无"))
			if not Game.legion_of(sel_gen).is_empty():
				txt += "\n" + Game.legion_text(Game.legion_of(sel_gen))
			if int(gg.get("loy", 50)) < 30:
				txt += Lang.t("\n⚠ 忠诚过低，随时可能出走。")
		else:
			var p0: float = Game.recruit_chance(sel_gen, false)
			var p1: float = Game.recruit_chance(sel_gen, true)
			txt += Lang.t("\n招降：%s（约 %d%%）　重金：%s（约 %d%%）\n招募金谈成才付，没谈成不花钱。") % [Game.chance_text(p0), roundi(p0 * 100), Game.chance_text(p1), roundi(p1 * 100)]
	elif not flg.is_empty():
		txt += "\n\n" + Game.legion_text(flg) + Lang.t("\n\n下面只列这个军团的将领，帅在最前；“所在”一栏是各人眼下在哪。再点一次军团就看回全体。")
	else:
		txt += Lang.t("\n\n点一个人物查看详情。\n太守（★）留守本城，按防务压力截本城的税自己募兵，顶不住会上书求援；肯出几分力看忠诚。令其“伺机进取”后见有胜算会自己出兵；其余将领自己行动：或赶来随驾、与你一同出征，或去守边。\n忠诚每月向各人的底线滑落 1 点，打胜仗 +3，赏赐立升；低于 25 可能出走。")
	post_mode = ""
	hint_lbl.text = Lang.fix(txt)
	var focus_btn: Button = null
	if sel_gen != "":
		var sg: Dictionary = Game.gens[sel_gen]
		var pf := str(sg.f) if str(sg.f) != "" else str(sg.get("from", ""))
		win_pic.add_child(_portrait(Vector2(300, 330), sel_gen, Game.fcolor(pf) if pf != "" else Color("#8a8a8a"), "general", "none"))
	var low: Array = mine.filter(func(x): return int(Game.gens[x].get("loy", 50)) < 50)
	var gold := int(Game.player.gold)
	if not mine.is_empty():
		_btn(Lang.t("赏忠诚低于 50 的（%d 人 · %d 金）") % [low.size(), low.size() * 50], func(): _gift_many(low), not low.is_empty() and gold >= low.size() * 50)
		var needy: Array = mine.filter(func(x): return int(Game.gens[x].get("loy", 50)) < 100)      # 忠诚已满的不算
		var skipped: int = mine.size() - needy.size()
		_btn(Lang.t("赏全体（%d 人 · %d 金%s）") % [needy.size(), needy.size() * 50, Lang.t(" · %d 人已满") % skipped if skipped > 0 else ""],
			func(): _gift_many(needy), not needy.is_empty() and gold >= needy.size() * 50)
	# 军团一栏：点哪个军团，下面就只列它的将领
	for lg0 in Game.my_legions():
		var lid0 := int(lg0.id)
		var on: bool = lid0 == court_legion
		_btn(("▼ " if on else "▶ ") + Lang.t("%s　讨伐%s　驻%s　将领 %d 员　军资 %d 金") % [Game.legion_name(lg0), Game.fname(str(lg0.foe)), str(lg0.base), lg0.gens.size(), int(lg0.gold)], func():
			court_legion = -1 if on else lid0
			sel_gen = ""
			refresh())
	var shown: Array = mine
	if not flg.is_empty():
		shown = mine.filter(func(x): return flg.gens.has(x))
		shown.sort_custom(func(x, y): return int(x == str(flg.leader)) > int(y == str(flg.leader)))
	_trow([[Lang.t("姓名"), 130], [Lang.t("武"), 44], [Lang.t("统"), 44], [Lang.t("部曲"), 64], [Lang.t("性格"), 80], [Lang.t("忠诚"), 60], [Lang.t("所在 / 职分"), 190]])
	for g in shown:
		var loy := int(Game.gens[g].get("loy", 50))
		var where := ("★" + str(Game.gens[g].gov) + (Lang.t("·进取") if Game.gens[g].get("agg", false) else "")) if Game.is_gov_gen(g) else (Lang.t("随驾") if Game.is_follower(g) else str(Game.gens[g].city))
		if Game.gens[g].has("tax"):
			var tp = Game.road_party(g)
			where = Lang.t("收税") + ("→" + str(tp.vill) if tp != null and str(tp.get("vill", "")) != "" else "·" + str(Game.gens[g].city))
		elif Game.gens[g].has("convoy"):
			where = Lang.t("调兵") + (("→" + str(Game.gens[g].convoy.to)) if str(Game.gens[g].convoy.to) != "" else Lang.t("·待命"))
		elif Game.gens[g].has("post"):
			where = str(Game.gens[g].city) + "→" + str(Game.gens[g].post.to)
		elif not Game.legion_of(g).is_empty():
			where = Game.legion_name(Game.legion_of(g)) + "·" + str(Game.gens[g].city)
		elif not flg.is_empty():
			where = Lang.t("离队·") + where
		elif str(Game.gens[g].get("hold", "")) != "":
			where = Lang.t("驻守") + str(Game.gens[g].city)
		var lc := Color("#ff8a7a") if loy < 30 else (Color("#ffe08a") if loy < 50 else Color("#b8e6a0"))
		var rb := _trow([[g, 130], [str(int(Game.gens[g].war)), 44], [str(int(Game.gens[g].lead)), 44], [str(Game.gen_men(g)), 64], [Game.trait_name(g), 80], [str(loy), 60, lc], [where, 190]], _pick_gen.bind(g), g == sel_gen)
		if g == sel_gen:
			focus_btn = rb
	for g in (caps + free) if flg.is_empty() else []:
		var tag := Lang.t("〔俘〕") if caps.has(g) else Lang.t("〔在野〕")
		var cc := Color("#c8b8ff") if caps.has(g) else Color("#b8d8ff")
		var rb2 := _trow([[g, 130, cc], [str(int(Game.gens[g].war)), 44], [str(int(Game.gens[g].lead)), 44], [Game.trait_name(g), 80], ["—", 60], [tag + str(Game.gens[g].city), 200, cc]], _pick_gen.bind(g), g == sel_gen)
		if g == sel_gen:
			focus_btn = rb2
	if mine.is_empty() and caps.is_empty() and free.is_empty():
		_trow([[Lang.t("（麾下还没有将领，也没有待发落的人。）"), 600]])
	if sel_gen == "" and not flg.is_empty():
		_legion_btns(flg, gold)
	if sel_gen != "":
		var g: String = sel_gen
		if mine.has(g):
			var here: String = Game.gens[g].city
			_sel_btn(Lang.t("赏 50"), _gift_one.bind(g), gold >= 50 and int(Game.gens[g].get("loy", 50)) < 100)
			var pick: String = Game.enfeoff_pick(g)
			_sel_btn((Lang.t("封【%s】给他　（忠诚 +15，此村租税归他）") % pick) if pick != "" else Lang.t("没有直辖的村子可封"), func(): _court_keep(Game.act_enfeoff(g)), pick != "")
			if not Game.fiefs_of(g).is_empty():
				_sel_btn(Lang.t("收回封地【%s】　（忠诚 -25）") % str(Game.fiefs_of(g)[-1]), func(): _court_keep(Game.act_revoke(g)))
			_sel_btn(Lang.t("派往某城驻守…"), func():
				post_mode = "hold"
				_set_mode("post"))
			_sel_btn(Lang.t("派往某城任太守…"), func():
				post_mode = "gov"
				_set_mode("post"))
			if Game.is_gov_gen(g):
				_sel_btn(Lang.t("令其固守（现：伺机进取）") if Game.gens[g].get("agg", false) else Lang.t("令其伺机进取（现：固守）"), func(): _court_keep(Game.act_stance(g)))
				_sel_btn(Lang.t("免去%s太守之职") % Game.gens[g].gov, func(): _court_keep(Game.act_dismiss(g)))
			else:
				var lg: Dictionary = Game.legion_of(g)
				if not lg.is_empty():
					_legion_btns(lg, gold)
				else:
					_sel_btn(Lang.t("诏令组建军团，讨伐敌国…") if not Game.legion_bases().is_empty() else Lang.t("组建军团：眼下没有挨着交战之敌的边城"), func():
						post_mode = "legion"
						_set_mode("post"), not Game.legion_bases().is_empty() and Game.my_legions().size() < Game.legion_cap(Game.faction_cities("player").size()))
					for l2 in Game.my_legions().slice(0, 3):
						var l2id := int(l2.id)
						_sel_btn(Lang.t("编入%s　（驻%s，讨%s）") % [Game.legion_name(l2), str(l2.base), Game.fname(str(l2.foe))], func(): _court_keep(Game.act_legion_join(g, l2id)))
					if Game.gens[g].has("tax"):
						_sel_btn(Lang.t("停止代收村税"), func(): _court_keep(Game.act_taxman_stop(g)))
					else:
						_sel_btn(Lang.t("令其代收村税：收上来的你八他二"), func(): _court_keep(Game.act_taxman(g)))
					if Game.gens[g].has("convoy"):
						_sel_btn(Lang.t("停止调兵　（带着的兵就地入城）"), func(): _court_keep(Game.act_convoy_stop(g)))
					else:
						_sel_btn(Lang.t("令其调兵：自行把内地余兵送往兵力吃亏的边城"), func(): _court_keep(Game.act_convoy(g)))
				if not Game.with_me(g) or Game.is_posted(g):
					_sel_btn(Lang.t("已奉召，正在赶来") if Game.gens[g].get("summon", false) else Lang.t("召到身边"), func(): _court_keep(Game.act_summon(g)), not Game.gens[g].get("summon", false))
		else:
			var tried: bool = int(Game.gens[g].get("tried", Game.NEVER)) == Game.year * 12 + Game.month
			var cost: int = Game.fee(g)
			if tried:
				_sel_btn(Lang.t("本月已谈过，下月再试"), func(): pass, false)
			else:
				_sel_btn(Lang.t("招降　（招募金 %d）") % cost, func(): _court(Game.act_recruit_gen(g, false)), int(Game.player.gold) >= cost)
				_sel_btn(Lang.t("重金招降　（招募金 %d，更易成）") % (cost * 2), func(): _court(Game.act_recruit_gen(g, true)), int(Game.player.gold) >= cost * 2)
			if caps.has(g):
				_sel_btn(Lang.t("释放"), func(): _court(Game.act_release(g)))
				_sel_btn(Lang.t("确认处斩【%s】？再点一次") % g if kill_confirm == g else Lang.t("处斩"), func():
					if kill_confirm != g:
						kill_confirm = g
						refresh()
					else:
						kill_confirm = ""
						_court(Game.act_execute(g)))
	if focus_btn != null:
		first_btn = focus_btn


# 主公与同僚：看交情，同在一城的可以设宴、馈赠
func _build_peers() -> void:
	var list: Array = Game.peers()
	var ld: String = Game.my_lord()
	if not list.has(sel_peer):
		sel_peer = ""
	var txt := Lang.t("主公 %s：%s（%d）　月俸 ×%.1f") % [ld, Game.bond_name(Game.bond(ld)), Game.bond(ld), clampf(1.0 + Game.bond(ld) / 100.0, 0.5, 2.0)]
	if Game.summon_text() != "":
		txt += "\n" + Game.summon_text()
	var mf: Array = Game.my_fiefs()
	var rent := 0
	for fv in mf:
		rent += Game.fief_rent(fv)
	txt += Lang.t("\n封地 %d / %d：%s") % [mf.size(), Game.fief_cap(), (Lang.t("%s（月租共 %d 金）") % ["、".join(mf), rent]) if not mf.is_empty() else Lang.t("无")]
	var foes: Array = Game.wars_of(str(Game.player.f))
	txt += Lang.t("\n本家交战：%s") % ("、".join(foes.map(func(x): return Game.fname(x))) if not foes.is_empty() else Lang.t("无（四境无战事）"))
	if sel_peer != "":
		var gg: Dictionary = Game.gens[sel_peer]
		var tr: Array = DB.TRAITS[Game.trait_of(sel_peer)]
		txt += Lang.t("\n\n【%s】%s　武 %d　统 %d　现于%s\n性格 %s：%s\n交情 %d（%s）") % [sel_peer, Lang.t("（主公）") if sel_peer == ld else "", int(gg.war), int(gg.lead), gg.city, tr[0], Lang.t(str(tr[1])), Game.bond(sel_peer), Game.bond_name(Game.bond(sel_peer))]
		if not Game.peer_here(sel_peer):
			txt += Lang.t("\n（不在此城：设宴、馈赠得当面。）")
	else:
		txt += Lang.t("\n\n交情怎么来：并肩打仗、应主公的征召、升迁、设宴与馈赠。\n抗命不到、挂印而去会掉。\n\n主公的交情：定你的月俸、升迁时拨多少兵、打下城池肯不肯封你太守；跌到 -50 会被逐出。\n同僚的交情：本城主将肯不肯准你请战；你若自立，交情深的跟你走。\n封地：百夫长起可有一块（升迁时主公会封，也可讨封），按繁荣每月交租。")
	hint_lbl.text = Lang.fix(txt)
	if sel_peer != "":
		win_pic.add_child(_portrait(Vector2(300, 330), sel_peer, Game.fcolor(str(Game.player.f)), "general", "none"))
	var focus_btn: Button = null
	_trow([[Lang.t("姓名"), 150], [Lang.t("武"), 44], [Lang.t("统"), 44], [Lang.t("性格"), 80], [Lang.t("交情"), 110], [Lang.t("所在"), 130]])
	for g in list:
		var v: int = Game.bond(g)
		var vc := Color("#ff8a7a") if v <= -15 else (Color("#b8e6a0") if v >= 15 else Color("#f0e6d0"))
		var rb := _trow([[g + (Lang.t("（主公）") if g == ld else ""), 150, Color("#ffd98a") if g == ld else Color("#f0e6d0")], [str(int(Game.gens[g].war)), 44], [str(int(Game.gens[g].lead)), 44], [Game.trait_name(g), 80],
			["%s %d" % [Game.bond_name(v), v], 110, vc], [str(Game.gens[g].city) + (Lang.t("·同城") if Game.peer_here(g) else ""), 130]], func():
				sel_peer = g
				keep_scroll = -2
				refresh(), g == sel_peer)
		if g == sel_peer:
			focus_btn = rb
	if list.is_empty():
		_trow([[Lang.t("（主公 %s 不在名册上，军中也没有别的将领。）") % ld, 600]])
	if sel_peer == "" and Game.overlord(str(Game.player.f)) == "":
		for wf in foes.slice(0, 3):
			var up: float = Game.urge_peace_chance(wf)
			_sel_btn(Lang.t("进言：劝主公与%s罢兵　（%s，约 %d%%）") % [Game.fname(wf), Game.chance_text(up), roundi(up * 100)], func():
				keep_scroll = -2
				_court(Game.act_urge_peace(wf)), up > 0.0 and int(Game.player.get("urge_m", Game.NEVER)) != Game.mstamp())
	if sel_peer != "":
		var g2: String = sel_peer
		var here: bool = Game.peer_here(g2)
		var gold := int(Game.player.gold)
		_sel_btn(Lang.t("设宴款待　（%d 金，一天一回；十天内再请情分减半）") % Game.TREAT_COST, func():
			keep_scroll = -2
			_court(Game.act_treat(g2)), here and gold >= Game.TREAT_COST)
		_sel_btn(Lang.t("送一份厚礼　（%d 金）") % Game.PRESENT_COST, func():
			keep_scroll = -2
			_court(Game.act_present(g2)), here and gold >= Game.PRESENT_COST)
	_sel_btn(Lang.t("向主公讨封　（交情 20 以上，耗 10）"), func():
		keep_scroll = -2
		_court(Game.act_ask_fief()), Game.my_fiefs().size() < Game.fief_cap())
	if focus_btn != null:
		first_btn = focus_btn


# 营中事务：不靠城池的事——在城里、村里、野外扎营都能做。野外过夜有风险：敌军、山贼会摸上来。
func _build_camp() -> void:
	var p: Dictionary = Game.player
	var inside: bool = p.get("in_city", false)
	var where: String = (str(p.village) if Game.in_village() else str(p.city)) if inside else Lang.t("野外扎营")
	hint_lbl.text = Lang.fix(Lang.t("【营中】%s\n体力 %d　武力 %d　统率 %d\n军资 %d　随军 %d / %d（伤 %d）\n士气 %d（%s）　每月军饷 %d 金　粮够 %d 天\n\n这些事不靠城池，哪里都能做，每件花一天。\n在野外扎营，歇一晚只回 %d 体力（城里 30）；一天过去，附近的敌军、山贼可能摸上来。") % [where, int(p.hp), int(p.war), int(p.get("lead", 10)),
		int(p.gold), Game.squad_size(), Game.squad_cap(), Game.wounded_size(), Game.morale(), Game.morale_name(), Game.weekly_wage(), mini(999, Game.food_days()), Game.rest_gain()])
	win_pic.add_child(_portrait(Vector2(300, 330), str(p.name), Game.fcolor(str(p.f)) if str(p.f) != "" else Color("#8a8a8a"), "general", "none"))
	_btn(Lang.t("歇一晚　（1 天　体力 +%d，现 %d）") % [Game.rest_gain(), int(p.hp)], func(): _camp(Game.act_rest()), int(p.hp) < 100)
	_btn(Lang.t("训练武艺　（1 天　武力↑　体力 -15）"), func(): _camp(Game.act_train()))
	_btn(Lang.t("研习兵法　（1 天　统率↑ 能多带兵　体力 -10）"), func(): _camp(Game.act_study()))
	_btn(Lang.t("操练随军　（1 天　每人经验 +5　军资 -20）"), func(): _camp(Game.act_drill()), Game.squad_size() > 0 and int(p.gold) >= 20)
	_btn(Lang.t("犒赏三军　（%d 金　士气 +12，现 %d·%s）") % [Game.feast_cost(), Game.morale(), Game.morale_name()], func(): _camp(Game.act_feast()), Game.squad_size() > 0 and int(p.gold) >= Game.feast_cost())
	_btn(Lang.t("返回"), func(): _set_mode(""))


# 营中办完一件事：有话就弹出来；要是这一天里有人摸上来、或有仗要打，就收起窗口去应付
func _camp(msg: String) -> void:
	if msg != "":
		Game.notices.append(msg)
	if World.encounter != null or Game.pending_battle != null:
		mode = ""
	keep_scroll = -2
	refresh()


# 天下形势：一页看各家的战与和，一页看你与各人的交情
func _build_world() -> void:
	_sel_btn(Lang.t("看【人脉恩怨】") if world_tab == 0 else Lang.t("看【战与和】"), func():
		world_tab = 1 - world_tab
		refresh())
	var mine := str(Game.player.f)
	var focus_btn: Button = null
	if world_tab == 0:
		var fs: Array = []
		for f in Game.factions:
			if not Game.faction_cities(f).is_empty():
				fs.append(f)
		var key := func(f: String) -> int:
			var n: int = Game.faction_cities(f).size()
			if f == mine:
				return 100000
			if mine != "" and Game.at_war(f, mine):
				return 50000 + n
			if mine != "" and (Game.allied(f) or Game.in_truce(f, mine)):
				return 20000 + n
			return n
		fs.sort_custom(func(a, b): return key.call(a) > key.call(b))
		if not fs.has(sel_wf):
			sel_wf = mine if fs.has(mine) else ""
		var n_war := 0
		for f in fs:
			n_war += Game.wars_of(f).size()
		var txt := Lang.t("天下 %d 家，眼下有 %d 处战事。\n各家要宣了战才动刀兵；打久了会议和，停战一年。") % [fs.size(), n_war / 2]
		if mine == "":
			txt += Lang.t("\n你是在野之身，与各家都无战无和。")
		if sel_wf != "":
			var f2: String = sel_wf
			txt += Lang.t("\n\n【%s】%d 城　君主 %s　国都 %s\n与你：%s") % [Game.fname(f2), Game.faction_cities(f2).size(), Game.lord_of(f2) if f2 != "player" else str(Game.player.name), Game.capital_of(f2), str(Game.stance(f2)[0])]
			if Game.overlord(f2) != "":
				txt += Lang.t("\n奉%s为宗主（附属国）") % Game.fname(Game.overlord(f2))
			var vs: Array = Game.vassals(f2)
			if not vs.is_empty():
				txt += Lang.t("\n附属国：%s") % "、".join(vs.map(func(x): return Game.fname(x)))
			if f2 != "player":
				txt += Lang.t("\n兵 %d　府库 %d 金　月入 %d　月饷 %d") % [Game.realm_troops(f2), Game.treasury(f2), Game.realm_income(f2), int(Game.realm_troops(f2) * Game.UPKEEP)]
			var ws: Array = Game.wars_of(f2)
			if ws.is_empty():
				txt += Lang.t("\n四境无战事。")
			for o in ws:
				txt += Lang.t("\n⚔ 与%s交战，已 %d 个月") % [Game.fname(o), Game.mstamp() - int(Game.factions[f2].war[o])]
			for o in Game.factions[f2].get("truce", {}).keys():
				if Game.in_truce(f2, o) and Game.factions.has(o):
					txt += Lang.t("\n与%s停战，还剩 %d 个月") % [Game.fname(o), int(Game.factions[f2].truce[o]) - Game.mstamp()]
			var ld: String = Game.lord_of(f2)
			if f2 != "player":
				win_pic.add_child(_portrait(Vector2(300, 330), ld if ld != "" else Game.fname(f2), Game.fcolor(f2), "general", "none"))
		hint_lbl.text = Lang.fix(txt)
		_trow([[Lang.t("势力"), 140], [Lang.t("君主"), 100], [Lang.t("城"), 44], [Lang.t("与你"), 130], [Lang.t("正与谁交战"), 220]])
		for f in fs:
			var st: Array = Game.stance(f)
			var ws2: Array = Game.wars_of(f).map(func(x): return Game.fname(x))
			var rb := _trow([[Game.fname(f), 140, Game.fcolor(f).lightened(0.35)], [Game.lord_of(f) if f != "player" else str(Game.player.name), 100], [str(Game.faction_cities(f).size()), 44],
				[str(st[0]), 130, st[1]], ["、".join(ws2) if not ws2.is_empty() else "—", 220, Color("#ffb0a0") if not ws2.is_empty() else Color("#8a8070")]], func():
					sel_wf = f
					keep_scroll = -2
					refresh(), f == sel_wf)
			if f == sel_wf:
				focus_btn = rb
	else:
		var ppl: Array = Game.known_people()
		if not ppl.has(sel_wp):
			sel_wp = ""
		var txt2 := Lang.t("与你有过交道的人 %d 位。\n交情怎么变：并肩打仗、应召、设宴馈赠、释放俘虏会涨；抗命、击败对方、劫掠其封地、不辞而别会掉。\n交情影响：主公的俸禄与封赏、主将准不准你请战、招降成不成、你自立时谁跟你走。") % ppl.size()
		if sel_wp != "":
			var gg: Dictionary = Game.gens[sel_wp]
			var tr: Array = DB.TRAITS[Game.trait_of(sel_wp)]
			var gf := str(gg.f)
			txt2 += Lang.t("\n\n【%s】%s　武 %d　统 %d　%s，现于%s\n性格 %s：%s\n交情 %d（%s）") % [sel_wp, Lang.t("（主公）") if sel_wp == Game.my_lord() else "", int(gg.war), int(gg.lead), Game.gen_status(sel_wp), gg.city, tr[0], Lang.t(str(tr[1])), Game.bond(sel_wp), Game.bond_name(Game.bond(sel_wp))]
			var ff: Array = Game.fiefs_of(sel_wp)
			if not ff.is_empty():
				txt2 += Lang.t("\n封地：%s") % "、".join(ff)
			win_pic.add_child(_portrait(Vector2(300, 330), sel_wp, Game.fcolor(gf) if gf != "" else Color("#8a8a8a"), "general", "none"))
		hint_lbl.text = Lang.fix(txt2)
		_trow([[Lang.t("姓名"), 130], [Lang.t("所属"), 200], [Lang.t("与你"), 90], [Lang.t("交情"), 100], [Lang.t("所在"), 80]])
		for g in ppl:
			var v: int = Game.bond(g)
			var gf2 := str(Game.gens[g].f)
			var st2: Array = Game.stance(gf2) if gf2 != "" and Game.factions.has(gf2) else ["—", Color("#b8ad98")]
			var vc := Color("#ff8a7a") if v <= -15 else (Color("#b8e6a0") if v >= 15 else Color("#f0e6d0"))
			var rb2 := _trow([[g + (Lang.t("（主公）") if g == Game.my_lord() else ""), 130], [Game.gen_status(g), 200, Game.fcolor(gf2).lightened(0.35) if gf2 != "" else Color("#ffb0a0")], [str(st2[0]), 90, st2[1]],
				["%s %d" % [Game.bond_name(v), v], 100, vc], [str(Game.gens[g].city), 80]], func():
					sel_wp = g
					keep_scroll = -2
					refresh(), g == sel_wp)
			if g == sel_wp:
				focus_btn = rb2
		if ppl.is_empty():
			_trow([[Lang.t("（还没有与谁结下交情或梁子。）"), 600]])
	if focus_btn != null:
		first_btn = focus_btn


# 外交：选一家，送礼、结盟或毁约
func _build_diplo() -> void:
	var fs: Array = Game.other_factions()
	# 盟友在前，其次是接壤的邻邦，最后才是远方各国
	var rank := {}
	for i in fs.size():
		rank[fs[i]] = (-1000 if Game.at_war("player", fs[i]) else (0 if Game.allied(fs[i]) else (1000 if Game.borders(fs[i], "player") else 2000))) + i
	fs.sort_custom(func(a, b): return rank[a] < rank[b])
	if not fs.has(sel_f):
		sel_f = ""
	var txt := Lang.t("府库 %d 金\n各家之间要宣了战才动刀兵；打久了可以议和，停战一年。\n结盟两年：互不侵犯，敌军来犯时接壤的盟友可能发兵相助。\n关系每月向平淡回落；送礼可拉近，攻打则交恶。") % int(Game.player.gold)
	if sel_f != "":      # 选中一家后只留它的情形，说明文字让出地方
		txt = Lang.t("府库 %d 金") % int(Game.player.gold)
	if sel_f == "":
		txt += Lang.t("\n\n议和可以带条件：赔款更易成，占上风时可反过来索款。\n互市：两年内每月得利。盟友可邀来共伐你的敌人。\n兵力两倍于人可劝其称臣；还能使钱离间两家。\n别家也会主动遣使：求和、求盟、请互市，强邻还会来勒索。")
	if sel_f != "":
		var f: String = sel_f
		var d: Dictionary = Game.dip(f)
		var ally: bool = Game.allied(f)
		txt += Lang.t("\n\n【%s】%d 城　国都 %s\n关系：%s（%d）%s") % [Game.fname(f), Game.faction_cities(f).size(), Game.capital_of(f), Game.rel_name(int(d.rel)), int(d.rel),
			Lang.t("　盟约余 %d 月") % int(d.pact) if ally else (Lang.t("　与你接壤") if Game.borders(f, "player") else Lang.t("　不接壤"))]
		var lord: String = Game.lord_of(f)
		win_pic.add_child(_portrait(Vector2(300, 330), lord if lord != "" else Game.fname(f), Game.fcolor(f), "general", "none"))
		var war: bool = Game.at_war("player", f)
		if Game.trading(f):
			txt += Lang.t("\n互市中：每月得利 %d 金，余 %d 月") % [Game.trade_gain(f), int(d.trade)]
		if war:
			txt += Lang.t("\n⚔ 交战中（已 %d 个月）") % (Game.mstamp() - int(Game.factions["player"].war[f]))
		elif Game.in_truce("player", f):
			txt += Lang.t("\n停战之约还剩 %d 个月") % (int(Game.factions["player"].truce[f]) - Game.mstamp())
		if Game.overlord("player") == f:
			txt += Lang.t("\n它是你的宗主：每月两成岁入作贡。")
		elif Game.overlord(f) == "player":
			var vl: int = Game.vassal_loy(f)
			txt += Lang.t("\n它是你的附属国：贡赋 %d 成，每月 %d 金\n忠诚 %d（%s），眼下会滑向 %d；低于 25 可能叛离") % [roundi(Game.vassal_rate(f) * 10.0), Game.vassal_tribute(f), vl, Game.vassal_loy_name(vl), Game.vassal_loy_target(f)]
		var theirs: Array = Game.wars_of(f).filter(func(x): return x != "player")
		if not theirs.is_empty():
			txt += Lang.t("\n它正与 %s 交战") % "、".join(theirs.map(func(x): return Game.fname(x)))
		var ask: int = int(d.get("ask", 0))
		var confirm := func(key: String, ask_text: String, text: String, act: Callable, enabled := true) -> void:
			_sel_btn(ask_text if break_confirm == key else text, func():
				if break_confirm != key:
					break_confirm = key
					keep_scroll = -2
					refresh()
				else:
					break_confirm = ""
					_diplo(act.call()), enabled)
		if not diplo_more:
			_sel_btn(Lang.t("遣使送礼　（100 金，关系 +15）"), func(): _diplo(Game.act_envoy_gift(f)), int(Game.player.gold) >= 100)
			if war:
				var pay: int = Game.indemnity(f)
				for term in [0, 1, -1]:
					var pp: float = Game.peace_chance(f, term)
					var lab: String = [Lang.t("遣使议和"), Lang.t("赔款求和　（你赔 %d 金）") % pay, Lang.t("索款议和　（要它赔 %d 金）") % pay][[0, 1, -1].find(term)]
					_sel_btn(Lang.t("%s　（%s，约 %d%%）") % [lab, Game.chance_text(pp), roundi(pp * 100)], func(): _diplo(Game.act_peace(f, term)), int(d.cool) <= 0 and (term <= 0 or int(Game.player.gold) >= pay))
			else:
				var pc: float = Game.ally_chance(f)
				if not Game.bound("player", f):
					if int(d.cool) > 0 and not ally:
						_sel_btn(Lang.t("刚被回绝，%d 个月后再议") % int(d.cool), func(): pass, false)
					else:
						_sel_btn(Lang.t("%s　（%s，约 %d%%）") % [Lang.t("续盟两年") if ally else Lang.t("缔结盟约"), Game.chance_text(pc), roundi(pc * 100)], func(): _diplo(Game.act_ally(f)), int(d.cool) <= 0)
				if Game.trading(f):
					_sel_btn(Lang.t("互市中（余 %d 月）") % int(d.trade), func(): pass, false)
				else:
					var tc: float = Game.trade_chance(f)
					_sel_btn(Lang.t("开互市两年　（每月 +%d 金；%s，约 %d%%）") % [Game.trade_gain(f), Game.chance_text(tc), roundi(tc * 100)], func(): _diplo(Game.act_trade_pact(f)), ask <= 0)
				if not ally and not Game.bound("player", f):
					confirm.call("war:" + f, Lang.t("确认向%s宣战？再点一次") % Game.fname(f), Lang.t("宣战"), func(): return Game.act_declare(f))
			_sel_btn(Lang.t("更多手段…　（共伐、劝降、离间、称臣）"), func():
				diplo_more = true
				break_confirm = ""
				keep_scroll = -2
				refresh())
		else:
			if ask > 0:
				txt += Lang.t("\n（刚回绝过你的使者，%d 个月后再议。）") % ask
			for t in Game.call_targets(f).slice(0, 2):
				var cc: float = Game.call_chance(f, t)
				_sel_btn(Lang.t("邀其共伐%s　（%s，约 %d%%）") % [Game.fname(t), Game.chance_text(cc), roundi(cc * 100)], func(): _diplo(Game.act_call_ally(f, t)), ask <= 0)
			var vc: float = Game.vassal_chance(f)
			if vc > 0.0:
				_sel_btn(Lang.t("劝其称臣　（%s，约 %d%%；不成关系 -10）") % [Game.chance_text(vc), roundi(vc * 100)], func(): _diplo(Game.act_demand_vassal(f)), ask <= 0)
			elif not Game.bound("player", f) and Game.overlord(f) == "":
				_sel_btn(Lang.t("劝其称臣　（兵力须是它的两倍以上）"), func(): pass, false)
			var dts: Array = Game.discord_targets(f)
			dts.sort_custom(func(a, b): return Game.discord_chance(f, a) > Game.discord_chance(f, b))
			for t in dts.slice(0, 2):
				var dc: float = Game.discord_chance(f, t)
				_sel_btn(Lang.t("离间：挑它打%s　（%d 金；%s，约 %d%%）") % [Game.fname(t), Game.DISCORD_COST, Game.chance_text(dc), roundi(dc * 100)], func(): _diplo(Game.act_discord(f, t)),
					int(Game.player.gold) >= Game.DISCORD_COST and int(Game.player.get("discord_m", Game.NEVER)) != Game.mstamp())
			if Game.overlord(f) == "player":
				var vr: int = roundi(Game.vassal_rate(f) * 10.0)
				var inc: int = Game.realm_income(f)
				_sel_btn(Lang.t("贡赋加一成　（现 %d 成 → 每月 %d 金；忠诚 -5）") % [vr, int(inc * (vr + 1) / 10.0)], func(): _diplo(Game.act_vassal_rate(f, 1)), vr < 10)
				_sel_btn(Lang.t("贡赋减一成　（现 %d 成 → 每月 %d 金；忠诚 +3）") % [vr, int(inc * (vr - 1) / 10.0)], func(): _diplo(Game.act_vassal_rate(f, -1)), vr > 1)
				confirm.call("hit:" + f, Lang.t("确认讨伐附属国%s？再点一次") % Game.fname(f), Lang.t("讨伐　（废约开战，各家观感 -10）"), func(): return Game.act_attack_vassal(f))
			if Game.overlord("player") == f:
				confirm.call("away:" + f, Lang.t("确认脱离宗主、与它开战？再点一次"), Lang.t("脱离宗主，重新自立"), func(): return Game.act_break_away())
			elif Game.overlord(f) != "player" and Game.overlord("player") == "":
				confirm.call("sub:" + f, Lang.t("确认向%s称臣？再点一次") % Game.fname(f), Lang.t("称臣归顺　（做它的附属国）"), func(): return Game.act_submit(f))
			if ally and not Game.bound("player", f):
				confirm.call(f, Lang.t("确认撕毁盟约？再点一次"), Lang.t("撕毁盟约"), func(): return Game.act_break(f))
			_sel_btn(Lang.t("返回"), func():
				diplo_more = false
				break_confirm = ""
				keep_scroll = -2
				refresh())
	else:
		txt += Lang.t("\n\n点一家势力查看详情。")
	hint_lbl.text = Lang.fix(txt)
	if diplo_roll:
		_build_roll(fs)
		return
	_btn(Lang.t("天下将领名录…　（%s有哪些将、在哪、谁被俘）") % (Game.fname(sel_f) if sel_f != "" else Lang.t("各家")), func():
		diplo_roll = true
		refresh())
	_trow([[Lang.t("势力"), 150], [Lang.t("君主"), 110], [Lang.t("城"), 50], [Lang.t("关系"), 110], [Lang.t("战和"), 90], [Lang.t("远近"), 70]])
	for f in fs:
		var d2: Dictionary = Game.dip(f)
		var ally2: bool = Game.allied(f)
		var rv := int(d2.rel)
		var col := Color("#8ad8ff") if ally2 else (Color("#b8e6a0") if rv >= 25 else (Color("#ff8a7a") if rv <= -25 else Color("#e8e0d0")))
		_trow([[Game.fname(f), 150, Game.fcolor(f).lightened(0.35)], [Game.lord_of(f), 110], [str(Game.faction_cities(f).size()), 50], ["%s %d" % [Game.rel_name(rv), rv], 110, col],
			[Lang.t("⚔ 交战") if Game.at_war("player", f) else (Lang.t("宗主") if Game.overlord("player") == f else (Lang.t("附属国") if Game.overlord(f) == "player" else (Lang.t("余 %d 月") % int(d2.pact))) if ally2 else (Lang.t("停战") if Game.in_truce("player", f) else "—")), 90, Color("#ff8a7a") if Game.at_war("player", f) else col], [Lang.t("接壤") if Game.borders(f, "player") else Lang.t("远"), 70]], _pick_f.bind(f), f == sel_f)
	_btn(Lang.t("返回"), func(): _set_mode(""))


# 天下将领名录：被俘的在最前，然后各家的将（选中了一家就只看这一家），最后是在野的
func _build_roll(fs: Array) -> void:
	_btn(Lang.t("返回各家列表"), func():
		diplo_roll = false
		refresh())
	if sel_f != "":
		_btn(Lang.t("现只看%s——改看全天下") % Game.fname(sel_f), func():
			sel_f = ""
			refresh())
	var me := str(Game.player.f)
	var by_f := {}
	var held: Array = []
	var loose: Array = []
	for g in Game.gens:
		var gd: Dictionary = Game.gens[g]
		if str(gd.get("held", "")) == "comp":      # 已是你的同伴，不算俘虏
			continue
		if str(gd.get("held", "")) != "":
			if sel_f == "" or str(gd.held) == sel_f or str(gd.get("from", "")) == sel_f:
				held.append(g)
		elif str(gd.f) == "":
			loose.append(g)
		else:
			if not by_f.has(str(gd.f)):
				by_f[str(gd.f)] = []
			by_f[str(gd.f)].append(g)
	var side := func(f: String) -> String: return Lang.t("我方") if ((f == me and f != "") or f == "party") else (Game.fname(f) if Game.factions.has(f) else Lang.t("已亡"))
	var mine_first := func(f: String) -> int: return 1 if (f == me and f != "") else 0
	_trow([[Lang.t("被俘 %d 人") % held.size(), 130, Color("#c8b8ff")], [Lang.t("武"), 44], [Lang.t("统"), 44], [Lang.t("原属"), 120], [Lang.t("被谁所俘"), 120], [Lang.t("关在"), 120]])
	held.sort_custom(func(x, y):
		var kx: int = mine_first.call(str(Game.gens[x].get("from", ""))) * 2 + mine_first.call(str(Game.gens[x].held).replace("party", me))
		var ky: int = mine_first.call(str(Game.gens[y].get("from", ""))) * 2 + mine_first.call(str(Game.gens[y].held).replace("party", me))
		return kx > ky if kx != ky else int(Game.gens[x].war) > int(Game.gens[y].war))
	for g in held:
		var gd: Dictionary = Game.gens[g]
		var fr := str(gd.get("from", ""))
		_trow([[g, 130, Color("#ffe08a") if (fr == me and me != "") else Color("#c8b8ff")], [str(int(gd.war)), 44], [str(int(gd.lead)), 44], [side.call(fr) if fr != "" else Lang.t("在野"), 120],
			[side.call(str(gd.held)), 120], [Lang.t("随军") if str(gd.held) == "party" else str(gd.city), 120]])
	if held.is_empty():
		_trow([[Lang.t("（眼下没有人被俘。）"), 600]])
	for f in (fs if sel_f == "" else [sel_f]):
		var gl: Array = by_f.get(f, [])
		var lord: String = Game.lord_of(f)
		gl.sort_custom(func(x, y):
			var kx := 2 if x == lord else int(Game.is_gov_gen(x))
			var ky := 2 if y == lord else int(Game.is_gov_gen(y))
			return kx > ky if kx != ky else int(Game.gens[x].war) > int(Game.gens[y].war))
		_trow([["■ " + Game.fname(f), 130, Game.fcolor(f).lightened(0.35)], [Lang.t("武"), 44], [Lang.t("统"), 44], [Lang.t("职分"), 120], [Lang.t("所在"), 120], [Lang.t("%d 员") % gl.size(), 120]])
		for g in gl:
			var gd: Dictionary = Game.gens[g]
			var role := Lang.t("君主") if g == lord else ((Lang.t("太守·") + str(gd.gov)) if Game.is_gov_gen(g) else (Game.legion_name(Game.legion_of(g)) if not Game.legion_of(g).is_empty() else "—"))
			_trow([[g, 130, Color("#f0e6d0")], [str(int(gd.war)), 44, Color("#f0e6d0")], [str(int(gd.lead)), 44, Color("#f0e6d0")], [role, 120], [str(gd.city), 120, Color("#f0e6d0")]])
	if sel_f == "":
		loose.sort_custom(func(x, y): return int(Game.gens[x].war) > int(Game.gens[y].war))
		_trow([[Lang.t("在野 %d 人") % loose.size(), 130, Color("#b8d8ff")], [Lang.t("武"), 44], [Lang.t("统"), 44], [Lang.t("所在"), 120]])
		for g in loose:
			_trow([[g, 130, Color("#b8d8ff")], [str(int(Game.gens[g].war)), 44], [str(int(Game.gens[g].lead)), 44], [str(Game.gens[g].city), 120]])
	_btn(Lang.t("返回"), func(): _set_mode(""))


func _pick_f(f: String) -> void:
	sel_f = f
	diplo_more = false
	break_confirm = ""
	keep_scroll = -2
	refresh()


func _diplo(msg: String) -> void:
	keep_scroll = -2
	_court(msg)


func _pick_gen(g: String) -> void:
	sel_gen = g
	post_mode = ""
	gift_focus = ""
	kill_confirm = ""
	keep_scroll = -2
	refresh()


# 一个军团的号令：拨饷、改讨伐对象、指定主攻、解散
func _legion_btns(lg: Dictionary, gold: int) -> void:
	var lid := int(lg.id)
	for amt in [100, 500]:
		_sel_btn(Lang.t("拨给军资 %d 金") % amt, func(): _court_keep(Game.act_legion_fund(lid, amt)), gold >= amt)
	_sel_btn(Lang.t("改讨伐对象…　（现讨%s）") % Game.fname(str(lg.foe)), func():
		pick_legion = lid
		post_mode = "lfoe"
		_set_mode("post"))
	_sel_btn(Lang.t("指定主攻的城…"), func():
		pick_legion = lid
		post_mode = "laim"
		_set_mode("post"))
	if str(lg.get("aim", "")) != "":
		_sel_btn(Lang.t("撤销主攻%s　（由军团自行择敌）") % str(lg.aim), func(): _court_keep(Game.act_legion_aim(lid, "")))
	_sel_btn(Lang.t("解散%s　（军资缴回府库）") % Game.legion_name(lg), func(): _court_keep(Game.act_legion_disband(lid)))


func _court_keep(msg: String) -> void:
	keep_scroll = -2
	_court(msg)


func _gift_one(g: String) -> void:
	sel_gen = g
	gift_focus = g
	keep_scroll = -2
	_court(Game.act_gift(g))


func _gift_many(list: Array) -> void:
	Game.set_block_signals(true)      # 一人一刷新的话，几百员将就是几百次整页重建，会把程序撑崩
	for g in list:
		Game.act_gift(g)
	Game.set_block_signals(false)
	keep_scroll = -2
	_court("")


# 处置的结果：有话就弹窗（留在本页），顺手存档
func _court(msg: String) -> void:
	if msg != "":
		Game.notices.append(msg)
	Game.save_game()
	refresh()


func _slot_label(n: int) -> String:
	var t: String = Game.slot_text(n)
	return Lang.t("%d 号　%s") % [n, t if t != "" else Lang.t("（空）")]


# 存档与读档：先点栏位，再选存入、读取或删除
func _build_saves() -> void:
	hint_lbl.text = Lang.fix(Lang.t("共 %d 个栏位。每月结束时自动存到当前栏位（%d 号）。\n先点一个栏位，再选要做的事。\n容貌、回主界面也在这里，哪里都能打开。") % [Game.SLOTS, Game.slot])
	var focus_btn: Button = null
	for n in range(1, Game.SLOTS + 1):
		var mark := "▶ " if n == sel_slot else ("● " if n == Game.slot else "　 ")
		var bt := _btn(mark + _slot_label(n), _pick_slot.bind(n))
		bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
		bt.clip_text = true
		if n == Game.slot:
			bt.add_theme_color_override("font_color", Color("#ffd24a"))
		if n == sel_slot:
			focus_btn = bt
	actions.add_child(HSeparator.new())
	var has: bool = Game.slot_exists(sel_slot)
	_btn(Lang.t("存到 %d 号栏位%s") % [sel_slot, Lang.t("（覆盖）") if has and sel_slot != Game.slot else ""], func():
		Game.save_game(sel_slot)
		Game.notices.append(Lang.t("已存到 %d 号栏位。\n此后每月自动存到这里。") % sel_slot)
		_set_mode(""))
	_btn(Lang.t("读取 %d 号栏位") % sel_slot, func():
		if Game.load_game(sel_slot):
			selected = Game.player.city
			Game.notices.clear()
		_set_mode(""), has)
	_btn(Lang.t("确认删除 %d 号栏位？再点一次") % sel_slot if del_confirm == sel_slot else Lang.t("删除 %d 号栏位") % sel_slot, func():
		if del_confirm != sel_slot:
			del_confirm = sel_slot
		else:
			Game.delete_slot(sel_slot)
			del_confirm = 0
		refresh(), has)
	actions.add_child(HSeparator.new())
	_btn(Lang.t("容貌…　（捏脸）"), func(): _set_mode("face"))
	_btn(Lang.t("回到主界面　（进度已存）"), _restart)
	_btn(Lang.t("返回"), func(): _set_mode(""))
	if focus_btn != null:
		first_btn = focus_btn


func _pick_slot(n: int) -> void:
	sel_slot = n
	del_confirm = 0
	refresh()


# 开局界面上的栏位选择（读档，或栏位全满时选一个覆盖）
func _show_slots(title: String, only_used: bool, on_pick: Callable) -> void:
	slot_overlay = _dim()
	var center := CenterContainer.new()
	slot_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _panel_style(Color(0.13, 0.1, 0.07, 0.98)))
	center.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	pc.add_child(vb)
	var t := _label(vb, 26, Color("#ffd98a"))
	t.text = Lang.fix(title)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var first: Button = null
	for n in range(1, Game.SLOTS + 1):
		var bt := Button.new()
		bt.text = Lang.fix(_slot_label(n))
		bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
		bt.custom_minimum_size = Vector2(620, 44)
		bt.disabled = only_used and not Game.slot_exists(n)
		vb.add_child(bt)
		bt.pressed.connect(func():
			slot_overlay.queue_free()
			slot_overlay = null
			on_pick.call(n))
		if first == null and not bt.disabled:
			first = bt
	var cancel := Button.new()
	cancel.text = Lang.fix(Lang.t("取消"))
	cancel.custom_minimum_size = Vector2(0, 42)
	vb.add_child(cancel)
	cancel.pressed.connect(func():
		slot_overlay.queue_free()
		slot_overlay = null)
	(first if first != null else cancel).grab_focus.call_deferred()


# 捏脸：十八个脸型参数，左边是会转动的预览
func _build_face() -> void:
	var p: Dictionary = Game.player
	if not p.has("face") or p.face.size() != DB.FACE_NAMES.size():
		p["face"] = []
		for i in DB.FACE_NAMES.size():
			p.face.append(0.0)
	hint_lbl.text = Lang.fix(Lang.t("【容貌】拖动滑杆调整脸型；手柄用左右键。\n战场上、地图上、城里的你都是这张脸。"))
	if face_view == null:
		face_view = SubViewportContainer.new()
		face_view.custom_minimum_size = Vector2(430, 520)
		face_view.stretch = true
		face_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		win_left.add_child(face_view)
		var vp := SubViewport.new()
		vp.own_world_3d = true
		vp.transparent_bg = false
		vp.msaa_3d = Viewport.MSAA_4X
		face_view.add_child(vp)
		var env := Environment.new()
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color("#2a2420")
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color("#e8e0d8")
		env.ambient_light_energy = 0.55
		var we := WorldEnvironment.new()
		we.environment = env
		vp.add_child(we)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-28, 150, 0)
		sun.light_energy = 1.25
		vp.add_child(sun)
		var cam := Camera3D.new()
		cam.fov = 26
		vp.add_child(cam)
		cam.position = Vector3(0, 1.69, -1.05)
		cam.look_at(Vector3(0, 1.68, 0))
		face_model = load("res://scripts/Humanoid.gd").new()
		vp.add_child(face_model)
		face_model.face = p.face
		face_model.gear = {"helm_g": "none", "chest": "none", "sh": "none"}
		face_model.build(Game.fcolor(str(p.f)) if str(p.f) != "" else Color("#8a8a8a"), "player", "none", str(p.name), false, Color.BROWN, "han:" + Game.scenario)
	for i in DB.FACE_NAMES.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		actions.add_child(row)
		var nl := Label.new()
		nl.text = Lang.fix(Lang.t(str(DB.FACE_NAMES[i])))
		nl.custom_minimum_size = Vector2(96, 0)
		row.add_child(nl)
		var sl := HSlider.new()
		sl.min_value = -1.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(p.face[i])
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.custom_minimum_size = Vector2(0, 26)
		sl.value_changed.connect(func(v: float):
			p.face[i] = v
			if face_model != null:
				face_model.set_face(p.face))
		row.add_child(sl)
	_btn(Lang.t("随机一张脸"), func():
		var rf: Array = load("res://scripts/Humanoid.gd").random_face(randi())
		for i in rf.size():
			p.face[i] = snappedf(float(rf[i]), 0.05)
		refresh())
	_btn(Lang.t("恢复默认"), func():
		for i in p.face.size():
			p.face[i] = 0.0
		refresh())
	_btn(Lang.t("就这样　（保存）"), func():
		Game.save_game()
		_set_mode(""))
	if face_model != null:
		face_model.set_face(p.face)


# 募兵：花钱招人，各兵种价钱不同
func _build_hire() -> void:
	var p: Dictionary = Game.player
	var vol: int = Game.volunteers()
	var full: bool = Game.squad_size() >= Game.squad_cap()
	hint_lbl.text = Lang.fix(Lang.t("【募兵】军资 %d\n随军 %d / %d（上限看统率）\n此地眼下肯应募的有 %d 人，每月会再来一些；乡下比城里便宜。\n招来的都是新卒，上阵活下来才会长进；阵亡的不会自己补上。") % [int(p.gold), Game.squad_size(), Game.squad_cap(), vol])
	var lookf := str(p.f) if str(p.f) != "" else ""
	win_pic.add_child(_portrait(Vector2(300, 360), "", Game.fcolor(lookf) if lookf != "" else Color("#8a8a8a"), "soldier", "spear" if sel_troop == "cav" else sel_troop, true, sel_troop == "cav"))
	_trow([[Lang.t("兵种"), 110], [Lang.t("每名"), 70], [Lang.t("现有"), 60], [Lang.t("练出来之后"), 340]])
	for k in ["dao", "spear", "bow", "cav"]:
		var cost: int = Game.hire_cost(k)
		var have := 0
		for e in p.squad:
			if e.k == k:
				have += 1
		var path: Array = []
		for lv in range(1, 3):
			path.append(Game.troop_title(k, lv, 0, Game.cul_here()))
		path.append("%s / %s …" % [Game.troop_title(k, 3, 0, Game.cul_here()), Game.troop_title(k, 3, 1, Game.cul_here())])
		_trow([[DB.TROOPS[k], 110, Color("#ffd98a")], [Lang.t("%d 金") % cost, 70], [str(have), 60], [" → ".join(path), 340, Color("#b8ad98")]], func():
			sel_troop = k
			keep_scroll = -2
			refresh(), k == sel_troop)
	var routes: Array = []
	var hc: String = Game.cul_here()
	for br in 2:
		var seq: Array = []
		for lv in range(3, 6):
			seq.append(Game.troop_title(sel_troop, lv, br, hc))
		routes.append("【%s】%s" % [Game.route_name(hc, sel_troop, br), " → ".join(seq)])
	hint_lbl.text += Lang.fix(Lang.t("\n\n这里招的是%s的兵，各地谱系不同。%s三级起分两条路线，经验够了到“部曲”（P）里选：\n%s") % [Lang.t(str(DB.CULT_NAME[hc])), DB.TROOPS[sel_troop], "\n".join(routes)])
	var el: Array = Game.elite_here()
	if not el.is_empty():
		hint_lbl.text += Lang.fix(Lang.t("\n\n此地看家兵种：%s（%s）。在这里招的%s，三级起生命 ×%.2f、伤害 ×%.2f、速度 ×%.2f。") % [str(el[1]), DB.TROOPS[str(el[0])], DB.TROOPS[str(el[0])], float(el[2]), float(el[3]), float(el[4])])
	var scost: int = Game.hire_cost(sel_troop)
	for cnt in [1, 10]:
		_sel_btn(Lang.t("招 %d 名%s　（%d 金）") % [cnt, DB.TROOPS[sel_troop], scost * cnt if cnt == 1 else scost * mini(cnt, mini(vol, Game.squad_cap() - Game.squad_size()))], func():
			keep_scroll = -2
			var msg: String = Game.act_hire(sel_troop, cnt)
			if msg != "":
				Game.notices.append(msg)
			Game.save_game()
			refresh(), not full and vol > 0 and int(p.gold) >= scost)
	_btn(Lang.t("返回"), func(): _set_mode(""))


# 擂台：一个人打几个，赢了拿彩头
func _build_arena() -> void:
	var p: Dictionary = Game.player
	win_pic.add_child(_portrait(Vector2(300, 360), str(p.name), Game.fcolor(str(p.f)) if str(p.f) != "" else Color("#8a8a8a"), "player", "none", true))
	hint_lbl.text = Lang.fix(Lang.t("【%s · 擂台】\n城里搭着擂台：你一个人上去，对面几个一齐来。\n点到为止，不伤性命，部下也不上场；输了歇几天就好。\n每座城的擂台一天摆一回。") % str(p.city) + (Lang.t("\n\n今天的擂已经打过了，明天再来。") if Game.arena_done() else ""))
	_trow([[Lang.t("对手"), 160], [Lang.t("彩头"), 120], [Lang.t("经验"), 120]])
	for n in [3, 5, 8]:
		_trow([[Lang.t("一对 %d") % n, 160, Color("#ffd98a")], [Lang.t("%d 金") % (n * 25 + (n - 3) * 10), 120], ["+%d" % (n * 15), 120]], func():
			var msg: String = Game.act_arena(n)
			if msg != "":
				Game.notices.append(msg)
				refresh()
			else:
				Game.town_return = false
				_start_battle(""))
	_btn(Lang.t("返回"), func(): _set_mode(""))


# 酒肆：歇脚、雇佣兵、卖俘虏、打听消息、请酒
func _build_tavern() -> void:
	var p: Dictionary = Game.player
	var o: Dictionary = Game.merc_offer()
	var txt := Lang.t("【%s · 酒肆】军资 %d　随军 %d / %d　俘虏 %d\n") % [str(p.city), int(p.gold), Game.squad_size(), Game.squad_cap(), Game.prisoners_n()]
	if o.is_empty():
		txt += Lang.t("角落里的桌子空着：这个月没有揽活的佣兵。")
	else:
		txt += Lang.t("角落里坐着一伙佣兵：%d 名%s，都是打过仗的，每名 %d 金。") % [int(o.n), str(o.name), int(o.each)]
	txt += Lang.t("\n柜台边有个收俘虏的赎金贩子。")
	hint_lbl.text = Lang.fix(txt)
	var say := func(msg: String):
		keep_scroll = -2
		if msg != "":
			Game.notices.append(msg)
		Game.save_game()
		refresh()
	if not o.is_empty():
		var can: int = mini(int(o.n), mini(Game.squad_cap() - Game.squad_size(), int(p.gold) / int(o.each)))
		_btn(Lang.t("雇下佣兵　（%d 名%s　共 %d 金）") % [maxi(can, 0), str(o.name), maxi(can, 0) * int(o.each)], func(): say.call(Game.act_hire_mercs()), can > 0)
	for cd in Game.comp_offer():
		var nm := str(cd.name)
		_btn(Lang.t("同那边独坐的汉子搭话　（%s　武 %d）") % [nm, int(cd.war)], func():
			_show_choices(Lang.t("“在下%s。%s。\n你若信得过，给 %d 金安家，我这条命就卖给你了。”\n\n武力 %d　统率 %d　使%s　每月另支 %d 金") % [nm, Lang.t(str(cd.bio)), int(cd.fee), int(cd.war), int(cd.lead), DB.TROOPS.get(str(cd.weapon), Lang.t("长兵")), int(cd.wage) * 2], [
				[Lang.t("“好，跟我走。”　（%d 金）") % int(cd.fee), func(): say.call(Game.act_hire_comp(nm))],
				[Lang.t("“容我再想想。”"), func(): pass]],
				{"name": nm, "col": Color("#7a6a55"), "kind": "general", "weapon": str(cd.weapon), "title": Lang.t("游侠　同伴 %d / %d") % [Game.comps().size(), Game.comp_cap()]}))
	_btn(Lang.t("把俘虏卖给赎金贩子　（%d 名　共 %d 金）") % [Game.prisoners_n(), Game.ransom_total()], func(): say.call(Game.act_ransom_all()), Game.prisoners_n() > 0)
	_btn(Lang.t("打听消息　（5 金）"), func(): say.call(Game.act_tavern_rumor()), int(p.gold) >= 5)
	_btn(Lang.t("请满座喝一轮　（30 金　来投军的多 8 人）"), func(): say.call(Game.act_drinks()), int(p.gold) >= 30)
	_btn(Lang.t("歇一晚　（1 天　体力 +30）"), func():
		var hp0 := int(p.hp)
		Game.act_rest()
		say.call(Lang.t("你在酒肆歇了一晚，体力 %d → %d。") % [hp0, int(p.hp)]))
	_btn(Lang.t("返回"), func(): _set_mode(""))


func _restore_scroll(v: int) -> void:
	await get_tree().process_frame
	side_scroll.scroll_vertical = v


func _focus_actions() -> void:
	if msg_overlay != null or start_overlay != null or not is_inside_tree():
		return
	if inv_win != null:
		return      # 窗口开着：焦点归它
	if _travelling():      # 行军时不让按钮占着焦点，否则空格、回车会误触
		var fo := get_viewport().gui_get_focus_owner()
		if fo != null:
			fo.release_focus()
	elif first_btn != null and is_instance_valid(first_btn) and first_btn.is_inside_tree():
		first_btn.grab_focus()


func _travelling() -> bool:
	return Game.player.started and mode == "" and not Game.player.get("in_city", false)


func _begin(msg: String) -> void:
	if msg != "":
		Game.notices.append(msg)
	else:
		selected = Game.player.city
		map.zoom = 2.0
		map.follow(World.player_pos())
		Game.notices.append(Lang.t("【大地图】\n\n点地图上的一处，队伍就往那儿走；点城、村子或别的队伍，走到了就进去 / 上前搭话。\nWASD 也能走，空格 原地等候——你不动，时间也不走。Esc 出城。\nC 人物　I 行囊　P 部曲　滚轮 缩放（屏幕底下一排按钮也是这些）\n\n地图上游走的是山贼、各家巡境的将领和出征的大军：\n比你强的敌人会追你，比你弱的会躲你。撞上了就是一场野战。"))
	refresh()


# 城里能做的事
func _build_city() -> void:
	var p: Dictionary = Game.player
	var c: String = p.city
	var ci: Dictionary = Game.cities[c]
	var in_f: bool = p.f != ""
	var mine: bool = in_f and ci.f == p.f
	var lord: bool = Game.is_lord()
	var gov: bool = Game.is_gov()
	if Game.in_village():      # 村里：募兵、买卖、歇脚
		var v := str(p.village)
		_btn(Lang.t("离开村子　（Esc）"), _leave_city)
		_btn(Lang.t("在村里走走　（亲自逛逛）"), _go_town)
		_btn(Lang.t("募兵…　（随军 %d/%d　此地可募 %d 人）") % [Game.squad_size(), Game.squad_cap(), Game.volunteers()], func(): _set_mode("hire"))
		_btn(Lang.t("买卖货物…　（驮货 %d/%d）") % [Game.cargo_used(), Game.cargo_cap()], func(): _set_mode("trade"))
		_btn(Lang.t("歇一晚　（1 天　体力 +30；平时也会慢慢恢复）"), func(): _do(Game.act_rest()))
		if Game.can_levy(v):
			var due: int = Game.tax_due(v)
			if due > 0:
				_btn(Lang.t("征税　（住 1 天　收 %d 金　存税 %d 金）") % [mini(due, Game.tax_rate(v)), due], func(): _do(Game.act_levy()))
				_btn(Lang.t("住下，一直征到收齐　（约 %d 天）") % ceili(float(due) / Game.tax_rate(v)), func(): _do(Game.act_levy_all()))
			else:
				_btn(Lang.t("加征　（住 1 天　得 %d 金　税已收齐，硬收则繁荣 -4）") % int(Game.tax_rate(v) / 2), func(): _do(Game.act_levy(true)), Game.pros(v) > 10)
		if Game.can_develop(v):
			_btn(Lang.t("修渠垦田　（1 天　200 金　繁荣 +10）"), func(): _do(Game.act_develop()), int(p.gold) >= 200 and Game.pros(v) < 100)
		actions.add_child(HSeparator.new())
		_common_buttons()
		hint_lbl.text = Lang.fix(Lang.t("【%s】　%s治下的村落（属%s）\n领主：%s　繁荣 %d（%s）%s\n乡下募兵便宜、粮价低；远方的货这里没有。村子越富，肯应募的人越多。\n↑↓ 选择　回车 确定") % [v, Game.fname(Game.village_f(v)), str(Game.villages[v].city),
			Game.owner_name(v), Game.pros(v), Game.pros_name(Game.pros(v)), (Lang.t("　月租 %d 金") % Game.fief_rent(v)) if Game.village_owner(v) == Game.ME else ""]) + ((Lang.t("\n这里的税归你收：每月攒下约 %d 金（最多攒三个月），要你亲自住下来收，一天收 %d 金。") % [Game.tax_month(v), Game.tax_rate(v)]) if Game.can_levy(v) else "")
		return
	_btn(Lang.t("出城　（Esc）"), _leave_city)
	_btn(Lang.t("进城走走　（亲自逛市集、酒肆、募兵处）"), _go_town)
	_btn(Lang.t("歇一晚　（1 天　体力 +30；平时也会慢慢恢复）"), func(): _do(Game.act_rest()))
	_btn(Lang.t("营中事务…　（T · 练武、操练、研习、犒赏——在野外扎营也能做）"), func(): _set_mode("camp"))
	_btn(Lang.t("募兵…　（随军 %d/%d　此地可募 %d 人）") % [Game.squad_size(), Game.squad_cap(), Game.volunteers()], func(): _set_mode("hire"))
	_btn(Lang.t("酒肆…　（佣兵、游侠、赎金贩子、消息）"), func(): _set_mode("tavern"))
	_btn(Lang.t("擂台…　（一个人打几个，赢彩头）"), func(): _set_mode("arena"))
	_btn(Lang.t("市集…　（买兵器、甲胄、战马）"), func(): _set_mode("shop"))
	_btn(Lang.t("买卖货物…　（驮货 %d/%d）") % [Game.cargo_used(), Game.cargo_cap()], func(): _set_mode("trade"))
	_btn(Lang.t("寻访探宝　（1 天　或得兵器、铠甲、战马）"), func(): _do(Game.act_explore()))
	if mine:
		if lord or (gov and p.gov == c):
			var room: int = mini(Game.squad_cap() - Game.squad_size(), int(ci.troops) - 10)
			_btn(Lang.t("抽调守军随军　（%d 人）") % maxi(0, mini(20, room)), func(): _do(Game.act_draw(20)), room > 0)
			_btn(Lang.t("留兵驻守　（留下 %d 人）") % mini(20, Game.squad_size()), func(): _do(Game.act_leave_men(20)), Game.squad_size() > 0)
		if lord:
			_btn(Lang.t("遣将出征…"), func(): _set_mode("attack"))
		else:
			_btn(Lang.t("请主将发兵…　（本城大军出征，你可随军）"), func(): _set_mode("attack"))
		if lord or (gov and p.gov == c):
			_btn(Lang.t("征兵　（2 天　每 100 金募 20 兵，至多 60）"), func(): _do(Game.act_recruit()), int(p.gold) >= 100)
			_btn(Lang.t("操练守军　（2 天　100 金，训练度 +0.35）"), func(): _do(Game.act_train_city()), int(p.gold) >= 100)
		if lord:
			_btn(Lang.t("调兵至邻城…"), func(): _set_mode("transfer"))
			_btn(Lang.t("迁都…　（国都：%s）") % Game.capital_of("player"), func(): _set_mode("capital"))
		if gov and p.gov == c:
			_btn(Lang.t("自立为主！"), func(): _do(Game.act_independent()))
	elif ci.f != "player":
		if not in_f:
			_btn(Lang.t("在此投军（%s军）") % Game.fname(ci.f), func(): _do(Game.enlist(c)))
			_btn(Lang.t("出城攻打此城，据城自立！　（带随军 %d 人，守军 %d）") % [Game.squad_size(), int(ci.troops)], func():
				Game.leave_city()
				_do(Game.act_siege(c)), Game.fit_size() >= 5)
		elif not Game.allied(str(ci.f)):
			_btn(Lang.t("出城攻打此城！　（带随军 %d 人）") % (Game.squad_size() + Game.host(Game.followers(5))), func():
				Game.leave_city()
				_do(Game.act_siege(c)))
	if in_f and not lord:
		_btn(Lang.t("挂印离去（成为在野）"), func(): _do(Game.act_leave()))
	actions.add_child(HSeparator.new())
	_common_buttons()
	if lord:
		hint_lbl.text = Lang.fix(Lang.t("你是一方诸侯：月入 %d 军资。坐拥十城即为霸主。") % Game.income())
	elif gov:
		hint_lbl.text = Lang.fix(Lang.t("你是太守：可征兵、领兵出征；时机成熟可自立为主。"))
	elif not in_f:
		hint_lbl.text = Lang.fix(Lang.t("你是在野之身，可自由行走，择主而事。"))
	else:
		hint_lbl.text = Lang.fix(Lang.t("你的军队就是随军的这些人：招兵、练兵，带到敌城之下按 E 即可攻城。\n统率越高带得越多；打胜仗、研习兵法都长统率。") + (Lang.t("\n攻下一城即可受封太守。") if int(p.rank) >= 5 else ""))
	hint_lbl.text += Lang.fix(Lang.t("\n↑↓ 选择　回车 确定"))


# 行军途中
func _build_travel() -> void:
	var txt := Lang.t("WASD 行军　空格 等候　滚轮 缩放")
	if not Input.get_connected_joypads().is_empty():
		txt = Lang.t("左摇杆 行军　Y 等候　A 进城　B 退回　X 行囊　L/R 缩放")
	if near_p >= 0 and World.find(near_p) != null:
		txt += Lang.t("\n\n%s就在近旁——按 E 上前搭话。") % World.label(World.find(near_p))
	elif near_v != "":
		txt += Lang.t("\n\n【%s】村口——按 E 进村。") % near_v
	elif near != "":
		var f := str(Game.cities[near].f)
		if Game.can_enter(near):
			txt += Lang.t("\n\n【%s】城下——按 E 进城。") % near
		else:
			txt += Lang.t("\n\n兵临【%s】城下（%s，守军 %d）——按 E 攻城！") % [near, Game.fname(f), int(Game.cities[near].troops)]
	else:
		txt += Lang.t("\n走到城下或村口按 E 进去。")
	var parts: PackedStringArray = txt.split("\n\n")
	prompt_lbl.text = Lang.fix(parts[1].strip_edges() if parts.size() > 1 else Lang.t("点地图行军（点城、村、队伍：走到了就进去 / 搭话）　WASD 也可　空格 等候"))
	txt += Lang.t("\n\n你的队伍 %d 人。红色的是敌人：比你强的会追你，比你弱的会躲你。") % Game.party_men()
	hint_lbl.text = Lang.fix(txt)
	_common_buttons()


func _common_buttons() -> void:
	var p: Dictionary = Game.player
	_btn(Lang.t("人物…　（C · %d 级）") % Game.plv(), func(): _set_mode("char"))
	_btn(Lang.t("行囊与部曲…　（I · %d 件）") % p.items.size(), func(): _set_mode("bag"))
	if Game.is_lord():
		var nc: int = Game.my_captives().size() + Game.my_free_agents().size()
		_btn(Lang.t("将领与俘虏…　（K · 将 %d%s）") % [Game.my_gens().size(), Lang.t("　待发落 %d") % nc if nc > 0 else ""], func():
			kill_confirm = ""
			_set_mode("court"))
		var n_ally: int = Game.other_factions().filter(func(x): return Game.allied(x)).size()
		_btn(Lang.t("外交…　（L · 盟友 %d）") % n_ally, func():
			break_confirm = ""
			_set_mode("diplo"))
	if Game.my_lord() != "":
		_btn(Lang.t("主公与同僚…　（主公 %s：%s）") % [Game.my_lord(), Game.bond_name(Game.bond(Game.my_lord()))], func():
			sel_peer = ""
			_set_mode("peers"))
	_btn(Lang.t("天下形势…　（M · 谁在打谁、与谁有交情）"), func(): _set_mode("world"))
	_btn(Lang.t("系统…　（存档、读档、容貌、回主界面　当前 %d 号栏位）") % Game.slot, func():
		sel_slot = Game.slot
		del_confirm = 0
		_set_mode("saves"))


func _leave_city() -> void:
	Game.leave_city()
	near = ""
	near_v = ""
	near_p = -1
	selected = Game.player.city
	map.follow(World.player_pos())
	refresh()


func _process(delta: float) -> void:
	if face_model != null and is_instance_valid(face_model):      # 捏脸预览：慢慢左右转着看
		face_spin += delta
		face_model.rotation.y = sin(face_spin * 0.7) * 0.9
		face_model.animate(delta, 0.0, "", 0.0, 0.0, false)
	portraits = portraits.filter(func(x): return is_instance_valid(x))
	for pm in portraits:
		pm.animate(delta, 0.0, "", 0.0, 0.0, false)
	if msg_overlay != null or start_overlay != null or slot_overlay != null:
		return
	# 手柄：L / R 缩放；不在行军时右摇杆移动镜头（开局选城时，镜头正中的城即为所选）
	if Game.joy_btn([JOY_BUTTON_RIGHT_SHOULDER]) or Game.joy_trigger(JOY_AXIS_TRIGGER_RIGHT):
		map.zoom_by(1.0 + delta * 1.2)
	if Game.joy_btn([JOY_BUTTON_LEFT_SHOULDER]) or Game.joy_trigger(JOY_AXIS_TRIGGER_LEFT):
		map.zoom_by(1.0 / (1.0 + delta * 1.2))
	if not _travelling():
		var rs: Vector2 = Game.joy_stick(1)
		if rs != Vector2.ZERO:
			map.focus += Vector2(rs.x, -rs.y) * delta * map.dist * 0.035
			if not Game.player.started:
				var pick: String = World.nearest_city(map.focus, 1.6)
				if pick != "" and pick != selected:
					selected = pick
					refresh()
		return
	var dir := Vector2.ZERO
	var ls: Vector2 = Game.joy_stick(0)
	dir += ls
	if Input.is_physical_key_pressed(KEY_W):
		dir.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S):
		dir.y += 1.0
	if Input.is_physical_key_pressed(KEY_A):
		dir.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D):
		dir.x += 1.0
	var wait := Input.is_physical_key_pressed(KEY_SPACE) or Game.joy_btn([JOY_BUTTON_X])
	if dir != Vector2.ZERO or wait:
		if dest != null:
			_stop_dest()
	elif dest != null:
		if dest_kind == "party":      # 跟着那支队伍走
			var tp = World.find(int(dest_id))
			if tp == null:
				_stop_dest()
			else:
				dest = World.pos_of(tp)
				map.set_dest(dest)
		if dest != null:
			var to: Vector2 = dest - World.player_pos()
			if to.length() < 0.06:
				_stop_dest()
			else:
				dir = Vector2(to.x, -to.y * 1.18).normalized()
	map.marching = dir != Vector2.ZERO
	if dir == Vector2.ZERO and not wait:
		return
	var days := delta / World.DAY_SEC
	if dir == Vector2.ZERO:
		days *= 3.0      # 原地等候：时间走得快些
	World.move_player(dir, days)
	Game.advance(days)
	var pp: Vector2 = World.player_pos()
	map.follow(pp)
	bar_info.text = _bar_text()
	date_lbl.text = Lang.fix("%s　%s" % [Lang.t(str(Game.era.label)), Game.date_text()])
	var n: String = World.nearest_city(pp, World.ENTER_R)
	var nv: String = World.nearest_village(pp, 0.3)
	if n != "" and nv != "":      # 城门与村口都在近旁：谁近听谁的
		var dv := Vector2(float(Game.villages[nv].lon), float(Game.villages[nv].lat)).distance_to(pp)
		if dv < World.city_pos(n).distance_to(pp):
			n = ""
		else:
			nv = ""
	var fp = World.nearest_friendly(pp, 0.42)
	if fp != null and n != "" and World.city_pos(n).distance_to(pp) < World.pos_of(fp).distance_to(pp):
		fp = null      # 城门更近：先顾进城
	var np_id: int = int(fp.id) if fp != null else -1
	if n != near or nv != near_v or np_id != near_p:
		near = n
		near_v = nv
		near_p = np_id
		if n != "":
			selected = n
		refresh()
	if World.encounter != null:
		_stop_dest()
		_show_encounter(World.encounter)
	elif Game.pending_battle != null or not Game.notices.is_empty():
		_stop_dest()
		refresh()
	elif dest != null and dest_kind != "":      # 走到了点的那座城、那个村、那支队伍跟前
		var here: bool = (dest_kind == "city" and near == str(dest_id)) or (dest_kind == "village" and near_v == str(dest_id)) \
			or (dest_kind == "party" and World.find(int(dest_id)) != null and World.pos_of(World.find(int(dest_id))).distance_to(pp) < 0.4)
		if here:
			var kind := dest_kind
			var id = dest_id
			_stop_dest()
			map.marching = false
			if kind == "party":
				var tp2 = World.find(int(id))
				if World.hostile(tp2):
					_show_encounter(tp2)
				else:
					_talk(tp2)
			elif kind == "village":
				near_p = -1
				near_v = str(id)
				_gate("")
			else:
				near_p = -1
				near_v = ""
				_gate(str(id))


func _show_encounter(p: Dictionary) -> void:
	Game.plog("encounter", {"kind": str(p.kind), "f": str(p.f), "men": int(p.men), "mine": Game.party_men()})
	map.marching = false
	var mine: int = Game.party_men()
	var foe: String = World.label(p)
	var who := (Lang.t("（将：%s）") % _names(p.gens)) if not p.gens.is_empty() else ""
	var txt := Lang.t("【遭遇】\n\n%s %d 人%s，迎面杀来！\n你的队伍 %d 人。") % [foe, int(p.men), who, mine]
	if World.strength(p) < mine * 0.6:
		txt = Lang.t("【追上了】\n\n你截住了%s %d 人%s。\n你的队伍 %d 人。") % [foe, int(p.men), who, mine]
	Sfx.play("horn", -4.0)
	var fight := func():
		Game.fight_party(p)
		_start_battle("")
	var eg := str(p.gens[0]) if not p.gens.is_empty() else ""
	_show_choices(txt, [[Lang.t("迎战！"), fight], [Lang.t("避战"), func():
		if Game.evade_party(p):
			Game.notices.append(Lang.t("你带着队伍甩开了%s。") % foe)
			refresh()
		else:
			_show_msg(Lang.t("没能走脱——%s已经围了上来！") % foe, Lang.t("迎战！"), fight)]],
		{"name": eg if eg != "" else foe, "col": Color("#4a3a2a") if p.kind == "bandit" else Game.fcolor(str(p.f)),
			"kind": "general" if eg != "" else "bandit", "weapon": "saber", "title": Lang.t("%s　%d 人") % [foe, int(p.men)]})


# 退一步：关菜单，或出城
func _back() -> void:
	if mode == "post":
		_set_mode("court")
	elif mode != "":
		_set_mode("")
	elif Game.player.get("in_city", false):
		_leave_city()


func _input(e: InputEvent) -> void:
	# 手柄按 Switch 的习惯：A（右键）确定，B（下键）退回；X 行囊，− 将领，＋ 存档
	if e is InputEventJoypadButton and e.pressed:
		var overlay: bool = msg_overlay != null or start_overlay != null or slot_overlay != null
		var fo := get_viewport().gui_get_focus_owner()
		match e.button_index:
			JOY_BUTTON_B:
				get_viewport().set_input_as_handled()
				if fo is Button and not fo.disabled and (overlay or not _travelling()):
					fo.pressed.emit()
				elif not overlay and _travelling() and (near != "" or near_v != "" or near_p >= 0):
					_gate(near)
			JOY_BUTTON_A:
				get_viewport().set_input_as_handled()
				if overlay:
					if fo is Button and not fo.disabled:
						fo.pressed.emit()
				elif Game.player.started:
					_back()
			JOY_BUTTON_Y:
				if not overlay and Game.player.started and mode == "":
					_set_mode("bag")
			JOY_BUTTON_BACK:
				if not overlay and Game.is_lord() and mode == "":
					kill_confirm = ""
					_set_mode("court")
			JOY_BUTTON_START:
				if not overlay and Game.player.started and mode == "":
					sel_slot = Game.slot
					del_confirm = 0
					_set_mode("saves")
		return
	if not (e is InputEventKey) or not e.pressed or e.echo:
		return
	if msg_overlay != null or start_overlay != null or slot_overlay != null or not Game.player.started:
		return
	var k: int = e.physical_keycode
	if k == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_back()
		return
	if mode != "":
		return
	if _travelling() and (k == KEY_E or k == KEY_ENTER or k == KEY_KP_ENTER) and (near != "" or near_v != "" or near_p >= 0):
		get_viewport().set_input_as_handled()
		_gate(near)
	elif k == KEY_I:
		_open_page("bag")
	elif k == KEY_C:
		_open_page("char")
	elif k == KEY_P:
		_open_page("party")
	elif k == KEY_B:
		_open_page("econ")
	elif k == KEY_K and Game.is_lord():
		_open_page("court")
	elif k == KEY_L and Game.is_lord():
		_open_page("diplo")
	elif k == KEY_M:
		_open_page("world")
	elif k == KEY_T:
		_open_page("camp")
	elif k == KEY_EQUAL or k == KEY_MINUS:
		map.zoom_by(1.15 if k == KEY_EQUAL else 1.0 / 1.15)


# 走到城门口
# 上前搭话：商队、巡境的将领、行军的大军
func _talk(p: Dictionary) -> void:
	map.marching = false
	var f := str(p.f)
	var fn: String = Game.fname(f)
	var mine: bool = f == str(Game.player.f)
	var who := World.label(p)
	var txt := ""
	var ch: Array = []
	var leave := [Lang.t("告辞"), func(): pass]
	var hit := [Lang.t("动手！　（坏了与%s的交情）") % fn, func():
		Game.assault_party(p)
		_start_battle("")]
	if p.kind == "caravan":
		txt = Lang.t("【%s】\n\n护卫 %d 人，押着几车货。\n领头的拱手道：“客官是要买卖，还是问路？”") % [who, int(p.men)]
		ch.append([Lang.t("做买卖　（看看车上的货）"), func():
			Game.trade_caravan = int(p.id)
			_set_mode("trade")])
		ch.append([Lang.t("打听消息"), func(): _show_msg(Game.rumor(), Lang.t("多谢"), func(): pass)])
		if not mine:
			hit[0] = Lang.t("劫了这支商队！　（坏了与%s的交情）") % fn
			ch.append(hit)
	elif p.kind == "convoy" and str(p.get("tag", "")) == "tax":
		var tg := str(p.gens[0])
		txt = Lang.t("【%s】\n\n%s带着 %d 名部曲替你收村税，%s，身上带着 %d 金。\n\n“主公放心，账目分毫不差：八成上缴，两成是末将的辛苦钱。”") % [who, tg, int(p.men), (Lang.t("正去%s") % str(p.vill)) if str(p.get("vill", "")) != "" else (Lang.t("正回%s") % str(p.home)), int(Game.gens[tg].tax.bag)]
	elif p.kind == "convoy":
		var cg := str(p.gens[0])
		txt = Lang.t("【%s】\n\n%s带着 %d 人（其中调往前线的 %d 人），正经%s去【%s】。\n\n“主公放心，末将路上自会小心。”") % [who, cg, int(p.men), Game.road_load(p), str(p.hop), str(p.to)]
	elif p.kind == "army":
		txt = Lang.t("【%s】\n\n大军 %d 人，将：%s。\n正自%s开往【%s】。") % [who, int(p.men), _names(p.gens), str(p.home), str(p.b.to)]
		if mine and f != "player":
			txt += Lang.t("\n\n是本国的兵马。跟着走——大军到城下时你在近旁，便可随军攻城。")
		elif not mine:
			ch.append(hit)
	else:
		var g := str(p.gens[0]) if not p.gens.is_empty() else ""
		txt = Lang.t("【%s】　%s麾下\n\n带兵 %d 人，在%s一带巡境。") % [who, fn, int(p.men), str(p.home)]
		if g != "" and Game.gens.has(g):
			txt += Lang.t("\n武力 %d　统率 %d　性格：%s") % [int(Game.gens[g].war), int(Game.gens[g].lead), Game.trait_name(g)]
		if mine:
			txt += Lang.t("\n\n“原来是自家弟兄。这一带不太平，多加小心。”")
		elif str(Game.player.f) == "":
			txt += Lang.t("\n\n“看你也是条好汉，何不来我家主公帐下效力？”")
			ch.append([Lang.t("投效%s") % fn, func():
				var msg: String = Game.join_faction(f)
				Game.notices.append(msg if msg != "" else Lang.t("你就地投入%s军。\n\n上头按军衔拨给你一队兵；与本国接壤的别家，从此都是敌人。") % fn)
				refresh()])
		else:
			txt += Lang.t("\n\n“两家井水不犯河水，各走各路。”")
		ch.append([Lang.t("打听消息"), func(): _show_msg(Game.rumor(), Lang.t("多谢"), func(): pass)])
		if not mine:
			ch.append(hit)
	ch.append(leave)
	var lead_g := str(p.gens[0]) if not p.gens.is_empty() else ""
	var who_d := {"name": lead_g if lead_g != "" else (Lang.t("商队领头的") if p.kind == "caravan" else who), "col": Game.fcolor(f),
		"kind": "general" if lead_g != "" else "civilian", "title": Lang.t("%s　%d 人") % [who, int(p.men)]}
	_show_choices(txt.substr(txt.find("\n\n") + 2) if txt.contains("\n\n") else txt, ch, who_d)


func _gate(c: String) -> void:
	if near_p >= 0:      # 身边有人：先搭话
		var tp = World.find(near_p)
		if tp != null:
			_talk(tp)
			return
	if near_v != "" and c == "":      # 村口
		var rv := near_v
		map.marching = false
		if Game.hostile(Game.village_f(rv)):      # 敌境的村子：进不去，但可以抢
			_show_msg(Lang.t("【%s】　%s治下，领主 %s\n繁荣 %d（%s）\n\n百姓见是敌军旗号，闭门不出。\n\n纵兵劫掠：得钱得粮，村子元气大伤，与领主结下梁子。") % [rv, Game.fname(Game.village_f(rv)), Game.owner_name(rv), Game.pros(rv), Game.pros_name(Game.pros(rv))],
				Lang.t("纵兵劫掠　（1 天）"), func(): _do(Game.act_raid(rv)), Lang.t("秋毫无犯，退下"), func(): pass)
			return
		var msg: String = Game.enter_village(rv)
		if msg != "":
			_show_msg(msg, Lang.t("确定"), func(): pass)
		else:
			refresh()
		return
	if Game.can_enter(c):
		Game.enter_city(c)
		map.follow(World.player_pos())
		selected = c
		map.marching = false
		refresh()
	else:
		var ci: Dictionary = Game.cities[c]
		var fl: Array = Game.followers(5)
		var host_s := "" if fl.is_empty() else Lang.t("\n随驾将领 %d 员（%s），带部曲 %d 人，与你合兵 %d。") % [fl.size(), _names(fl), Game.host(fl), Game.fit_size() + Game.host(fl)]
		_show_msg(Lang.t("【兵临城下】\n\n【%s】　%s军　守军 %d（%s）\n将领：%s\n\n你的随军 %d 人。场上的人数按两军兵力的比例分，其余在后队分批增援。") % [c, Game.fname(ci.f), int(ci.troops), Game.vet_name(Game.vet(c)), _names(Game.city_gens(c).slice(0, 3)),
			Game.squad_size()] + host_s, Lang.t("攻城！"), func(): _do(Game.act_siege(c)), Lang.t("暂且退下"), func(): pass)


func _on_city(c: String) -> void:
	if msg_overlay != null or start_overlay != null:
		return
	if mode == "attack":
		_do(Game.act_dispatch(c) if Game.is_lord() else Game.act_request(c))
	elif mode == "transfer":
		_do(Game.act_transfer(c))
	elif mode == "post":
		if not map.targets.has(c):
			return
		if post_mode == "laim":
			mode = "court"
			_court_keep(Game.act_legion_aim(pick_legion, c))
			return
		if post_mode == "legion":
			var fs: Array = Game.legion_foes(c)
			if fs.size() == 1:
				mode = "court"
				_court_keep(Game.act_legion_form(sel_gen, c, str(fs[0])))
			else:
				legion_base = c
				post_mode = "legion2"
				refresh()
			return
		var pm := post_mode == "gov"
		mode = "court"
		_court_keep(Game.act_post(sel_gen, c, pm))
	elif mode == "capital":
		_do(Game.act_move_capital(c))
		selected = Game.player.city
		refresh()
	elif _travelling():
		selected = c
		_go_to(World.city_pos(c), "city", c)
		refresh()
	else:
		selected = c
		refresh()


# ───────────── 弹窗 ─────────────

func _pump() -> void:
	if msg_overlay != null or start_overlay != null:
		return
	if not Game.notices.is_empty():
		Game.plog("notice", {"t": str(Game.notices[0]).replace("\n", " ").substr(0, 80)})
		_show_msg(Game.notices.pop_front(), Lang.t("确定"), _pump)
	elif Game.pending_battle == null and not Game.offers().is_empty():
		# 别家来使：准，还是不准
		var of: Dictionary = Game.offers()[0]
		if not Game.offer_valid(of):
			Game.offers().pop_front()
			_pump.call_deferred()
			return
		var ch0: Array = []
		var labs: Array = Game.offer_labels(of)
		for i in 2:
			var yes: bool = i == 0
			ch0.append([labs[i], func():
				var msg: String = Game.answer_offer(yes)
				if msg != "":
					Game.notices.append(msg)
				Game.save_game()
				refresh()])
		Game.plog("offer", {"kind": str(of.kind), "f": str(of.f)})
		var ol: String = Game.lord_of(str(of.f))
		if str(of.kind) == "legion":
			var who := str(Game.my_legion(int(of.id)).leader)
			_show_choices(Game.offer_text(of), ch0, {"name": who, "col": Game.fcolor("player"), "kind": "general", "title": Lang.t("%s的上书") % who})
		else:
			_show_choices(Game.offer_text(of), ch0, {"name": ol if ol != "" else Game.fname(str(of.f)), "col": Game.fcolor(str(of.f)), "kind": "general", "title": Lang.t("%s的使者") % Game.fname(str(of.f))})
	elif Game.pending_battle == null and not Game.reqs().is_empty():
		# 太守的上书：他拟了几条路，你来批
		var q: Dictionary = Game.reqs()[0]
		if not Game.gens.has(str(q.g)) or not Game.cities.has(str(q.c)) or str(Game.cities[str(q.c)].f) != "player":
			Game.reqs().pop_front()
			_pump.call_deferred()
			return
		var ch: Array = []
		for i in q.opts.size():
			var oi: int = i
			ch.append([Game.req_opt_text(q, q.opts[i]), func():
				var msg: String = Game.answer_req(oi)
				if msg != "":
					Game.notices.append(msg)
				Game.save_game()
				refresh()])
		Game.plog("request", {"g": str(q.g), "c": str(q.c), "threat": int(q.threat), "troops": int(q.troops)})
		_show_choices(Game.req_text(q), ch, {"name": str(q.g), "col": Game.fcolor("player"), "kind": "general", "title": Lang.t("%s太守") % str(q.c)})
	elif Game.pending_battle == null and Game.has_spoils() and mode != "spoils":
		_set_mode("spoils")      # 打完胜仗：分战利品、发落俘虏
	elif Game.pending_battle != null:
		var pb: Dictionary = Game.pending_battle
		var cap_note := Lang.t("\n\n★ 此城是%s的国都：城破之后还有一场%s之战。") % [Game.fname(pb.def_f), Game.hall_name(str(pb.to))] if (pb.type == "siege" and Game.is_capital(str(pb.to))) else ""
		if pb.type == "siege" and Game.faction_cities(str(pb.def_f)).size() <= 1:
			cap_note += Lang.t("\n\n这是%s最后一座城：守军无路可退，必将死战到底。") % Game.fname(pb.def_f)
		if pb.type == "siege" and int(pb.player_side) == 1:
			# 守城：选在哪里迎敌
			var note := Lang.t("\n\n你主持守城：城头迎击则全军不出城，凭城墙固守；\n出城迎击则分兵在城外列阵。") if pb.leads \
				else Lang.t("\n\n主将自有部署，你只需选自己的位置：\n上城头据守，或随出城的队伍迎战。")
			_show_msg(_battle_text(pb) + cap_note + note, Lang.t("城头迎击"), _start_battle.bind("wall"), Lang.t("出城迎击"), _start_battle.bind("sortie"))
		else:
			_show_msg(_battle_text(pb) + cap_note, Lang.t("出战！"), _start_battle.bind(""))


func _battle_text(b: Dictionary) -> String:
	if b.type == "palace":
		return Lang.t("【%s之战】\n\n【%s】外城已破，%s退守%s。") % [Game.hall_name(str(b.to)), b.to, Game.fname(b.def_f), Game.hall_name(str(b.to))]
	if b.type == "bandit" or b.type == "field":
		return Lang.t("【野战】\n\n%s郊外，%s %d 人。\n你的队伍 %d 人。") % [b.to, str(b.get("foe", "")), int(b.att_troops), int(b.def_troops)]
	var s := ""
	if int(b.player_side) == 0:
		if b.get("own_army", false):
			s = Lang.t("【出征】\n\n我军自%s出兵，进攻%s的【%s】！") % [b.from, Game.fname(b.def_f), b.to]
		else:
			s = Lang.t("【军令】\n\n%s下令：自%s出兵，进攻%s的【%s】！\n你随军出征。") % [Game.fname(b.att_f), b.from, Game.fname(b.def_f), b.to]
	else:
		s = Lang.t("【敌袭】\n\n%s军自%s来犯【%s】！\n全城将士登城迎战。") % [Game.fname(b.att_f), b.from, b.to]
		if b.has("aid"):
			s += "\n" + str(b.aid)
	s += Lang.t("\n\n攻方 %s军　兵 %d（%s）　将：%s\n守方 %s军　兵 %d（%s）　将：%s") % [
		Game.fname(b.att_f), int(b.att_troops), Game.vet_name(float(b.get("att_vet", 0.0))), _names(b.att_gens),
		Game.fname(b.def_f), int(b.def_troops), Game.vet_name(float(b.get("def_vet", 0.0))), _names(b.def_gens)]
	var dec: Array = b.get("declined", [])
	if not dec.is_empty():
		s += Lang.t("\n（%s 推托不去——忠诚不足）") % "、".join(dec)
	return s


func _names(a: Array) -> String:
	return "、".join(a) if not a.is_empty() else Lang.t("无名之将")


func _start_battle(defense: String) -> void:
	if Game.pending_battle != null:
		var pb0: Dictionary = Game.pending_battle
		Game._battle_t0 = Time.get_ticks_msec()
		Game.plog("battle_start", {"type": str(pb0.type), "to": str(pb0.get("to", "")), "side": int(pb0.get("player_side", -1)), "att": int(pb0.get("att_troops", 0)), "def": int(pb0.get("def_troops", 0)),
			"terrain": str(pb0.get("terrain", "")), "defense": defense, "squad": Game.squad_size(), "fit": Game.fit_size(), "hp": int(Game.player.hp)})
	if defense != "" and Game.pending_battle != null:
		Game.pending_battle["defense"] = defense
	get_tree().change_scene_to_file("res://scenes/Battle.tscn")


# 一幅头像（或全身像）：小视口里站一个人
func _portrait(sz: Vector2, nm: String, col: Color, kind := "general", weapon := "none", full := false, mounted := false, look := "") -> SubViewportContainer:
	var view := SubViewportContainer.new()
	view.custom_minimum_size = sz
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	view.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#2a2420")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e8e0d8")
	env.ambient_light_energy = 0.55
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-28, 150, 0)
	sun.light_energy = 1.25
	vp.add_child(sun)
	var cam := Camera3D.new()
	vp.add_child(cam)
	if full:
		cam.fov = 30
		cam.look_at_from_position(Vector3(0.0, 1.35 if mounted else 1.05, -6.4 if mounted else -4.4), Vector3(0, 1.25 if mounted else 0.98, 0))
	else:
		cam.fov = 26
		cam.look_at_from_position(Vector3(0, 1.66, -1.3), Vector3(0, 1.63, 0))
	var m = load("res://scripts/Humanoid.gd").new()
	vp.add_child(m)
	if kind == "player":
		m.face = Game.player.get("face", [])
		m.gear = Game.player_gear()
	m.face_key = nm
	m.build(col, kind, weapon, nm, mounted, Color("#6b4a2b"), look if look != "" else "han:" + Game.scenario)
	m.rotation.y = 0.5 if full else 0.25
	portraits.append(m)
	return view


func _dim() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(0, 0, 0, 0.55)
	add_child(d)
	d.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return d


func _show_msg(text: String, ok: String, cb: Callable, ok2 := "", cb2 := Callable()) -> void:
	var choices: Array = [[ok, cb]]
	if ok2 != "":
		choices.append([ok2, cb2])
	_show_choices(text, choices)


# 弹窗：一段话 + 若干选项 [[文字, 回调], …]。两项以内横排，多了竖排
func _show_choices(text: String, choices: Array, who := {}) -> void:
	msg_overlay = _dim()
	var has := func(keys: Array) -> bool:
		for k in keys:
			if text.contains(k):
				return true
		return false
	if has.call(["所灭", "陷落", "destroyed", "has fallen"]):
		Sfx.play("gong")
	elif has.call(["晋升", "封你", "自立为主", "天下一统", "霸主", "Promoted", "appoints you", "your own banner", "unified", "Hegemon"]):
		Sfx.play("victory")
	elif has.call(["寻得", "缴获", "you found", "Spoils"]):
		Sfx.play("loot")
	elif has.call(["【敌袭】", "【出征】", "【军令】", "[Enemy Attack]", "[Campaign]", "[Orders]"]):
		Sfx.play("horn", -4.0)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _panel_style(Color(0.13, 0.1, 0.07, 0.98)))
	pc.custom_minimum_size = Vector2(560, 0)
	var center := CenterContainer.new()
	msg_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	if who.is_empty():
		pc.add_child(vb)
	else:      # 对话：左边是说话的人，右边是他的话和你的回答
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 22)
		pc.add_child(row)
		var lv := VBoxContainer.new()
		lv.add_theme_constant_override("separation", 6)
		row.add_child(lv)
		lv.add_child(_portrait(Vector2(300, 360), str(who.name), who.get("col", Color("#8a8a8a")), str(who.get("kind", "general")), str(who.get("weapon", "none"))))
		var nl := _label(lv, 24, Color("#ffd98a"))
		nl.text = Lang.fix(str(who.name))
		nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var tl := _label(lv, 15, Color("#b8ad98"))
		tl.text = Lang.fix(str(who.get("title", "")))
		tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tl.custom_minimum_size = Vector2(300, 0)
		row.add_child(vb)
		vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	# 话太长就上下滚，按钮始终留在屏幕里
	var tsc := ScrollContainer.new()
	tsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(tsc)
	var l := _label(tsc, 20)
	l.text = Lang.fix(text)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if who.is_empty() else HORIZONTAL_ALIGNMENT_LEFT
	l.custom_minimum_size = Vector2(520, 0)
	var room := 620.0 - (choices.size() * 50.0 if (choices.size() > 2 or not who.is_empty()) else 60.0)
	(func():
		if is_instance_valid(tsc) and is_instance_valid(l):
			tsc.custom_minimum_size = Vector2(536, minf(l.get_combined_minimum_size().y, maxf(200.0, room)))).call_deferred()
	var hb: BoxContainer = HBoxContainer.new() if (choices.size() <= 2 and who.is_empty()) else VBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 24 if hb is HBoxContainer else 8)
	vb.add_child(hb)
	for ch in choices:
		var b := Button.new()
		b.text = Lang.fix(ch[0])
		b.custom_minimum_size = Vector2(160, 42)
		hb.add_child(b)
		var fn: Callable = ch[1]
		b.pressed.connect(func():
			msg_overlay.queue_free()
			msg_overlay = null
			fn.call()
			_focus_actions.call_deferred())
	hb.get_child(0).grab_focus.call_deferred()


func _show_start() -> void:
	start_overlay = _dim()
	var center := CenterContainer.new()
	start_overlay.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", _panel_style(Color(0.13, 0.1, 0.07, 0.98)))
	center.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	pc.add_child(vb)
	var lang_btn := Button.new()
	lang_btn.text = "中文" if Lang.en() else "English"
	lang_btn.custom_minimum_size = Vector2(120, 34)
	lang_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	vb.add_child(lang_btn)
	lang_btn.pressed.connect(func():
		Lang.set_lang("zh" if Lang.en() else "en")
		_start_view()
		start_overlay.queue_free()
		start_overlay = null
		_show_start())
	var t := _label(vb, 54, Color("#ffd98a"))
	t.text = Lang.fix(Lang.t("乱 世 从 戎"))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var s := _label(vb, 18, Color("#e8dcc0"))
	s.text = Lang.fix(Lang.t("你只是行伍间的一名士卒——\n积功升迁，受封太守，据城自立，终成一方霸主。\n\n选择年代："))
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	s.custom_minimum_size = Vector2(620, 0)
	# 年代：点一下就换背后的地图
	var era_box := GridContainer.new()
	era_box.columns = 2
	era_box.add_theme_constant_override("h_separation", 10)
	era_box.add_theme_constant_override("v_separation", 8)
	vb.add_child(era_box)
	var intro := _label(vb, 16, Color("#ffe9b0"))
	intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro.custom_minimum_size = Vector2(620, 70)
	var grp := ButtonGroup.new()
	var show_era := func(id: String):
		Game.new_game(id)
		selected = ""
		var e: Dictionary = Game.era
		intro.text = Lang.fix(Lang.t("%s　%s\n%s\n%d 家势力　%d 座城池") % [Lang.t(str(e.name)), "" if Lang.en() else Game.year_text(), Lang.t(str(e.intro)), e.factions.size(), e.cities.size()])
		refresh()
	for id in Game.SC.ORDER:
		var eb := Button.new()
		eb.text = Lang.fix(Lang.t(str(Game.SC.ERAS[id].name)))
		eb.toggle_mode = true
		eb.button_group = grp
		eb.custom_minimum_size = Vector2(305, 42)
		eb.button_pressed = id == Game.scenario
		eb.pressed.connect(show_era.bind(id))
		era_box.add_child(eb)
	show_era.call(Game.scenario)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = Lang.fix(Lang.t("你的姓名（默认：无名氏）"))
	name_edit.max_length = 8
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_edit.custom_minimum_size = Vector2(0, 42)
	vb.add_child(name_edit)
	var go := Button.new()
	go.text = Lang.fix(Lang.t("踏上征途"))
	go.custom_minimum_size = Vector2(0, 46)
	vb.add_child(go)
	go.grab_focus.call_deferred()
	var begin := func(n: int):
		Game.new_game()
		Game.slot = n
		var nm := name_edit.text.strip_edges()
		if nm != "":
			Game.player.name = nm
		_close_start()
	go.pressed.connect(func():
		# 新的一局用第一个空栏位，免得盖掉别的存档；全满时让玩家挑一个覆盖
		var free: int = Game.first_free_slot()
		if free > 0:
			begin.call(free)
		else:
			_show_slots(Lang.t("栏位已满——新的一局覆盖哪一个？"), false, begin))
	if Game.has_save():
		var ld := Button.new()
		ld.text = Lang.fix(Lang.t("读取存档"))
		ld.custom_minimum_size = Vector2(0, 46)
		vb.add_child(ld)
		ld.pressed.connect(func():
			_show_slots(Lang.t("读取存档"), true, func(n: int):
				if Game.load_game(n):
					selected = Game.player.city
					_close_start()))


# 开局画面看哪里：中文版看中原，英文版看地中海
func _start_view() -> void:
	if Lang.en():
		map.look_at_ll(Vector2(15.0, 41.0), 0.62)
	else:
		map.look_at_ll(Vector2(112.0, 33.0), 0.72)


func _close_start() -> void:
	start_overlay.queue_free()
	start_overlay = null
	if Game.player.started:
		selected = Game.player.city
		map.zoom = 2.0
		map.follow(World.player_pos())
	refresh()


func _restart() -> void:
	Game.save_game()
	Game.new_game()
	selected = ""
	mode = ""
	_start_view()
	_show_start()
	refresh()
