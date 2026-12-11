extends SceneTree
# 将领多时“一并赏赐”不该闪退（需要窗口）： godot --path . -s tools/gift_all_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
var gold0 := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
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
		var a: String = G.my_gens()[0]
		for i in (int(OS.get_environment("N")) if OS.has_environment("N") else 300):      # 后期的规模：几百员将
			G.gens["测试将%d" % i] = G.gens[a].duplicate(true)
		for g in G.my_gens():
			G.gens[g]["loy"] = 60
		G.player.gold = 99999
		gold0 = int(G.player.gold)
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node._open_page("court")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.6:
		var hit: Button = null
		for b in node.find_children("*", "Button", true, false):
			if b.is_visible_in_tree() and b.text.contains("赏全体"):
				hit = b
		check(hit != null, "有一并赏赐的按钮（%s）" % (hit.text if hit != null else ""))
		if hit != null:
			hit.pressed.emit()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 3.0:
		var n: int = G.my_gens().size()
		var up := 0
		for g in G.my_gens():
			if int(G.gens[g].loy) > 60:
				up += 1
		check(up == n and int(G.player.gold) == gold0 - 50 * n, "%d 员将都得了赏，花了 %d 金，没有闪退" % [n, gold0 - int(G.player.gold)])
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
