extends Control
# 装备与买卖的窗口：格子 + 图标。四页——装备（人物栏位、预览、行囊）、市集（左买右卖）、货物、部曲。
# 鼠标点格子，或用方向键 / 手柄移动焦点、回车 / A 确定；焦点所在的物品在下方显示数值与对比。

signal closed

const HS = preload("res://scripts/Humanoid.gd")
const TIER_COL := [Color("#cfc8b8"), Color("#8fd0ff"), Color("#d9a0ff"), Color("#ffd24a")]
const SLOT_ROWS := [["head", "头盔"], ["armor", "身甲"], ["boots", "胫甲"], ["horse", "坐骑"]]

var tab := "inv"
var tabs_avail: Array = ["inv", "squad"]
var panel: PanelContainer
var body: Control
var tip: RichTextLabel
var gold_lbl: Label
var tab_box: HBoxContainer
var view: SubViewportContainer
var vp: SubViewport
var model = null
var model_sig := ""
var spin := 0.0
var confirm_sell := ""
var char_who := ""      # 人物页看的是谁：空 = 你自己，否则是同伴的名字
var focus_key := ""
var tiles: Array = []


# 一个格子：画物品图标；角上可有小字（价钱、数量、栏位名）
class Tile extends Button:
	var item := ""          # 物品 id（空 = 空格）
	var goods := ""         # 货物 id
	var corner := ""        # 右下角小字
	var top := ""           # 左上角小字
	var ghost := ""         # 空格时居中的淡字（栏位名）
	var label := ""         # 当按钮用时居中的字
	var key := ""
	var side := ""          # 这个格子属于哪一块：slot 身上 / bag 行囊 / shop 铺子
	var win = null

	# 拖拽：按住物品拖到别的格子上
	func _get_drag_data(_at: Vector2) -> Variant:
		if item == "" or win == null:
			return null
		var pv := TextureRect.new()
		pv.texture = Icons.get_icon(item)
		pv.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pv.custom_minimum_size = Vector2(72, 72)
		pv.size = Vector2(72, 72)
		pv.position = Vector2(-36, -36)
		var holder := Control.new()
		holder.add_child(pv)
		set_drag_preview(holder)
		return {"item": item, "side": side, "key": key}

	func _can_drop_data(_at: Vector2, data: Variant) -> bool:
		return win != null and typeof(data) == TYPE_DICTIONARY and win.can_drop(self, data)

	func _drop_data(_at: Vector2, data: Variant) -> void:
		win.do_drop(self, data)

	func _init() -> void:
		custom_minimum_size = Vector2(74, 74)
		focus_mode = Control.FOCUS_ALL
		clip_contents = true
		for st in ["normal", "hover", "pressed", "disabled", "focus"]:
			add_theme_stylebox_override(st, StyleBoxEmpty.new())

	func _draw() -> void:
		var r := Rect2(Vector2.ZERO, size).grow(-2)
		var tier := int(DB.ITEMS[item].t) if item != "" and DB.ITEMS.has(item) else 0
		var edge: Color = TIER_COL[tier] if item != "" else Color("#5a4a34")
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.17, 0.13, 0.09, 0.96) if not disabled else Color(0.12, 0.1, 0.08, 0.9)
		if has_focus():
			sb.bg_color = Color(0.3, 0.22, 0.12, 1.0)
		elif is_hovered():
			sb.bg_color = Color(0.24, 0.18, 0.11, 1.0)
		sb.border_color = Color("#ffe9b0") if has_focus() else (edge.darkened(0.25) if item != "" else edge)
		sb.set_border_width_all(3 if has_focus() else 2)
		sb.set_corner_radius_all(6)
		draw_style_box(sb, r)
		var f: Font = Game.font
		if item != "" and DB.ITEMS.has(item):
			draw_circle(r.get_center(), r.size.x * 0.42, Color(edge.lerp(Color("#6a5a48"), 0.5), 0.3))      # 品阶的一圈底光
			if Icons.has(item):
				draw_texture_rect(Icons.get_icon(item), r.grow(-3), false)
			else:
				icon(self, r.grow(-9), DB.ITEMS[item], edge)
		elif goods != "":
			draw_circle(r.get_center(), r.size.x * 0.42, Color(0.42, 0.35, 0.26, 0.35))
			if Icons.has("g_" + goods):
				draw_texture_rect(Icons.get_icon("g_" + goods), r.grow(-3), false)
			else:
				goods_icon(self, r.grow(-10), goods)
		elif label != "":
			draw_string(f, Vector2(0, size.y / 2 + 6), label, HORIZONTAL_ALIGNMENT_CENTER, size.x, 16, Color("#f0e6d0") if not disabled else Color("#6a6052"))
		elif ghost != "":
			draw_string(f, Vector2(0, size.y / 2 + 6), ghost, HORIZONTAL_ALIGNMENT_CENTER, size.x, 15, Color(0.6, 0.52, 0.4, 0.55))
		if corner != "":
			draw_string_outline(f, Vector2(0, size.y - 7), corner, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 7, 14, 4, Color.BLACK)
			draw_string(f, Vector2(0, size.y - 7), corner, HORIZONTAL_ALIGNMENT_RIGHT, size.x - 7, 14, Color("#ffe08a"))
		if top != "":
			draw_string_outline(f, Vector2(7, 18), top, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 4, Color.BLACK)
			draw_string(f, Vector2(7, 18), top, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#b8e6a0"))
		if disabled and item != "":
			draw_rect(r, Color(0, 0, 0, 0.45))

	# ── 图标：都画在 0…1 的方格里，再放到格子上 ──
	static func icon(ci: CanvasItem, r: Rect2, it: Dictionary, tint: Color) -> void:
		var P := func(x: float, y: float) -> Vector2:
			return r.position + Vector2(x, y) * r.size
		var steel := Color("#d6dae0").lerp(tint, 0.25)
		var wood := Color("#9a6e40")
		var dark := Color("#2a2420")
		var w := maxf(2.0, r.size.x * 0.045)
		match str(it.slot):
			"weapon":
				match str(it.w):
					"dao":
						ci.draw_colored_polygon(PackedVector2Array([P.call(0.3, 0.72), P.call(0.78, 0.12), P.call(0.9, 0.08), P.call(0.86, 0.2), P.call(0.4, 0.8)]), steel)
						ci.draw_line(P.call(0.22, 0.62), P.call(0.48, 0.88), Color("#d9b04a"), w * 1.4)
						ci.draw_line(P.call(0.33, 0.77), P.call(0.14, 0.94), wood, w * 1.6)
						ci.draw_arc(P.call(0.11, 0.95), r.size.x * 0.05, 0, TAU, 10, Color("#d9b04a"), w * 0.8)
					"spear":
						ci.draw_line(P.call(0.1, 0.92), P.call(0.74, 0.26), wood, w * 1.2)
						ci.draw_colored_polygon(PackedVector2Array([P.call(0.7, 0.22), P.call(0.94, 0.04), P.call(0.8, 0.32)]), steel)
						ci.draw_circle(P.call(0.7, 0.3), r.size.x * 0.07, Color("#c22a2a"))
					"glaive":
						ci.draw_line(P.call(0.1, 0.92), P.call(0.62, 0.38), wood, w * 1.3)
						ci.draw_colored_polygon(PackedVector2Array([P.call(0.56, 0.44), P.call(0.66, 0.1), P.call(0.94, 0.04), P.call(0.86, 0.34), P.call(0.68, 0.46)]), steel)
						ci.draw_circle(P.call(0.57, 0.45), r.size.x * 0.05, Color("#d9b04a"))
					"ji":
						ci.draw_line(P.call(0.1, 0.92), P.call(0.72, 0.28), wood, w * 1.3)
						ci.draw_colored_polygon(PackedVector2Array([P.call(0.68, 0.24), P.call(0.94, 0.04), P.call(0.78, 0.33)]), steel)
						ci.draw_arc(P.call(0.52, 0.3), r.size.x * 0.17, -0.2, 2.0, 12, steel, w * 1.5)
						ci.draw_line(P.call(0.52, 0.48), P.call(0.64, 0.36), steel, w)
					_:      # 弓
						ci.draw_arc(P.call(0.2, 0.5), r.size.x * 0.5, -1.05, 1.05, 18, wood, w * 1.5)
						ci.draw_line(P.call(0.45, 0.07), P.call(0.45, 0.93), Color("#e8e2d0"), w * 0.5)
			"arrows":
				for k in 3:
					var ox := 0.18 * k
					ci.draw_line(P.call(0.2 + ox, 0.9), P.call(0.36 + ox, 0.14), wood, w * 0.8)
					ci.draw_colored_polygon(PackedVector2Array([P.call(0.3 + ox, 0.2), P.call(0.38 + ox, 0.02), P.call(0.43 + ox, 0.2)]), steel)
					ci.draw_line(P.call(0.16 + ox, 0.84), P.call(0.26 + ox, 0.8), Color("#e8e2d0"), w)
			"shield":
				ci.draw_circle(P.call(0.5, 0.5), r.size.x * 0.42, Color("#6a4a2e").lerp(tint, 0.3))
				ci.draw_arc(P.call(0.5, 0.5), r.size.x * 0.42, 0, TAU, 28, dark, w)
				ci.draw_arc(P.call(0.5, 0.5), r.size.x * 0.3, 0, TAU, 24, steel.darkened(0.2), w * 0.6)
				ci.draw_circle(P.call(0.5, 0.5), r.size.x * 0.1, steel)
			"head":
				ci.draw_arc(P.call(0.5, 0.58), r.size.x * 0.34, PI, TAU, 18, steel, r.size.x * 0.34)
				ci.draw_colored_polygon(PackedVector2Array([P.call(0.16, 0.58), P.call(0.84, 0.58), P.call(0.8, 0.86), P.call(0.66, 0.86), P.call(0.6, 0.66), P.call(0.4, 0.66), P.call(0.34, 0.86), P.call(0.2, 0.86)]), steel.darkened(0.15))
				ci.draw_line(P.call(0.1, 0.58), P.call(0.9, 0.58), Color("#d9b04a") if int(it.t) >= 2 else dark, w)
				ci.draw_circle(P.call(0.5, 0.14), r.size.x * 0.07, Color("#c22a2a"))
			"armor":
				ci.draw_colored_polygon(PackedVector2Array([P.call(0.3, 0.14), P.call(0.7, 0.14), P.call(0.92, 0.3), P.call(0.8, 0.46), P.call(0.72, 0.4), P.call(0.74, 0.9), P.call(0.26, 0.9), P.call(0.28, 0.4), P.call(0.2, 0.46), P.call(0.08, 0.3)]), Color("#7a5a36").lerp(steel, clampf(int(it.t) * 0.4, 0.0, 1.0)))
				for k in 4:
					ci.draw_line(P.call(0.28, 0.42 + k * 0.12), P.call(0.72, 0.42 + k * 0.12), dark, w * 0.5)
				ci.draw_arc(P.call(0.5, 0.14), r.size.x * 0.12, 0, PI, 10, dark, w)
				if int(it.t) >= 2:
					ci.draw_circle(P.call(0.5, 0.36), r.size.x * 0.08, Color("#e8ecf2"))
			"boots":
				for sx in [0.0, 0.42]:
					ci.draw_colored_polygon(PackedVector2Array([P.call(0.12 + sx, 0.1), P.call(0.34 + sx, 0.1), P.call(0.34 + sx, 0.68), P.call(0.5 + sx, 0.76), P.call(0.5 + sx, 0.9), P.call(0.1 + sx, 0.9)]), Color("#5a3e26").lerp(steel, clampf((int(it.t) - 0.5) * 0.4, 0.0, 0.8)))
					ci.draw_line(P.call(0.12 + sx, 0.24), P.call(0.34 + sx, 0.24), dark, w * 0.6)
			"horse":
				var coat := Color(str(it.get("col", "#6b4a2b")))
				ci.draw_colored_polygon(PackedVector2Array([P.call(0.3, 0.92), P.call(0.34, 0.5), P.call(0.5, 0.2), P.call(0.6, 0.06), P.call(0.66, 0.2), P.call(0.92, 0.5), P.call(0.86, 0.64), P.call(0.66, 0.5), P.call(0.64, 0.92)]), coat)
				ci.draw_colored_polygon(PackedVector2Array([P.call(0.34, 0.5), P.call(0.5, 0.2), P.call(0.42, 0.18), P.call(0.24, 0.5), P.call(0.24, 0.8)]), coat.darkened(0.55))
				ci.draw_circle(P.call(0.7, 0.36), r.size.x * 0.03, dark)

	static func goods_icon(ci: CanvasItem, r: Rect2, g: String) -> void:
		var cols := {"grain": "#d9b04a", "salt": "#e8ecf2", "iron": "#6a6e78", "silk": "#c8442e", "pottery": "#8fb0c8", "horses": "#6b4a2b",
			"furs": "#8a6a48", "spice": "#d0703a", "glass": "#7fd0d0", "wine": "#7a2a4a", "amber": "#e8a030"}
		var c := Color(str(cols.get(g, "#b8a888")))
		var P := func(x: float, y: float) -> Vector2:
			return r.position + Vector2(x, y) * r.size
		ci.draw_colored_polygon(PackedVector2Array([P.call(0.22, 0.3), P.call(0.78, 0.3), P.call(0.9, 0.9), P.call(0.1, 0.9)]), c.darkened(0.15))      # 一只口袋
		ci.draw_colored_polygon(PackedVector2Array([P.call(0.32, 0.3), P.call(0.4, 0.1), P.call(0.6, 0.1), P.call(0.68, 0.3)]), c)
		ci.draw_line(P.call(0.3, 0.3), P.call(0.7, 0.3), Color("#3a2a1a"), 3.0)
		ci.draw_string(Game.font, P.call(0.0, 0.74), Lang.fix(str(DB.GOODS[g].name)).substr(0, 1), HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 20, Color(0.1, 0.07, 0.04))


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = Game.theme
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.11, 0.085, 0.06, 0.985)
	sb.border_color = Color("#8a6d3b")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(16)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(110, 50)
	panel.size = Vector2(1380, 800)
	add_child(panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	vb.add_child(head)
	tab_box = HBoxContainer.new()
	tab_box.add_theme_constant_override("separation", 6)
	head.add_child(tab_box)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	gold_lbl = Label.new()
	gold_lbl.add_theme_font_size_override("font_size", 22)
	gold_lbl.add_theme_color_override("font_color", Color("#ffd98a"))
	head.add_child(gold_lbl)
	var cb := Button.new()
	cb.text = Lang.fix(Lang.t("关闭　（Esc）"))
	cb.custom_minimum_size = Vector2(150, 38)
	cb.pressed.connect(func(): closed.emit())
	head.add_child(cb)
	vb.add_child(HSeparator.new())
	body = Control.new()
	body.custom_minimum_size = Vector2(1340, 540)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(body)
	vb.add_child(HSeparator.new())
	tip = RichTextLabel.new()
	tip.bbcode_enabled = true
	tip.custom_minimum_size = Vector2(0, 118)
	tip.scroll_active = false
	tip.add_theme_font_size_override("normal_font_size", 18)
	vb.add_child(tip)
	# 人物预览（装备页用）：另开一个小的三维视口
	view = SubViewportContainer.new()
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	view.add_child(vp)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#201a14")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#e8e0d8")
	env.ambient_light_energy = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 150, 0)
	sun.light_energy = 1.3
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.fov = 30
	vp.add_child(cam)
	cam.look_at_from_position(Vector3(0, 1.05, -4.4), Vector3(0, 0.98, 0))
	Icons.icon_ready.connect(func(_id):
		for t in tiles:
			if is_instance_valid(t):
				t.queue_redraw())
	refresh()


