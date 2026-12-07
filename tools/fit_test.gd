extends SceneTree
# 各个界面有没有东西跑到屏幕外头： godot --path . -s tools/fit_test.gd   （需要窗口）
# 逐个打开窗口，查每个看得见的按钮、文字是否都在画面内（装在滚动框里的只查滚动框本身）。
var G
var t := 0.0
var node = null
var fails := 0
var steps: Array = []
var cur := ""
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _scan(n: Node, vr: Rect2, bad: Array) -> void:
	if n is CanvasItem and not n.visible:
		return
	if n is Control:
		var r: Rect2 = n.get_global_rect()
		var leaf: bool = n is Button or n is Label or n is RichTextLabel or n is ScrollContainer or n is Slider
		if leaf and r.size.x > 1.0 and r.size.y > 1.0 and not vr.grow(1.5).encloses(r):
			var txt := ""
			if n is Button or n is Label:
				txt = str(n.text).replace("\n", " ").substr(0, 24)
			bad.append("%s「%s」%s" % [n.get_class(), txt, str(Rect2i(r))])
		if n is ScrollContainer:
			return
	for c in n.get_children():
		_scan(c, vr, bad)
func _audit(name: String) -> void:
	var bad: Array = []
	_scan(root, Rect2(Vector2.ZERO, root.get_visible_rect().size), bad)
	for b in bad.slice(0, 4):
		print("    出界 ", b)
	check(bad.is_empty(), "%s：都在画面内%s" % [name, "" if bad.is_empty() else "（%d 处出界）" % bad.size()])
func _process(d: float) -> bool:
	t += d
	if node == null:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.player.gold = 3000
		G.player.rank = 4
		G.player.lead = 12
		G.grant_squad(60)
		for i in 24:      # 一批经验已够、等着选路线的，和几样已定型的老兵
			G.player.squad[i].xp = 170 + i
		for i in range(24, 40):
			G.player.squad[i].xp = 300 + i * 6
			G.player.squad[i]["br"] = i % 2
		for i in range(0, 40, 3):
			G.player.squad[i]["cul"] = "steppe"
		G.bond_add("曹操", 30)
		G._grant_fief()
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		var vill: String = G.city_villages("陈留")[0]
		steps = [
			["城镇菜单", func(): pass],
			["募兵（城里）", func(): node._set_mode("hire")],
			["酒肆", func(): node._set_mode("tavern")],
			["擂台", func(): node._set_mode("arena")],
			["主公与同僚", func():
				node.sel_peer = "夏侯惇"
				node._set_mode("peers")],
			["天下形势·战与和", func():
				node.world_tab = 0
				node._set_mode("world")],
			["天下形势·人脉", func():
				node.world_tab = 1
				node.refresh()],
			["存档", func(): node._open_page("saves")],
			["容貌", func(): node._set_mode("face")],
			["人物", func(): node._set_mode("char")],
			["行囊", func(): node._set_mode("bag")],
			["部曲", func(): node._set_mode("party")],
			["俘虏", func(): node._set_mode("prisoners")],
			["长通报弹窗", func():
				node._set_mode("")
				node._show_msg("【测试】\n\n" + "这是一段很长的话。\n".repeat(60), "确定", func(): pass)],
			["村子菜单", func():
				if node.msg_overlay != null:
					node.msg_overlay.queue_free()
					node.msg_overlay = null
				G.leave_city()
				G.enter_village(vill)
				node._set_mode("")],
			["募兵（村里）", func(): node._set_mode("hire")],
			["大地图", func():
				node._set_mode("")
				G.leave_city()
				node.refresh()],
			["野外扎营", func(): node._open_page("camp")],
			["野外打开系统", func():
				node._open_page("saves")
				var found := 0
				for c in node.actions.get_children():
					if c is Button and (str(c.text).contains("回到主界面") or str(c.text).contains("容貌")):
						found += 1
				check(found == 2 and not G.player.get("in_city", false), "野外也能打开系统：有回到主界面、容貌")],
			["扎营歇一晚", func():
				G.player.hp = 40
				node._camp(G.act_rest())
				check(int(G.player.hp) >= 60 and int(G.player.hp) <= 64 and not G.player.get("in_city", false), "野外扎营歇一晚：体力 40 → %d（扎营 +20，路上一天自己回 3），人还在野外" % int(G.player.hp))
				node._set_mode("")],
			["自立后·将领", func():
				G.enter_city("陈留")
				G.player.rank = 5
				G.player.gov = "陈留"
				G.act_independent()
				G.notices.clear()
				node.sel_gen = G.my_gens()[0]
				node._set_mode("court")],
			["自立后·外交", func():
				node.sel_f = G.other_factions()[0]
				node._set_mode("diplo")],
		]
		t = 0.0
		return false
	if t < 0.9:
		return false
	t = 0.0
	if cur != "":
		_audit(cur)
		if OS.has_environment("SHOT") and cur.contains(OS.get_environment("SHOT")):
			root.get_texture().get_image().save_png("user://fit_%s.png" % cur.replace("·", "_"))
	if steps.is_empty():
		print("FAILS ", fails)
		quit(fails)
		return true
	var st: Array = steps.pop_front()
	cur = str(st[0])
	st[1].call()
	return false
