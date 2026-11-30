extends SceneTree
# 酒肆： godot --path . -s tools/tavern_test.gd   （需要窗口；截图存 user://win_tavern.png）
var G
var t := 0.0
var stage := 0
var node = null
var fails := 0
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
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist("洛阳")
		G.notices.clear()
		G.player.gold = 2000
		# 找一个有佣兵的月份
		var o: Dictionary = G.merc_offer()
		while o.is_empty():
			G.month += 1
			o = G.merc_offer()
		var n0: int = G.squad_size()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		node._set_mode("tavern")
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.5:
		root.get_texture().get_image().save_png("user://win_tavern.png")
		var o: Dictionary = G.merc_offer()
		var n0: int = G.squad_size()
		var g0: int = int(G.player.gold)
		var msg: String = G.act_hire_mercs()
		var got: int = G.squad_size() - n0
		check(got == int(o.n) and int(G.player.gold) == g0 - got * int(o.each), "雇佣兵：" + msg)
		check(G.level_of(int(G.player.squad[-1].xp)) == int(o.lv), "佣兵是练过的（%s）" % str(o.name))
		check(G.merc_offer().is_empty(), "雇走了，这个月不再有")
		G.prisoners()["spear:2"] = 3
		G.prisoners()["bandit:0"] = 5
		var want: int = G.ransom_total()
		g0 = int(G.player.gold)
		check(want == 3 * 48 + 5 * 12 and G.act_ransom_all() != "" and int(G.player.gold) == g0 + want and G.prisoners_n() == 0, "赎金贩子收走全部俘虏，得 %d 金" % want)
		var v0: int = G.volunteers()
		check(G.act_drinks().contains("8") and G.volunteers() == v0 + 8 and G.act_drinks().contains("已经"), "请酒：来投军的多 8 人，一月一回")
		check(G.act_tavern_rumor().contains("酒肆"), "打听到消息")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