func open(t: String, avail: Array) -> void:
	tabs_avail = avail
	tab = t if avail.has(t) else "inv"
	confirm_sell = ""
	if is_inside_tree():
		refresh()


func _process(delta: float) -> void:
	if model != null and is_instance_valid(model) and view.is_inside_tree():
		spin += delta
		model.rotation.y = sin(spin * 0.6) * 0.8
		model.animate(delta, 0.0, "", 0.0, 0.0, false)


func _unhandled_key_input(e: InputEvent) -> void:
	if e is InputEventKey and e.pressed and not e.echo:
		var i := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7].find(e.physical_keycode)
		if i >= 0 and i < tabs_avail.size():
			tab = tabs_avail[i]
			refresh()


# 拖到这个格子上行不行
func can_drop(target, data: Dictionary) -> bool:
	var id := str(data.item)
	var from := str(data.side)
	if from == "loot" or target.side == "loot":
		return false
	if target.side == "slot":
		if from == "shop":
			return false
		var k := str(target.key).trim_prefix("slot:")
		var hand: bool = DB.HAND_SLOTS.has(str(Game.item(id).slot))
		return (hand and DB.WSLOTS.has(k)) or (not hand and k == str(Game.item(id).slot))
	if target.side == "bag":
		return from == "slot" or from == "shop"
	if target.side == "shop":
		return from == "bag" or from == "slot"
	return false


