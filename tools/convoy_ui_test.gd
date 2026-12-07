extends SceneTree
# 将领面板里的“令其调兵”（需要窗口）： SHOT=/path/x.png godot --path . -s tools/convoy_ui_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func btns(under: Node) -> Array:
	return under.find_children("*", "Button", true, false)
func find(txt: String) -> Button:
	for b in btns(node):
		if b.is_visible_in_tree() and (b.text.contains(txt) or str(b.get_meta("cells", "")).contains(txt)):
			return b
	for l in node.find_children("*", "Label", true, false):
		if l.is_visible_in_tree() and l.text.contains(txt) and l.get_parent() != null:
			var p: Node = l
			while p != null and not (p is Button):
				p = p.get_parent()
			if p != null:
				return p
	return null
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		var me := str(G.player.f)
		for c in G.faction_cities(me):
			G.cities[c].f = "player"
		for g in G.gens:
			if str(G.gens[g].f) == me:
				G.gens[g].f = "player"
		G.factions["player"] = G.factions[me].duplicate(true)
		G.player.f = "player"
		var tip := str(G.player.city)
		for i in 2:
			for n in G.adj[tip]:
				if str(G.cities[n].f) != "player":
					G.cities[n].f = "player"
					tip = n
					break
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node.sel_gen = G.my_gens()[0]
		node._open_page("court")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.6:
		G.gens[node.sel_gen]["gov"] = ""
		node.refresh()
		var b := find("令其调兵")
		check(b != null, "选中将领后有“令其调兵…”按钮")
		if b != null:
			b.pressed.emit()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		var far := ""
		for c in G.faction_cities("player"):
			if G.post_eta(str(G.player.city), c) == 2:
				far = c
		check(node.mode == "post" and node.list_win == null, "窗口收起，回到大地图选城")
		check(node.map.targets.has(far) and node.map.targets.size() == 3, "地图上亮出可去的城（%s）" % str(node.map.targets))
		check(node.hint_lbl.text.contains("余兵"), "提示里讲了调兵的规矩")
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT"))
		var foe := ""
		for c in G.cities:
			if str(G.cities[c].f) != "player":
				foe = c
				break
		node.map.city_clicked.emit(foe)
		check(node.mode == "post", "点别家的城不生效，仍在选城")
		node.map.city_clicked.emit(far)
		stage = 4
		t = 0.0
		set_meta("far", far)
	elif stage == 4 and t > 0.6:
		var ok := false
		for x in G.my_gens():
			if G.gens[x].has("convoy") and str(G.gens[x].convoy.to) == str(get_meta("far")):
				ok = true
		check(ok and node.mode == "court" and node.list_win != null, "在地图上点城后将领领命调兵，回到将领面板")
		check(find("停止调兵") != null and find("调兵→") != null, "面板上显示调兵去向，并有“停止调兵”按钮")
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", "2.png"))
		G.cities[str(G.player.city)].troops = 600
		for x in G.my_gens():
			if G.gens[x].has("convoy"):
				G._convoy_plan(x)
		node._set_mode("")
		G.leave_city()
		G.advance(1.2)
		node.refresh()
		stage = 5
		t = 0.0
	elif stage == 5 and t > 1.0:
		var seen := false
		for id in node.map.party_nodes:
			var wp = root.get_node("World").find(id)
			if wp != null and wp.kind == "convoy":
				seen = true
				print("    地图标签：", node.map.party_nodes[id].label.text)
		check(seen, "大地图上画出了调兵队")
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", "3.png"))
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
