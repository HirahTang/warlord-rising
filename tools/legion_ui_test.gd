extends SceneTree
# 军团界面（需要窗口，存截图到 OUT）： godot --path . -s tools/legion_ui_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
var a := ""
var foe := ""
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func shot(n: String) -> void:
	root.get_texture().get_image().save_png(OS.get_environment("OUT") + "/" + n + ".png")
func btn(key: String) -> Button:
	for b in node.find_children("*", "Button", true, false):
		if b.is_visible_in_tree() and not b.is_queued_for_deletion() and b.text.contains(key):
			return b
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
		G.factions.erase(me)
		G.player.f = "player"
		G.player.gold = 3000
		for n in G.adj["陈留"]:
			var o := str(G.cities[n].f)
			if o != "player" and G.factions.has(o):
				if foe == "":
					foe = o
				if not G.at_war("player", o):
					G.declare_war("player", o, true)
		G.notices.clear()
		a = G.my_gens().filter(func(g): return not G.is_gov_gen(g))[0]
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node.sel_gen = a
		node._open_page("court")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.6:
		var b := btn("诏令组建军团")
		check(b != null and not b.disabled, "将领面板有“诏令组建军团”")
		shot("lg1_court")
		if b != null:
			b.pressed.emit()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		check(node.mode == "post" and node.map.targets.has("陈留"), "进入地图选城，亮圈 %d 座" % node.map.targets.size())
		shot("lg2_pick")
		node._on_city("陈留")
		stage = 4
		t = 0.0
	elif stage == 4 and t > 0.6:
		if node.post_mode == "legion2":
			check(btn("讨伐") != null, "挨着多家敌国：再选讨伐谁")
			shot("lg3_foe")
			btn("讨伐").pressed.emit()
		stage = 5
		t = 0.0
	elif stage == 5 and t > 0.6:
		check(G.my_legions().size() == 1 and not G.legion_of(a).is_empty(), "军团建成")
		check(btn("拨给军资 100") != null and btn("解散") != null, "面板出现拨款、解散按钮")
		shot("lg4_done")
		G.cities["陈留"].troops = 800
		G._my_legion_month()
		print("    ", G.legion_text(G.my_legions()[0]).replace("\n", " "), "　上书 ", G.offers().size())
		node._set_mode("")
		node._pump()
		stage = 6
		t = 0.0
	elif stage == 6 and t > 0.8:
		check(btn("准：拨") != null, "请饷上书弹出")
		shot("lg5_ask")
		print("FAILS ", fails)
		quit(fails)
		return true
	return false