func do_drop(target, data: Dictionary) -> void:
	var id := str(data.item)
	var from := str(data.side)
	focus_key = "item:" + id
	if target.side == "slot":
		Game.equip_to(id, str(target.key).trim_prefix("slot:"))
		focus_key = str(target.key)
	elif target.side == "bag":
		if from == "shop":      # 从铺子拖进行囊 = 买
			var msg: String = Game.act_buy(id)
			if msg != "":
				tip.text = "[color=#ff8a7a]%s[/color]" % Lang.fix(msg)
			focus_key = "sell:" + id
		else:                   # 从身上拖回行囊 = 卸下
			Game.unequip(id)
	elif target.side == "shop":  # 拖到铺子里 = 卖
		Game.sell_item(id)
	Game.save_game()


func _tile(parent: Node, key: String, side := "") -> Tile:
	var t := Tile.new()
	t.key = key
	t.side = side
	t.win = self
	parent.add_child(t)
	tiles.append(t)
	return t


func _title(text: String, pos: Vector2, w: float) -> void:
	var l := Label.new()
	l.text = Lang.fix(text)
	l.position = pos
	l.size = Vector2(w, 28)
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", Color("#ffd98a"))
	body.add_child(l)


func _grid(pos: Vector2, sz: Vector2, cols: int) -> GridContainer:
	var sc := ScrollContainer.new()
	sc.position = pos
	sc.size = sz
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	body.add_child(sc)
	var g := GridContainer.new()
	g.columns = cols
	g.add_theme_constant_override("h_separation", 6)
	g.add_theme_constant_override("v_separation", 6)
	sc.add_child(g)
	return g


func _sorted(ids: Array) -> Array:
	var order := {}
	for oi in DB.SLOT_ORDER.size():
		order[DB.SLOT_ORDER[oi]] = oi
	var out := ids.duplicate()
	out.sort_custom(func(a, b):
		var ia: Dictionary = Game.item(a)
		var ib: Dictionary = Game.item(b)
		if ia.slot != ib.slot:
			return order[ia.slot] < order[ib.slot]
		if int(ia.t) != int(ib.t):
			return int(ia.t) > int(ib.t)
		return str(a) < str(b))
	return out


func refresh() -> void:
	if body == null:
		return
	var p: Dictionary = Game.player
	for c in body.get_children():
		if c != view:
			c.queue_free()
	if view.get_parent() == body:
		body.remove_child(view)
	for c in tab_box.get_children():
		c.queue_free()
	tiles.clear()
	var names := {"inv": Lang.t("装备"), "shop": Lang.t("市集"), "trade": Lang.t("货物"), "squad": Lang.t("部曲"), "econ": Lang.t("收支"), "spoils": Lang.t("战利品"), "pris": Lang.t("俘虏"), "char": Lang.t("人物")}
	for i in tabs_avail.size():
		var tn: String = tabs_avail[i]
		var tb := Button.new()
		tb.text = Lang.fix("%d %s" % [i + 1, names[tn]])
		tb.custom_minimum_size = Vector2(140, 40)
		tb.toggle_mode = true
		tb.button_pressed = tn == tab
		tb.pressed.connect(func():
			tab = tn
			confirm_sell = ""
			refresh())
		tab_box.add_child(tb)
	gold_lbl.text = Lang.fix(Lang.t("军资 %d") % int(p.gold))
	tip.text = ""
	match tab:
		"shop":
			_build_shop()
		"trade":
			_build_trade()
		"squad":
			_build_squad()
		"econ":
			_build_econ()
		"spoils":
			_build_spoils()
		"pris":
			_build_pris()
		"char":
			_build_char()
		_:
			_build_inv()
	_refocus.call_deferred()


func _refocus() -> void:
	if not is_inside_tree():
		return
	var pick: Tile = null
	for t in tiles:
		if is_instance_valid(t) and t.key == focus_key and not t.disabled and t.focus_mode != Control.FOCUS_NONE:
			pick = t
	if pick == null:
		for t in tiles:
			if is_instance_valid(t) and not t.disabled and t.focus_mode != Control.FOCUS_NONE and (t.item != "" or t.label != ""):
				pick = t
				break
	if pick != null:
		pick.grab_focus()


# ── 物品的说明（焦点或鼠标停在格子上时显示）──
func _describe(id: String, extra := "") -> void:
	var it: Dictionary = Game.item(id)
	if it.is_empty():
		tip.text = extra
		return
	var tier := int(it.t)
	var s := "[font_size=24][color=#%s]%s[/color][/font_size]　[color=#b8ad98]%s · %s[/color]\n" % [TIER_COL[tier].to_html(false), Lang.fix(str(it.name)), Lang.t(str(DB.TIER_NAMES[tier])), Lang.t(str(DB.SLOT_CN[it.slot]))]
	s += Lang.fix(Game.item_desc(id))
	# 与身上那件比一比
	var eq: Dictionary = Game.player.eq
	if ["head", "armor", "boots"].has(str(it.slot)):
		var cur := str(eq.get(it.slot, ""))
		if cur != "" and cur != id:
			var d: int = Game.item_arm(id) - Game.item_arm(cur)
			s += "　　[color=#%s]%s[/color]" % ["b8e6a0" if d >= 0 else "ff8a7a", Lang.t("比身上的%s 护甲 %+d") % [Game.item_name(cur), d]]
	elif str(it.slot) == "horse":
		var curh := str(eq.get("horse", ""))
		if curh != "" and curh != id:
			var dh := roundi((float(it.spd) - float(Game.item(curh).spd)) * 100.0)
			s += "　　[color=#%s]%s[/color]" % ["b8e6a0" if dh >= 0 else "ff8a7a", Lang.t("比现在的%s 速度 %+d%%") % [Game.item_name(curh), dh]]
	if extra != "":
		s += "\n[color=#ffe08a]%s[/color]" % extra
	tip.text = s


