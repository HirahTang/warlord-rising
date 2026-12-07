extends SceneTree
# 军饷粮草士气、同伴、擂台、对话与三个表格窗口： godot --path . -s tools/camp_test.gd   （需要窗口）
var G
var W
var t := 0.0
var total := 0.0
var stage := 0
var node = null
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func shot(n: String) -> void:
	root.get_texture().get_image().save_png("user://camp_%s.png" % n)
func _process(d: float) -> bool:
	t += d
	total += d
	if total > 200.0:
		print("  FAIL 超时")
		quit(1)
		return true
	if stage == 0:
		G = root.get_node("Game")
		W = root.get_node("World")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.begin_at("洛阳")
		G.notices.clear()
		for p in W.parties.duplicate():
			W.remove(p)
		G.player.lead = 12
		G.grant_squad(60)
		G.player.gold = 500
		# 军饷：七天一发
		var w: int = G.weekly_wage()
		var g0: int = int(G.player.gold)
		var gr0: int = G.grain()
		G.advance(7.0)
		check(w > 0 and int(G.player.gold) == g0, "军饷不再七天一发")
		G._pay_wages()
		check(int(G.player.gold) == g0 - w, "月初发一次饷：%d 金" % w)
		check(G.grain() < gr0 and G.food_days() >= 0, "粮在吃：%d → %d 份" % [gr0, G.grain()])
		# 断粮、欠饷：士气掉，有人开小差
		G.player.goods.erase("grain")
		G.player.gold = 0
		var m0: int = G.morale()
		var n0: int = G.squad_size()
		G.advance(14.0)
		check(G.morale() < m0 - 20 and G.squad_size() < n0, "断粮又欠饷：士气 %d → %d，开小差 %d 人" % [m0, G.morale(), n0 - G.squad_size()])
		check(G.rout_frac() > 0.3, "士气低，战场上剩三成半就溃")
		G.notices.clear()
		G.player.gold = 3000
		G.player.goods["grain"] = 20
		var m1: int = G.morale()
		check(G.act_feast().contains("+12") and G.morale() == mini(100, m1 + 12), "犒赏三军：士气 +12")
		# 同伴
		while G.comp_offer().is_empty():
			G.month += 3
		var cd: Dictionary = G.comp_offer()[0]
		g0 = int(G.player.gold)
		var msg: String = G.act_hire_comp(str(cd.name))
		check(G.comps().size() == 1 and int(G.player.gold) == g0 - int(cd.fee) and G.comp_offer().filter(func(x): return x.name == cd.name).is_empty(), "酒肆里结识同伴 %s（武 %d）" % [str(cd.name), int(cd.war)])
		G.leave_city()
		var p2: Dictionary = W.add("bandit", "", "黑山贼", W.player_pos(), 12, {})
		G.fight_party(p2)
		check(G.pending_battle.def_gens.has(str(cd.name)), "同伴随你上阵")
		G.pending_battle = null
		W.remove(p2)
		G.enter_city("洛阳")
		# 擂台
		check(G.act_arena(3) == "" and G.pending_battle != null and G.pending_battle.type == "arena", "上擂台：一对三")
		g0 = int(G.player.gold)
		var n1: int = G.squad_size()
		G.finish_battle({"winner": 1, "att_left": 0, "def_left": 1, "kills": 3, "gen_kills": 0, "hp_pct": 0.5, "player_down": false, "loot": [], "squad": [], "gens_down": []})
		check(int(G.player.gold) == g0 + 75 and G.squad_size() == n1 and G.arena_done() and G.player.in_city, "打赢拿彩头 75 金，部下不受牵连，每月一回")
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node._set_mode("hire")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.2:
		check(node.win_pic.get_child_count() == 1 and node.win_acts.get_child_count() == 2, "募兵窗口：左边兵种全身像与招募按钮，右边表格")
		shot("hire")
		node._set_mode("tavern")
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		while G.comp_offer().is_empty():
			G.month += 3
		node.refresh()
		var found = null
		for b in node.actions.get_children():
			if b is Button and b.text.contains("搭话"):
				found = b
		check(found != null, "酒肆里有游侠可搭话")
		if found != null:
			found.pressed.emit()
		stage = 4
		t = 0.0
	elif stage == 4 and t > 1.2:
		check(node.msg_overlay != null and node.portraits.size() >= 1, "对话框带头像")
		shot("dialog")
		var btns: Array = node.msg_overlay.find_children("*", "Button", true, false)
		btns[1].pressed.emit()
		# 做一回君主，看将领与外交
		G.player.f = "player"
		if not G.factions.has("player"):
			G.factions["player"] = {"name": "韩", "color": "#c04040"}
		G.cities["洛阳"].f = "player"
		for g in G.city_gens("洛阳"):
			pass
		var moved := 0
		for g in G.gens:
			if moved < 4 and str(G.gens[g].city) == "洛阳":
				G._join(g, "player", "洛阳")
				moved += 1
		node.mode = "court"
		node.sel_gen = G.my_gens()[0] if not G.my_gens().is_empty() else ""
		node.refresh()
		stage = 5
		t = 0.0
	elif stage == 5 and t > 1.2:
		check(G.is_lord() and node.win_pic.get_child_count() == 1 and node.win_acts.get_child_count() >= 2, "将领窗口：左边头像、详情、操作，右边表格（%d 行）" % node.actions.get_child_count())
		shot("court")
		node.mode = "diplo"
		node.sel_f = G.other_factions()[0]
		node.refresh()
		stage = 6
		t = 0.0
	elif stage == 6 and t > 1.2:
		check(node.win_pic.get_child_count() == 1 and node.win_acts.get_child_count() >= 2, "外交窗口：左边君主头像与操作，右边各国表格")
		shot("diplo")
		node.mode = "arena"
		node.refresh()
		stage = 7
		t = 0.0
	elif stage == 7 and t > 1.0:
		shot("arena")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
