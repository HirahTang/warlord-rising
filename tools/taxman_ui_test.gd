extends SceneTree
# 将领面板里的“令其代收村税”（需要窗口）： SHOT=/path/x.png godot --path . -s tools/taxman_ui_test.gd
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
		# 主公所在兵多，别的城兵少、对面兵多：有城吃亏，也有余兵可调
		for v in G.villages:
			if G.village_f(v) == "player":
				G.villages[v]["owner"] = ""
				G.villages[v]["due"] = G.tax_month(v) * 3
		node.refresh()
		var b := find("令其代收村税")
		check(b != null, "选中将领后有“令其代收村税…”按钮")
		if b != null:
			b.pressed.emit()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		var ok := false
		for x in G.my_gens():
			if G.gens[x].has("tax"):
				ok = true
		check(ok and node.mode == "court" and node.list_win != null, "一按就领命收税，不用选城，仍在将领面板")
		check(find("停止代收村税") != null and find("收税→") != null, "面板上显示收税去向，并有“停止代收村税”按钮")
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", "2.png"))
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
		check(seen, "大地图上画出了收税队")
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", "3.png"))
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