func _hook(t: Tile, on_focus: Callable, on_press: Callable) -> void:
	t.focus_entered.connect(func():
		focus_key = t.key
		on_focus.call())
	t.mouse_entered.connect(on_focus)
	t.pressed.connect(func():
		focus_key = t.key
		on_press.call())


# ── 装备页：左 人物栏位，中 预览与数值，右 行囊 ──
func _build_inv() -> void:
	var p: Dictionary = Game.player
	var eq: Dictionary = p.eq
	_title(Lang.t("身上"), Vector2(0, 0), 300)
	var col := VBoxContainer.new()
	col.position = Vector2(0, 34)
	col.add_theme_constant_override("separation", 6)
	body.add_child(col)
	for sr in SLOT_ROWS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		col.add_child(row)
		var t := _tile(row, "slot:" + str(sr[0]), "slot")
		t.item = str(eq.get(sr[0], ""))
		t.ghost = Lang.fix(Lang.t(str(sr[1])))
		var nm := Label.new()
		nm.text = Lang.fix(Game.item_name(t.item)) if t.item != "" else Lang.fix("—")
		nm.custom_minimum_size = Vector2(200, 0)
		nm.add_theme_color_override("font_color", TIER_COL[int(Game.item(t.item).get("t", 0))] if t.item != "" else Color("#7a7062"))
		row.add_child(nm)
		var sid: String = t.item
		_hook(t, func(): _describe(sid, Lang.t("点一下卸下") if sid != "" else ""), func():
			if sid != "":
				Game.equip_press(sid)
				Game.save_game())
	var wl := Label.new()
	wl.text = Lang.fix(Lang.t("兵器栏（四格：兵器、弓、箭、盾各占一格）"))
	wl.add_theme_color_override("font_color", Color("#ffd98a"))
	wl.add_theme_font_size_override("font_size", 16)
	col.add_child(wl)
	var wg := GridContainer.new()
	wg.columns = 4
	wg.add_theme_constant_override("h_separation", 6)
	col.add_child(wg)
	for i in DB.WSLOTS.size():
		var t2 := _tile(wg, "slot:" + str(DB.WSLOTS[i]), "slot")
		t2.item = str(eq.get(DB.WSLOTS[i], ""))
		t2.ghost = str(i + 1)
		var wid: String = t2.item
		_hook(t2, func(): _describe(wid, Lang.t("点一下取下") if wid != "" else ""), func():
			if wid != "":
				Game.equip_press(wid)
				Game.save_game())
	# 中：预览
	body.add_child(view)
	view.position = Vector2(336, 0)
	view.size = Vector2(360, 400)
	var sig := "%s|%s|%s|%s|%s" % [eq.get("head", ""), eq.get("armor", ""), eq.get("boots", ""), Game.shield_id(), Game.weapon_slots()[0]]
	if sig != model_sig or model == null or not is_instance_valid(model):
		model_sig = sig
		if model != null and is_instance_valid(model):
			model.queue_free()
		model = HS.new()
		vp.add_child(model)
		model.gear = Game.player_gear()
		model.face = p.get("face", [])
		model.shield_ok = Game.shield_id() != ""
		var pf := str(p.f)
		model.build(Game.fcolor(pf) if pf != "" else Color("#8a8a8a"), "player", str(Game.item(Game.weapon_slots()[0]).w), str(p.name), false, Color.BROWN,
			Game.look_of(pf, str(p.city)) if pf != "" else "han:" + Game.scenario)
	var av: Dictionary = Game.armor_total()
	var st := RichTextLabel.new()
	st.bbcode_enabled = true
	st.position = Vector2(336, 410)
	st.size = Vector2(360, 130)
	st.scroll_active = false
	st.add_theme_font_size_override("normal_font_size", 17)
	st.text = Lang.fix(Lang.t("[color=#ffd98a]%s[/color]　%s\n护甲　头 %d　身 %d　腿 %d\n负重 %.1f　脚力 %d%%\n武力 %d　体力 %d　箭 %d 支") % [str(p.name), Game.rank_name(), int(av.head), int(av.body), int(av.legs),
		Game.load_weight(), roundi(Game.enc_mult() * 100.0), int(p.war), int(p.hp), Game.arrows_total()])
	body.add_child(st)
	# 右：行囊
	_title(Lang.t("行囊　（拖到左边的栏位上，或点一下装上 / 卸下）"), Vector2(730, 0), 600)
	var g := _grid(Vector2(730, 34), Vector2(610, 506), 7)
	var ids: Array = _sorted(p.items)
	for id in ids:
		var t3 := _tile(g, "item:" + str(id), "bag")
		t3.item = id
		var tag: String = Game.eq_tag(id)
		t3.top = Lang.fix(tag) if tag != "" else ""
		_hook(t3, func(): _describe(id, Lang.t("已装备：点一下卸下") if tag != "" else Lang.t("点一下装上")), func():
			Game.equip_press(id)
			Game.save_game())
	for k in maxi(0, 35 - ids.size()):
		var e := _tile(g, "", "bag")
		e.focus_mode = Control.FOCUS_NONE


# ── 市集页：左 铺子里的货（点一下买），右 你的行囊（点一下卖）──
func _build_shop() -> void:
	var p: Dictionary = Game.player
	_title(Lang.t("%s·市集　（拖进行囊或点一下买入；每月换货）") % str(p.city), Vector2(0, 0), 640)
	var g := _grid(Vector2(0, 34), Vector2(640, 506), 8)
	var stock: Array = _sorted(Game.market(str(p.city)))
	for id in stock:
		var cost: int = Game.buy_price(id)
		var t := _tile(g, "buy:" + str(id), "shop")
		t.item = id
		t.corner = str(cost)
		var poor: bool = int(p.gold) < cost
		_hook(t, func(): _describe(id, (Lang.t("买价 %d　军资不够") if poor else Lang.t("买价 %d　点一下买入")) % cost), func():
			var msg: String = Game.act_buy(id)
			if msg != "":
				tip.text = "[color=#ff8a7a]%s[/color]" % Lang.fix(msg))
	for k in maxi(0, 24 - stock.size()):      # 空格子：往这儿拖就是卖
		var e1 := _tile(g, "", "shop")
		e1.focus_mode = Control.FOCUS_NONE
	_title(Lang.t("你的行囊　（拖到铺子里或点一下卖出）"), Vector2(690, 0), 640)
	var g2 := _grid(Vector2(690, 34), Vector2(650, 506), 8)
	for id in _sorted(p.items):
		var t2 := _tile(g2, "sell:" + str(id), "bag")
		t2.item = id
		t2.corner = str(Game.sell_price(id))
		var tag: String = Game.eq_tag(id)
		t2.top = Lang.fix(tag) if tag != "" else ""
		_hook(t2, func(): _describe(id, (Lang.t("确认卖掉？再点一次　（卖价 %d）") if confirm_sell == id else Lang.t("卖价 %d　点一下卖出")) % Game.sell_price(id)), func():
			if (int(Game.item(id).t) >= 2 or tag != "") and confirm_sell != id:      # 好东西、身上穿着的：再点一次才卖
				confirm_sell = id
				_describe(id, Lang.t("确认卖掉？再点一次　（卖价 %d）") % Game.sell_price(id))
				return
			confirm_sell = ""
			Game.sell_item(id)
			Game.save_game())
	for k in maxi(0, 32 - p.items.size()):      # 空格子：往这儿拖就是买
		var e2 := _tile(g2, "", "bag")
		e2.focus_mode = Control.FOCUS_NONE


