extends SceneTree
# 附属国：贡赋几成、忠诚、讨伐；亲兵分批上阵低级先上： godot --headless --path . -s tools/vassal_test.gd
var fails := 0
var G
var stage := 0
var node = null
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(_d: float) -> bool:
	if stage == 1:
		# 亲兵分批：先上场的等级都不高于后队的
		var on_lv := 0
		var first: Array = []
		for u in node.units[node.pteam]:
			if u.in_squad:
				first.append(G.elv(G.player.squad[u.roster_i]))
		var later: Array = []
		for i in range(node.next_roster, node.ridx.size()):
			later.append(G.elv(G.player.squad[node.ridx[i]]))
		for x in first:
			on_lv = maxi(on_lv, x)
		var lo := 99
		for x in later:
			lo = mini(lo, x)
		check(not later.is_empty() and on_lv <= lo, "亲兵分批上阵：先上场 %d 人最高 %d 级，后队 %d 人最低 %d 级" % [first.size(), on_lv, later.size(), lo if lo < 99 else -1])
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	G = root.get_node("Game")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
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
	var nb: Array = G.neighbors("player")
	var a: String = nb[0]
	var b: String = nb[1]
	G.submit(a, "player", true)
	G.submit(b, "player", true)
	var inc: int = G.realm_income(a)
	check(G.overlord(a) == "player" and G.vassal_loy(a) == 60 and G.vassal_tribute(a) == int(inc * 0.2), "称臣后：忠诚 60，贡赋两成 = %d 金（岁入 %d）" % [G.vassal_tribute(a), inc])
	var t0: int = G.vassal_loy_target(a)
	for i in 20:
		G.act_vassal_rate(a, 1)
	check(G.vassal_tribute(a) == inc and is_equal_approx(G.vassal_rate(a), 1.0), "贡赋可一路加到十成：每月 %d 金" % G.vassal_tribute(a))
	check(G.vassal_loy(a) == 20 and G.vassal_loy_target(a) < t0 - 50, "加了八成：忠诚 60 → %d，底线 %d → %d" % [G.vassal_loy(a), t0, G.vassal_loy_target(a)])
	var g0 := int(G.player.gold)
	G._tribute_month()
	check(int(G.player.gold) - g0 == inc + G.vassal_tribute(b), "月底进账 = 两家贡赋之和 %d" % (inc + G.vassal_tribute(b)))
	G.factions[a]["gold"] = 0
	var tr: int = G.realm_troops(a)
	G._realm_economy()
	check(G.treasury(a) == 0, "交十成贡赋的附属国自己攒不下钱（府库 %d，兵 %d → %d）" % [G.treasury(a), tr, G.realm_troops(a)])
	var left := false
	for i in 60:
		G._vassal_loy_month()
		if G.overlord(a) != "player":
			left = true
			break
	check(left and G.at_war("player", a), "忠诚太低：%s叛离，两家开战" % G.fname(a))
	check(G.overlord(b) == "player", "贡赋两成的%s还在（忠诚 %d，底线 %d）" % [G.fname(b), G.vassal_loy(b), G.vassal_loy_target(b)])
	G.act_vassal_rate(b, -1)
	check(is_equal_approx(G.vassal_rate(b), 0.1), "贡赋可减到一成")
	G.act_vassal_rate(b, -1)
	check(is_equal_approx(G.vassal_rate(b), 0.1), "不能低于一成")
	var lb: int = G.vassal_loy(b)
	G.player.gold = 500
	G.act_envoy_gift(b)
	check(G.vassal_loy(b) == mini(100, lb + 5), "给附属国送礼：忠诚 +5")
	# 讨伐
	var c: String = nb[2]
	G.make_peace("player", c, 1, true)
	G.submit(c, "player", true)
	var lc: int = G.vassal_loy(c)
	var msg: String = G.act_attack_vassal(b)
	check(G.overlord(b) == "" and G.at_war("player", b) and msg.contains("讨伐"), "讨伐附属国：废约、开战")
	check(G.vassal_loy(c) == lc - 15, "别的附属国忠诚 -15（%d → %d）" % [lc, G.vassal_loy(c)])
	check(G.act_attack_vassal(a) != "" and not G.act_attack_vassal(a).contains("讨伐"), "不是附属国的不能“讨伐”")
	# 亲兵分批上阵
	G.player.rank = 6
	G.player.lead = 99
	G.grant_squad(320)      # 比一方上场的名额（约 240）多，才分得出先后
	for i in G.player.squad.size():
		G.player.squad[i].xp = [0, 40, 120, 0, 300, 60][i % 6]
	G.cities["陈留"].troops = 900
	var foe := ""
	for n in G.adj["陈留"]:
		if str(G.cities[n].f) != "player":
			foe = n
	G.cities[foe].troops = 900
	var bt: Dictionary = G.make_battle("陈留", foe)
	bt.player_side = 0
	G.pending_battle = bt
	G.last_result = null
	node = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(node)
	print("  场上 ", node.units[node.pteam].size(), "，后队 ", node.pool[node.pteam], "，亲兵 ", node.ridx.size(), "，已上 ", node.next_roster)
	stage = 1
	return false
