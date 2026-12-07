extends SceneTree
# 敌军打你的城前先在城外扎营： godot --headless --path . -s tools/camp_siege_test.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(_d: float) -> bool:
	var G = root.get_node("Game")
	var W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	for round in 2:
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		var me := str(G.player.f)
		for c in G.faction_cities(me):
			G.cities[c].f = "player"
		G.factions["player"] = G.factions[me].duplicate(true)
		G.player.f = "player"
		var mine := ""
		var foe := ""
		for c in G.faction_cities("player"):
			for n in G.adj[c]:
				if str(G.cities[n].f) != "player" and G.factions.has(str(G.cities[n].f)):
					mine = c
					foe = n
		var ff := str(G.cities[foe].f)
		G.cities[foe].troops = 3000
		G.cities[mine].troops = 200
		G.declare_war(ff, "player", true)
		G.autopilot = false
		G.player.in_city = false
		G.player["pos"] = [float(G.cities[mine].lon) + 3.0, float(G.cities[mine].lat) + 3.0]
		var army: Dictionary = G.launch_army(foe, mine)
		var t := 0.0
		var camp_at := -1.0
		var done_at := -1.0
		while t < 60.0 and done_at < 0.0:
			W.step(0.25)
			t += 0.25
			if camp_at < 0.0 and army.has("camp"):
				camp_at = t
				check(str(G.cities[mine].f) == "player" and W.parties.has(army), "%s军到了%s城外先扎营（第 %.1f 天，定 %.1f 天后攻城），城还在你手里" % [ff, mine, t, float(army.camp)])
				check(W.pos_of(army).distance_to(W.city_pos(mine)) > 0.2, "营扎在城外（离城 %.2f 度）" % W.pos_of(army).distance_to(W.city_pos(mine)))
				check("\n".join(G.log_lines).contains("【围城】"), "左下角有【围城】通报")
				if round == 1:      # 你赶回城里
					G.player.city = mine
					G.player.in_city = true
			if not W.parties.has(army):
				done_at = t
		if round == 0:
			check(camp_at > 0.0 and done_at - camp_at >= 3.0 and done_at - camp_at <= 4.3, "你没回去：扎营 %.1f 天后开打" % (done_at - camp_at))
			check(str(G.cities[mine].f) == ff and G.pending_battle == null, "城破（敌 3000 对 200）")
		else:
			check(camp_at > 0.0 and done_at - camp_at <= 0.5, "你赶回城里：敌军随即攻城（%.2f 天内）" % (done_at - camp_at))
			check(G.pending_battle != null and int(G.pending_battle.player_side) == 1 and str(G.pending_battle.to) == mine, "轮到你亲自守城")
		G.pending_battle = null
	print("FAILS ", fails)
	quit(fails)
	return true