# ── 货物页：一行一种货，买卖各一个钮；价钱比平价贱的发绿、贵的发红 ──
func _build_trade() -> void:
	var p: Dictionary = Game.player
	_title(Lang.t("货物　驮货 %d / %d　（离产地越远越贵：在产地买进，运到远处卖出）") % [Game.cargo_used(), Game.cargo_cap()], Vector2(0, 0), 1300)
	var g := _grid(Vector2(0, 38), Vector2(1340, 502), 2)
	g.add_theme_constant_override("h_separation", 26)
	var any := false
	for gid in DB.GOODS:
		var have := int(p.get("goods", {}).get(gid, 0))
		var on_sale: bool = Game.sells(gid)
		if not on_sale and have <= 0:
			continue
		any = true
		var buy: int = Game.price(gid)
		var sell: int = Game.sell_price_goods(gid)
		var base := float(DB.GOODS[gid].base)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.custom_minimum_size = Vector2(640, 78)
		g.add_child(row)
		var ic := _tile(row, "g:" + str(gid))
		ic.goods = gid
		ic.corner = str(have) if have > 0 else ""
		ic.focus_mode = Control.FOCUS_NONE
		var info := RichTextLabel.new()
		info.bbcode_enabled = true
		info.custom_minimum_size = Vector2(236, 74)
		info.scroll_active = false
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pc := "b8e6a0" if buy < base * 0.95 else ("ff8a7a" if buy > base * 1.25 else "f0e6d0")
		info.text = Lang.fix("[font_size=20]%s[/font_size]　%s\n%s" % [str(DB.GOODS[gid].name), Lang.t("持有 %d") % have,
			(Lang.t("买 [color=#%s]%d[/color]　卖 %d　（平价 %d）") % [pc, buy, sell, int(base)]) if on_sale else (Lang.t("此地无货　卖 [color=#%s]%d[/color]　（平价 %d）") % [pc, sell, int(base)])])
		row.add_child(info)
		# 「买满」：买到驮不动为止，钱不够就把钱花光
		for spec in [[Lang.t("买 1"), 1], [Lang.t("买 5"), 5], [Lang.t("买满"), 9999], [Lang.t("卖 1"), -1], [Lang.t("全卖"), -9999]]:
			var n: int = spec[1]
			var b := Tile.new()
			b.custom_minimum_size = Vector2(54, 62)
			b.label = Lang.fix(str(spec[0]))
			b.key = "t:%s:%d" % [gid, n]
			b.disabled = (n > 0 and (not on_sale or int(p.gold) < buy or Game.cargo_used() >= Game.cargo_cap())) or (n < 0 and have <= 0)
			row.add_child(b)
			tiles.append(b)
			b.focus_entered.connect(func(): focus_key = b.key)
			b.pressed.connect(func():
				focus_key = b.key
				var cnt := n
				if n > 0:
					cnt = mini(n, mini(Game.cargo_cap() - Game.cargo_used(), int(p.gold) / maxi(1, buy)))
				var msg: String = Game.act_trade(gid, cnt)
				Game.save_game()
				if msg != "":
					tip.text = "[color=#ff8a7a]%s[/color]" % Lang.fix(msg))
	if not any:
		_title(Lang.t("（这里没有可买卖的货。）"), Vector2(20, 80), 600)
	tip.text = Lang.fix(Lang.t("各地物产不同。产地附近和大城才有远方的货；乡下只卖粮食和土产。人多、有马，驮得就多。"))


# ── 部曲页：按兵种、等级分栏，每栏多少人、伤了几个 ──
func _build_squad() -> void:
	var roster: Array = Game.squad()
	_title(Lang.t("随军 %d / %d　其中负伤 %d 人　（上限看统率；负伤的养好了才能上阵，在城里、村里好得快）") % [roster.size(), Game.squad_cap(), Game.wounded_size()], Vector2(0, 0), 1300)
	# 按兵种、等级、路线分栏；经验已够三级、还没选路线的另成一栏（排在最前，等你发话）
	var stacks := {}
	for e in roster:
		var lv: int = Game.elv(e)
		var wait: bool = Game.pending(e)
		var br: int = Game.ebr(e) if lv >= 3 else 0
		var cul: String = Game.ecul(e) if lv >= 1 else "han"      # 新卒各地都一样，不分栏
		var key := "%s:%s:%d:%s" % [str(e.k), cul, lv, "p" if wait else str(br)]
		if not stacks.has(key):
			stacks[key] = {"k": str(e.k), "lv": lv, "br": br, "cul": cul, "wait": wait, "n": 0, "w": 0, "kills": 0, "best": e}
		var st: Dictionary = stacks[key]
		st.n += 1
		st.kills += int(e.get("kills", 0))
		if float(e.get("w", 0.0)) > 0.0:
			st.w += 1
		if int(e.xp) > int(st.best.xp):
			st.best = e
	var keys: Array = stacks.keys()
	keys.sort_custom(func(a2, b2):
		if stacks[a2].wait != stacks[b2].wait:
			return stacks[a2].wait
		if stacks[a2].lv != stacks[b2].lv:
			return stacks[a2].lv > stacks[b2].lv
		return str(a2) < str(b2))
	var vb := _rows(Vector2(0, 38), Vector2(1340, 500))
	_row(vb, Lang.t("行军速度 %s（平地上 %s）：人越多越慢，骑兵多则快，驮货、押俘虏拖脚程，山地、密林、水路慢；“行军”技能每级 +3%%") % [World.speed_text(World.player_speed()), World.speed_text(World.player_speed(false))], 1200, Color("#ffd98a"))
	_row(vb, Lang.t("士气 %d（%s，会往 %d 靠）　每月军饷 %d 金　粮食 %d 份，够吃 %d 天（六十人一天一份）") % [Game.morale(), Game.morale_name(), Game.morale_target(), Game.weekly_wage(), Game.grain(), mini(999, Game.food_days())], 1200, Color("#ffd98a"))
	for cd in Game.comps():
		var cn := str(cd.name)
		var cw := float(cd.get("w", 0.0))
		var crow := _row(vb, Lang.t("同伴 %s　武 %d　统 %d　每月 %d 金%s") % [cn, int(cd.war), int(cd.lead), int(cd.wage) * 2, (Lang.t("　负伤（还要养 %d 天）") % ceili(cw)) if cw > 0.0 else ""], 1100, Color("#ffd24a"))
		_act(crow, "sq:c:" + cn, Lang.t("辞退"), false, func():
			_say(Game.act_dismiss_comp(cn))
			Game.save_game()
			refresh(), 110)
	var cols := [Color("#cfc8b8"), Color("#e8e0d0"), Color("#8fd0ff"), Color("#8fd0ff"), Color("#d9a0ff"), Color("#ffd24a")]
	for key in keys:
		var st2: Dictionary = stacks[key]
		var kk: String = st2.k
		var ll: int = st2.lv
		var bb: int = st2.br
		var cc: String = st2.cul
		var tag: String = (Lang.t(str(DB.CULT_NAME[cc])) + "·") if ll >= 1 else ""
		if st2.wait:      # 经验够了：由你定走哪条路线
			var row0 := _row(vb, Lang.t("★ %s%s·%s　× %d%s　经验已够，可晋升三级——选路线：") % [tag, DB.TROOPS[kk], Game.troop_title(kk, 2, 0, cc), int(st2.n), (Lang.t("（伤 %d）") % int(st2.w)) if int(st2.w) > 0 else ""], 600, Color("#ffd24a"))
			for br2 in 2:
				var rname: String = "%s→%s" % [Game.route_name(cc, kk, br2), Game.troop_title(kk, 3, br2, cc)]
				_act(row0, "sq:p1:%s:%s:%d" % [kk, cc, br2], Lang.t("%s ×1") % rname, false, func():
					_say(Game.act_promote(kk, br2, 1, cc))
					Game.save_game()
					refresh(), 190)
				_act(row0, "sq:pa:%s:%s:%d" % [kk, cc, br2], Lang.t("全部"), false, func():
					_say(Game.act_promote(kk, br2, -1, cc))
					Game.save_game()
					refresh(), 70)
			for br3 in 2:
				var seq: Array = []
				for lv3 in range(3, 6):
					seq.append("%s（%s）" % [Game.troop_title(kk, lv3, br3, cc), Lang.t(Game.troop_perk(kk, lv3, br3, cc))])
				_row(vb, "　　【%s】%s" % [Game.route_name(cc, kk, br3), " → ".join(seq)], 1300, Color("#b8ad98"))
			continue
		var nx := Lang.t("已到顶") if ll >= 5 else (Lang.t("最老的一个差 %d 经验升【%s】") % [int(DB.TROOP_XP[ll + 1]) - int(st2.best.xp), Game.troop_title(kk, ll + 1, bb, cc)] if ll != 2 else Lang.t("最老的一个差 %d 经验可选路线升三级") % (int(DB.TROOP_XP[3]) - int(st2.best.xp)))
		var row := _row(vb, Lang.t("%s·%s　× %d%s　　共斩 %d　　%s") % [tag + DB.TROOPS[kk], Game.troop_title(kk, ll, bb, cc) + ((Lang.t("〔%s〕") % Game.route_name(cc, kk, bb)) if ll >= 3 else ""), int(st2.n), (Lang.t("（伤 %d）") % int(st2.w)) if int(st2.w) > 0 else "", int(st2.kills), nx], 1100, cols[ll])
		_act(row, "sq:d:" + str(key), Lang.t("遣散 1"), false, func():
			Game.act_dismiss_troop(kk, ll, bb, cc if ll >= 1 else "")
			Game.save_game()
			refresh(), 110)
	if keys.is_empty():
		_row(vb, Lang.t("（眼下一个随军也没有。到城里、村里的募兵处，或酒肆里找佣兵。）"), 900, Color("#b8ad98"))
	tip.text = Lang.fix(Lang.t("上阵活下来 +4 经验，每斩一人 +6，得胜 +3。前两级经验够了自己升；升三级要你在这里选路线，选定后四、五级沿这条路线自己升。"))


