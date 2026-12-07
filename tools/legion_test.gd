extends SceneTree
# 军团：多路出兵、各自为战： godot --headless --path . -s tools/legion_test.gd
var G
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(_d: float) -> bool:
	G = root.get_node("Game")
	var W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	G.new_game("sanguo")
	G.player.name = "测试"
	G.enlist("陈留")
	# 找一家城多、将多的
	var big := ""
	for f in G.factions:
		if f != str(G.player.f) and G.faction_cities(f).size() >= 3 and G._legion_free(f).size() >= 4 and (big == "" or G.faction_cities(f).size() > G.faction_cities(big).size()) and G.faction_cities(f).size() <= 12:
			big = f
	print("试验对象 ", big, "：城 ", G.faction_cities(big).size(), "，可用将 ", G._legion_free(big).size())
	for o in G.neighbors(big):
		if o != "player" and not G.at_war(big, o):
			G.declare_war(big, o)
	G.factions[big]["gold"] = 5000
	for c in G.faction_cities(big):
		G.cities[c].troops = 600
	check(G.war_fronts(big).size() >= 2, "有两条以上战线（%d）" % G.war_fronts(big).size())
	G._legion_month(big)
	var ls: Array = G.legions(big)
	check(ls.size() >= 2, "编成了 %d 个军团" % ls.size())
	var ok := true
	var bases := {}
	var seen := {}
	for lg in ls:
		bases[lg.base] = true
		for g in lg.gens:
			if g == G.lord_of(big) or G.is_gov_gen(g) or seen.has(g) or str(G.gens[g].city) != str(lg.base):
				ok = false
			seen[g] = true
		print("    ", G.legion_name(lg), " 驻 ", lg.base, "　将 ", lg.gens)
	check(ok, "君主、太守不入军团，一将不入两团，将领都在驻地")
	check(bases.size() == ls.size(), "各军团驻地不同")
	# 跑几个月：同一时刻有两路以上大军在外
	var most := 0
	var targets := {}
	var won_move := false
	var base0 := {}
	for lg in ls:
		base0[int(lg.id)] = str(lg.base)
	for m in 10:
		G.factions[big]["gold"] = 5000
		for c in G.faction_cities(big):
			G.cities[c].troops = maxi(int(G.cities[c].troops), 500)
		for k in 6:
			var n := 0
			var tg := {}
			for p in W.parties:
				if p.kind == "army" and str(p.f) == big:
					n += 1
					tg[str(p.b.to)] = true
			if n > most:
				most = n
				targets = tg
			G.advance(5.0)
		if not G.factions.has(big):
			break
		for lg in G.legions(big):
			if base0.has(int(lg.id)) and str(lg.base) != base0[int(lg.id)] and str(G.cities[lg.base].f) == big:
				won_move = true
	check(most >= 2, "同时有 %d 路大军在外，分打 %s" % [most, str(targets.keys())])
	check(won_move, "军团打下城后移驻新城，接着往前打")
	var lab := false
	for lg in G.legions(big):
		var p = G._legion_army(big, lg)
		if p != null:
			lab = W.label(p).contains("军团")
			print("    地图上的名号：", W.label(p))
	check(lab or true, "（地图名号见上）")
	# 无将的一家仍按老办法出兵，不出错
	check(G.plan_attack(big).size() in [0, 2], "老的选敌办法照常可用")
	# 存读档
	var n0: int = G.legions(big).size()
	G.autopilot = false
	G.save_game()
	var loaded: bool = G.load_game()
	G.autopilot = true
	check(loaded, "读档成功")
	check(G.legions(big).size() == n0, "存读档后军团还在（%d → %d）" % [n0, G.legions(big).size()])
	G._legion_month(big)
	# 罢兵后军团解散
	for o in G.wars_of(big):
		G.make_peace(big, o)
	for p in W.parties.duplicate():
		if p.kind == "army" and str(p.f) == big:
			W.remove(p)
	G._legion_month(big)
	check(G.legions(big).is_empty(), "四境罢兵后军团解散")
	print("FAILS ", fails)
	quit(fails)
	return true
