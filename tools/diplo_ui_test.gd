extends SceneTree
# 外交面板两页按钮、来使弹窗（需要窗口）： godot --path . -s tools/diplo_ui_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
var a := ""
var b := ""
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func find(txt: String) -> Button:
	for x in root.find_children("*", "Button", true, false):
		if x.is_visible_in_tree() and x.text.contains(txt):
			return x
	return null
func shot(tag: String) -> void:
	root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", tag + ".png"))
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
		G.factions["player"]["war"] = {}
		G.factions["player"]["truce"] = {}
		G._forget_faction(me)
		G.player.f = "player"
		G.player.gold = 2000
		var nb: Array = G.neighbors("player")
		a = nb[0]
		b = nb[1]
		G.declare_war("player", a, true)
		G.make_peace("player", b, 1, true)
		G.dip(b).pact = 24
		G.dip(b).rel = 60
		G.make_peace(b, a, 1, true)
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node.sel_f = a
		node._open_page("diplo")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.5:
		check(find("遣使议和") != null and find("赔款求和") != null and find("索款议和") != null, "交战国：三种议和条件都在")
		check(find("更多手段") != null, "有“更多手段…”")
		shot("1")
		find("更多手段").pressed.emit()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.5:
		check(find("劝其称臣") != null and find("返回") != null, "更多手段页：劝降、返回")
		check(find("离间") != null or G.discord_targets(a).is_empty(), "更多手段页：离间（可挑的对象 %d 家）" % G.discord_targets(a).size())
		shot("2")
		node._pick_f(b)
		stage = 4
		t = 0.0
	elif stage == 4 and t > 0.5:
		check(find("续盟两年") != null and find("开互市两年") != null, "盟友：续盟、互市")
		shot("3")
		find("更多手段").pressed.emit()
		stage = 5
		t = 0.0
	elif stage == 5 and t > 0.5:
		check(find("邀其共伐") != null and find("撕毁盟约") != null, "盟友的更多手段：邀其共伐、撕毁盟约")
		shot("4")
		node._set_mode("")
		G.offers().append({"kind": "demand", "f": a, "gold": 300})
		G.make_peace("player", a, 1, true)
		G.factions["player"].truce.erase(a)
		G.factions[a].truce.erase("player")
		node._pump()
		stage = 6
		t = 0.0
	elif stage == 6 and t > 0.6:
		check(node.msg_overlay != null and find("忍辱纳金") != null and find("斥退来使") != null, "来使弹窗：两个选项")
		shot("5")
		find("斥退来使").pressed.emit()
		stage = 7
		t = 0.0
	elif stage == 7 and t > 0.6:
		check(G.at_war("player", a) and G.offers().is_empty(), "斥退来使后对方宣战")
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