# ── 收支页：每月预计的进项出项，上月与本月实际入账，还没收的村税 ──
func _build_econ() -> void:
	var lg: Dictionary = Game.ledger()
	var net: int = lg.net
	_title(Lang.t("每月预计：净%s %d 金　　现有军资 %d 金") % [Lang.t("入") if net >= 0 else Lang.t("出"), absi(net), int(Game.player.gold)], Vector2(0, 0), 1300)
	var vb := _rows(Vector2(0, 38), Vector2(1340, 500))
	var green := Color("#9be08a")
	var red := Color("#ff9a8a")
	var dim := Color("#b8ad98")
	var si := 0
	for r in lg.inc:
		si += int(r[1])
	_row(vb, Lang.t("【每月进项】　合计 +%d 金") % si, 1200, Color("#ffd98a"))
	for r in lg.inc:
		_row(vb, "　　%s　　+%d" % [str(r[0]), int(r[1])], 1200, green)
	if lg.inc.is_empty():
		_row(vb, Lang.t("　　（没有按月的进项。投一家领俸禄、受封地，或自立为主收城税。）"), 1200, dim)
	var so := 0
	for r in lg.exp:
		so += int(r[1])
	_row(vb, Lang.t("【每月出项】　合计 -%d 金") % so, 1200, Color("#ffd98a"))
	for r in lg.exp:
		_row(vb, "　　%s　　-%d" % [str(r[0]), int(r[1])], 1200, red)
	if lg.exp.is_empty():
		_row(vb, Lang.t("　　（没有按月的出项。）"), 1200, dim)
	_row(vb, Lang.t("　　粮食每月吃掉约 %d 份（现有 %d 份，够 %d 天），要自己在市上买") % [ceili(Game.food_per_day() * 30.0), Game.grain(), mini(999, Game.food_days())], 1200, dim)
	var lv: Array = Game.levy_list()
	if not lv.is_empty():
		var tot := 0
		var names: Array = []
		for r in lv:
			tot += int(r[1])
			if names.size() < 6:
				names.append("%s %d" % [str(r[0]), int(r[1])])
		_row(vb, Lang.t("【村落存税】　共 %d 金等你亲自去收（进村住下，一天收一天的）") % tot, 1200, Color("#ffd98a"))
		_row(vb, "　　" + "、".join(names) + (Lang.t(" 等 %d 处") % lv.size() if lv.size() > 6 else ""), 1200, green)
	for spec in [["cur", Lang.t("【本月至今实际入账】")], ["last", Lang.t("【上月实际入账】")]]:
		var rows: Array = Game.book_rows(str(spec[0]))
		if rows.is_empty():
			continue
		var sum := 0
		for r in rows:
			sum += int(r[1])
		_row(vb, "%s　%s%d" % [str(spec[1]), "+" if sum >= 0 else "-", absi(sum)], 1200, Color("#ffd98a"))
		for r in rows:
			_row(vb, "　　%s　　%s%d" % [str(r[0]), "+" if int(r[1]) >= 0 else "-", absi(int(r[1]))], 1200, green if int(r[1]) >= 0 else red)
	tip.text = Lang.fix(Lang.t("这里只算按月来去的账和亲手征的税；买卖、战利品、擂台彩头、赏赐这些一次性的进出不在其内。"))


