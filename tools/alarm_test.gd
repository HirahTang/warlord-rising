extends SceneTree
# 自家城被打时左下角有没有通报： godot --headless --path . -s tools/alarm_test.gd
func _process(_d: float) -> bool:
	var G = root.get_node("Game")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	G.new_game("sanguo")
	G.player.name = "测试"
	G.enlist("陈留")
	var me := str(G.player.f)
	for c in G.faction_cities(me):
		G.cities[c].f = "player"
	G.factions["player"] = G.factions[me].duplicate(true)
	G.player.f = "player"
	var fails := 0
	var mine := ""
	var foe := ""
	for c in G.faction_cities("player"):
		for n in G.adj[c]:
			if str(G.cities[n].f) != "player" and G.factions.has(str(G.cities[n].f)):
				mine = c
				foe = n
	if not G.is_lord() or mine == "":
		print("  FAIL 没能搭出君主局面 lord=", G.is_lord(), " mine=", mine)
		quit(1)
		return true
	G.player.in_city = false
	for won in [false, true]:
		G.cities[foe].troops = 3000 if won else 60
		G.cities[mine].troops = 40 if won else 900
		G.declare_war(str(G.cities[foe].f), "player", true)
		var n0: int = G.log_lines.size()
		var army: Dictionary = G.launch_army(foe, mine)
		G.army_arrive(army)
		var txt := "\n".join(G.log_lines.slice(maxi(0, n0 - 3)))
		var want := "【失守】" if won else "【守住】"
		var ok := txt.contains("【兵临城下】") and txt.contains(want)
		print("  ok   " if ok else "  FAIL ", "敌军来攻（", "破城" if won else "被击退", "）：通报栏有【兵临城下】和", want)
		if not ok:
			fails += 1
			print(txt)
		else:
			for l in G.log_lines.slice(maxi(0, G.log_lines.size() - 4)):
				if l.contains("【"):
					print("       ", l)
	print("FAILS ", fails)
	quit(fails)
	return true