# ── 人物页：等级、属性、技能 ──
func _build_char() -> void:
	if char_who != "" and Game.comp(char_who).is_empty():
		char_who = ""
	var who := char_who
	var p: Dictionary = Game.ch(who)
	var ap := int(p.get("ap", 0))
	var sp := int(p.get("sp", 0))
	var info := Label.new()
	info.position = Vector2(0, 34)
	info.size = Vector2(640, 84)
	info.add_theme_font_size_override("font_size", 17)
	info.add_theme_color_override("font_color", Color("#e8dcc0"))
	if who == "":
		_title(Lang.t("%s　【%s】　%d 级　经验 %d / %d") % [str(p.name), Game.rank_name(), Game.plv(), int(p.get("xp", 0)), Game.xp_need()], Vector2(0, 0), 640)
		info.text = Lang.fix(Lang.t("所属 %s　功勋 %d　斩获 %d\n体力 %d　军资 %d　随军 %d / %d\n打仗得经验：亲手斩获、击破敌将、得胜都算。") % [Game.fname(str(p.f)), int(p.merit), int(p.kills), int(p.hp), int(p.gold), Game.squad_size(), Game.squad_cap()])
	else:
		var cw := float(p.get("w", 0.0))
		_title(Lang.t("%s　【同伴】　%d 级　经验 %d / %d") % [who, Game.plv(who), int(p.get("xp", 0)), Game.xp_need(who)], Vector2(0, 0), 640)
		info.text = Lang.fix(Lang.t("每月 %d 金%s\n你打仗得多少经验，没负伤的同伴也得多少。\n标“队伍”的技能，你和同伴里谁最高就按谁的算；负伤的不算。") % [int(p.get("wage", 0)) * 2, (Lang.t("　负伤（还要养 %d 天）") % ceili(cw)) if cw > 0.0 else ""])
	body.add_child(info)
	var off := 0.0
	if not Game.comps().is_empty():      # 有同伴：加一排名字，点谁看谁
		off = 56.0
		var vw := _rows(Vector2(0, 120), Vector2(640, 52))
		var wrow := HBoxContainer.new()
		wrow.add_theme_constant_override("separation", 8)
		vw.add_child(wrow)
		var names: Array = [""]
		for cd in Game.comps():
			names.append(str(cd.name))
		for nm in names:
			var pts := int(Game.ch(nm).get("ap", 0)) + int(Game.ch(nm).get("sp", 0))
			var lab: String = (str(Game.player.name) if nm == "" else nm) + ("  ●" if pts > 0 else "")
			_act(wrow, "ch:w:" + nm, ("▶ " if nm == who else "") + lab, false, func():
				char_who = nm
				refresh(), 140)
	_title(Lang.t("属性　（可分配 %d 点）") % ap, Vector2(0, 130 + off), 600)
	var va := _rows(Vector2(0, 166 + off), Vector2(600, 370 - off))
	for a in DB.ATTRS:
		var ad: Array = DB.ATTRS[a]
		var row := _row(va, "%s　%d" % [Lang.t(str(ad[0])), Game.attr(a, who)], 150, Color("#ffd98a"))
		var t := _act(row, "ch:a:" + str(a), "+%d" % (int(ad[1]) if who == "" else 2), ap <= 0, func():
			_say(Game.act_attr(a, who))
			Game.save_game()
			refresh(), 70)
		var desc: String = Lang.t(str(ad[2])) if who == "" else Lang.t(str(COMP_ATTR_TIP[a]))
		t.mouse_entered.connect(func(): tip.text = Lang.fix("[font_size=22]%s[/font_size]\n%s" % [Lang.t(str(ad[0])), desc]))
		t.focus_entered.connect(func(): tip.text = Lang.fix("[font_size=22]%s[/font_size]\n%s" % [Lang.t(str(ad[0])), desc]))
		var dl := Label.new()
		dl.text = Lang.fix(desc)
		dl.add_theme_font_size_override("font_size", 15)
		dl.add_theme_color_override("font_color", Color("#b8ad98"))
		row.add_child(dl)
	_title((Lang.t("技能　（可分配 %d 点；每项至多到所属属性的五分之一）") if who == "" else Lang.t("技能　（可分配 %d 点；每项至多到所属属性的十分之一）")) % sp, Vector2(660, 0), 680)
	var vs := _rows(Vector2(660, 38), Vector2(680, 500))
	for id in (DB.SKILLS.keys() if who == "" else DB.COMP_SKILLS):
		var sd: Array = DB.SKILLS[id]
		var cap: int = Game.skill_cap(id, who)
		var own: int = Game.sk_own(id, who)
		var party: bool = DB.PARTY_SKILLS.has(id)
		var txt := "%s　%d / %d" % [Lang.t(str(sd[0])), own, cap]
		if who == "" and Game.sk_from(id) != "":
			txt += Lang.t("　队伍 %d") % Game.sk(id)
		var row2 := _row(vs, txt, 190, Color("#f0e6d0") if own > 0 else Color("#b8ad98"))
		_act(row2, "ch:s:" + str(id), "+1", sp <= 0 or own >= cap, func():
			_say(Game.act_skill(id, who))
			Game.save_game()
			refresh(), 60)
		var dl2 := Label.new()
		dl2.text = Lang.fix("%s%s　（%s）" % [Lang.t("〔队伍〕") if party else "", Lang.t(str(sd[2])), Lang.t(str(DB.ATTRS[sd[1]][0]))])
		if who == "" and Game.sk_from(id) != "":
			dl2.text += Lang.fix(Lang.t("　靠%s") % Game.sk_from(id))
		dl2.add_theme_font_size_override("font_size", 15)
		dl2.add_theme_color_override("font_color", Color("#b8ad98"))
		row2.add_child(dl2)
	tip.text = Lang.fix(Lang.t("每升一级得 1 点属性、2 点技能。武力还能在城里“训练武艺”练，统率还能靠打胜仗、“研习兵法”长。") if who == "" else Lang.t("同伴每升一级也得 1 点属性、2 点技能。铁骨、强击、步战是同伴自己上阵用的；标“队伍”的技能替全队出力。"))


const COMP_ATTR_TIP := {
	"war": "上阵时的生命与出手的力道；铁骨、强击、步战的上限",
	"lead": "战术、练兵、攻城的上限",
	"wit": "行军、辎重、医术、疗伤、掠夺的上限",
	"cha": "交易、看管俘虏的上限",
}


# 当按钮用的格子
func _act(parent: Node, key: String, text: String, off: bool, cb: Callable, w := 96.0) -> Tile:
	var b := Tile.new()
	b.custom_minimum_size = Vector2(w, 46)
	b.label = Lang.fix(text)
	b.key = key
	b.disabled = off
	parent.add_child(b)
	tiles.append(b)
	b.focus_entered.connect(func(): focus_key = b.key)
	b.pressed.connect(func():
		focus_key = b.key
		Game.plog("tile", {"k": key.substr(0, 40), "t": text.substr(0, 30)})
		cb.call())
	return b


func _say(msg: String) -> void:
	if msg != "":
		tip.text = "[color=#ffe08a]%s[/color]" % Lang.fix(msg)


func _rows(pos: Vector2, sz: Vector2) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.position = pos
	sc.size = sz
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	body.add_child(sc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	sc.add_child(vb)
	return vb


func _row(parent: Node, text: String, w: float, col := Color("#f0e6d0")) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var l := Label.new()
	l.text = Lang.fix(text)
	l.custom_minimum_size = Vector2(w, 46)
	l.clip_text = true      # 字再长也不把这一行撑出屏幕
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 19)
	l.add_theme_color_override("font_color", col)
	row.add_child(l)
	return row


# ── 战利品页：左 战场上留下的东西，右 俘虏与被擒的敌将 ──
func _build_spoils() -> void:
	var sp: Dictionary = Game.spoils()
	if sp.is_empty():
		_title(Lang.t("（战场已经打扫干净了。）"), Vector2(20, 80), 600)
		return
	_title(Lang.t("%s　·　点一下收进行囊　（驮货 %d / %d）") % [str(sp.title), Game.cargo_used(), Game.cargo_cap()], Vector2(0, 0), 680)
	var g := _grid(Vector2(0, 38), Vector2(660, 396), 8)
	var rep_l := Label.new()
	rep_l.text = Lang.fix(Lang.t("敌军 %d 人，折损 %d 人。　我方阵亡 %d 人，负伤 %d 人（负伤的养几天还能上阵）。") % [int(sp.foe_n), int(sp.foe_lost), int(sp.dead), int(sp.hurt)])
	rep_l.position = Vector2(0, 444)
	rep_l.size = Vector2(680, 28)
	rep_l.add_theme_font_size_override("font_size", 17)
	rep_l.add_theme_color_override("font_color", Color("#b8ad98"))
	body.add_child(rep_l)
	for id in _sorted(sp.items):
		var t := _tile(g, "sp:" + str(id), "loot")
		t.item = id
		_hook(t, func(): _describe(id, Lang.t("回车 / 点击：收下") + (Lang.t("（你已有一件，会折成军资）") if Game.has_item(id) else "")), func():
			var note: String = Game.spoils_take_item(id)
			refresh()
			_say(Lang.t("收下 %s") % note))
	for gid in sp.goods:
		var tg := _tile(g, "spg:" + str(gid), "loot")
		tg.goods = gid
		tg.corner = str(int(sp.goods[gid]))
		_hook(tg, func(): tip.text = Lang.fix("[font_size=24]%s[/font_size]　× %d\n%s" % [str(DB.GOODS[gid].name), int(sp.goods[gid]), Lang.t("货物，运到别处的市集上卖。平价每份 %d 金。回车 / 点击：能驮多少拿多少") % int(DB.GOODS[gid].base)]), func():
			var n: int = Game.spoils_take_goods(gid, 99999)
			refresh()
			_say((Lang.t("收下 %s × %d") % [str(DB.GOODS[gid].name), n]) if n > 0 else Lang.t("驮不动了。人多、有马才驮得多。")))
	if sp.items.is_empty() and sp.goods.is_empty():
		_title(Lang.t("（没有可拿的东西了。）"), Vector2(20, 90), 600)
	var bar := HBoxContainer.new()
	bar.position = Vector2(0, 482)
	bar.add_theme_constant_override("separation", 10)
	body.add_child(bar)
	_act(bar, "sp:all", Lang.t("全部收下"), sp.items.is_empty() and sp.goods.is_empty(), func():
		Game.spoils_take_all()
		refresh()
		_say(Lang.t("能带走的都带上了。")), 150)
	_act(bar, "sp:go", Lang.t("离开战场"), false, func(): closed.emit(), 150)
	# 右：俘虏
	_title(Lang.t("俘虏　（已押 %d / %d）") % [Game.prisoners_n(), Game.prisoner_cap()], Vector2(700, 0), 600)
	var vb := _rows(Vector2(700, 38), Vector2(640, 500))
	for g2 in sp.gens:
		var gd: Dictionary = Game.gens.get(g2, {})
		var row := _row(vb, Lang.t("敌将 %s　武 %d") % [str(g2), int(gd.get("war", 0))], 280, Color("#ffd24a"))
		_act(row, "spn:k:" + str(g2), Lang.t("收押"), false, func():
			var m: String = Game.spoils_gen(g2, true)
			refresh()
			_say(m), 110)
		_act(row, "spn:f:" + str(g2), Lang.t("放走"), false, func():
			var m: String = Game.spoils_gen(g2, false)
			refresh()
			_say(m), 110)
	var full: bool = Game.prisoners_n() >= Game.prisoner_cap()
	for key in sp.pris:
		var row2 := _row(vb, "%s　× %d" % [Game.pris_name(str(key)), int(sp.pris[key])], 280)
		_act(row2, "spp:1:" + str(key), Lang.t("收押 1"), full, func():
			Game.spoils_take_pris(key, 1)
			refresh(), 110)
		_act(row2, "spp:a:" + str(key), Lang.t("全收押"), full, func():
			Game.spoils_take_pris(key, 99999)
			refresh(), 110)
	if sp.pris.is_empty() and sp.gens.is_empty():
		_row(vb, Lang.t("（没有俘虏。）"), 400, Color("#b8ad98"))
	else:
		_row(vb, Lang.t("没收押的，离开战场时就放走了。俘虏可在城里换赎金，也可劝降编入随军。"), 620, Color("#b8ad98"))
	tip.text = Lang.fix(Lang.t("兵器甲仗收进行囊，已有的折成军资；货物要驮得动；俘虏押得下多少看统率。"))


# ── 俘虏页 ──
func _build_pris() -> void:
	var pr: Dictionary = Game.prisoners()
	var in_town: bool = Game.player.get("in_city", false) and not Game.in_village()
	_title(Lang.t("俘虏 %d / %d　（押得下多少看统率；城里有人肯出赎金；劝降不成的会逃走）") % [Game.prisoners_n(), Game.prisoner_cap()], Vector2(0, 0), 1300)
	var vb := _rows(Vector2(0, 38), Vector2(1340, 500))
	var serving: bool = str(Game.player.f) != "" and str(Game.player.f) != "player"
	for g in Game.captives():
		var gd: Dictionary = Game.gens[g]
		var from := str(gd.get("from", ""))
		var grow := _row(vb, Lang.t("敌将 %s　武 %d　统 %d　（%s）") % [str(g), int(gd.war), int(gd.lead), Game.fname(from) if from != "" else Lang.t("无主")], 380, Color("#ffd24a"))
		_act(grow, "cp:r:" + str(g), Lang.t("劝降为同伴　约 %d%%") % roundi(Game.cap_chance(g) * 100), false, func():
			var m: String = Game.act_cap_recruit(g)
			Game.save_game()
			refresh()
			_say(m), 230)
		_act(grow, "cp:g:" + str(g), Lang.t("索赎　%d 金") % Game.cap_ransom(g), false, func():
			var m: String = Game.act_cap_ransom(g)
			Game.save_game()
			refresh()
			_say(m), 170)
		if Game.is_lord():
			_act(grow, "cp:c:" + str(g), Lang.t("押回国都"), false, func():
				var m: String = Game.act_cap_court(g)
				Game.save_game()
				refresh()
				_say(m), 140)
		if serving:
			_act(grow, "cp:l:" + str(g), Lang.t("献给主公"), false, func():
				var m: String = Game.act_cap_give(g)
				Game.save_game()
				refresh()
				_say(m), 140)
		_act(grow, "cp:f:" + str(g), Lang.t("放走"), false, func():
			var m: String = Game.act_cap_free(g)
			Game.save_game()
			refresh()
			_say(m), 100)
	for key in pr.keys():
		var n := int(pr[key])
		var row := _row(vb, "%s　× %d" % [Game.pris_name(str(key)), n], 360)
		_act(row, "pr:r:" + str(key), Lang.t("换赎金　%d 金") % (Game.ransom_of(str(key)) * n), not in_town, func():
			var m: String = Game.act_ransom(key)
			Game.save_game()
			refresh()
			_say(m), 220)
		_act(row, "pr:e:" + str(key), Lang.t("劝降，编入随军"), Game.squad_size() >= Game.squad_cap(), func():
			var m: String = Game.act_enlist_pris(key)
			Game.save_game()
			refresh()
			_say(m), 220)
		_act(row, "pr:f:" + str(key), Lang.t("放走"), false, func():
			var m: String = Game.act_free_pris(key)
			Game.save_game()
			refresh()
			_say(m), 120)
	if pr.is_empty() and Game.captives().is_empty():
		_row(vb, Lang.t("（眼下没有押着俘虏。打了胜仗，在战利品窗口里收押。）"), 900, Color("#b8ad98"))
	tip.text = Lang.fix(Lang.t("俘虏越是老兵，赎金越高，也越难劝降。统率越高，越劝得动。"))
