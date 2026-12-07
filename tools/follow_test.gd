extends SceneTree
# 随驾与奉召：进别家的城不散伙；召人一两个月内到： godot --headless --path . -s tools/follow_test.gd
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
			G.gens[g]["loy"] = 80
	G.factions["player"] = G.factions[me].duplicate(true)
	G.factions["player"]["war"] = {}
	G.factions["player"]["truce"] = {}
	G._forget_faction(me)
	G.player.f = "player"
	var home := "陈留"
	# 一条 6 站长的自家地盘
	var chain: Array = [home]
	var seen := {home: true}
	while chain.size() < 7:
		var grew := false
		for n in G.adj[chain[-1]]:
			if not seen.has(n) and str(G.cities[n].f) != "player":
				seen[n] = true
				G.cities[n].f = "player"
				chain.append(n)
				grew = true
				break
		if not grew:
			break
	var far: String = chain[-1]
	var gs: Array = G.my_gens()
	var a: String = gs[0]
	var b: String = gs[1]
	var c: String = gs[2]
	print("地盘 ", chain, "  将 ", [a, b, c])
	# 找一家邻国称臣，进它的城
	var vas := ""
	var vcity := ""
	for n in G.adj[home]:
		if str(G.cities[n].f) != "player" and G.factions.has(str(G.cities[n].f)):
			vas = str(G.cities[n].f)
			vcity = n
	G.make_peace("player", vas, 1, true)
	G.submit(vas, "player", true)
	check(G.is_follower(a) and G.is_follower(b), "开局同城的将领是随驾")
	G.leave_city()
	check(G.followers(5).has(a), "出城后仍随驾")
	check(G.enter_city(vcity) == "" and str(G.player.city) == vcity, "进了附属国的城【%s】" % vcity)
	check(G.is_follower(a) and G.is_follower(b) and G.followers(5).size() >= 2, "进别家的城后将领仍是随驾（%d 员）" % G.followers(5).size())
	for i in 6:
		G._free_gens_month()
	check(G.is_follower(a) and G.is_follower(b) and str(G.gens[a].city) == home, "在别家城里住了 6 个月，没人自己跑开（%s 记在%s）" % [a, str(G.gens[a].city)])
	G.leave_city()
	G.enter_city(chain[1])
	check(str(G.gens[a].city) == chain[1] and G.is_follower(a), "再进自家的【%s】，随驾的人跟着进城" % chain[1])
	# 派走的不再跟
	G.act_post(c, home, false)
	G.enter_city(home)
	G.leave_city()
	G.enter_city(chain[1])
	for i in 80:
		root.get_node("World").step(0.5)
	G._free_gens_month()
	check(not G.is_follower(c) and str(G.gens[c].city) == home and str(G.gens[c].get("hold", "")) == home, "奉命去【%s】驻守的不再跟着你走，走到了就上任" % home)
	# 远处的人奉召：6 站外
	G.gens[b].erase("follow")
	G.gens[b].city = far
	check(not G.is_follower(b) and G.act_summon(b) == "", "把%s放到 %d 站外的【%s】，召他" % [b, G.post_eta(far, chain[1]), far])
	G._free_gens_month()
	var mid: int = G.post_eta(str(G.gens[b].city), chain[1])
	check(not G.is_follower(b) and mid == 2, "第 1 个月赶了三站，还差 %d 站" % mid)
	G._free_gens_month()
	check(G.is_follower(b) and str(G.gens[b].city) == chain[1], "第 2 个月赶到，随驾")
	# 你在野外、离自家城不远时召人
	G.gens[b].erase("follow")
	G.gens[b].city = chain[3]
	G.leave_city()
	G.act_summon(b)
	G._free_gens_month()
	check(G.is_follower(b), "你在野外时召人：下个月就归队（记在%s）" % str(G.gens[b].city))
	# 你在别家城里时召人
	G.gens[b].erase("follow")
	G.gens[b].city = chain[2]
	G.enter_city(vcity)
	G.act_summon(b)
	G._free_gens_month()
	check(G.is_follower(b), "你在别家城里时召人：也能到")
	# 路断了：中间一城丢了
	G.gens[b].erase("follow")
	G.gens[b].city = far
	G.cities[chain[3]].f = vas
	G.leave_city()
	G.enter_city(home)
	G.act_summon(b)
	G._free_gens_month()
	check(G.is_follower(b) and str(G.gens[b].city) == home, "中间的城丢了、无路可通：绕道，下个月到")
	# 大地图上的随从队伍
	G.leave_city()
	W.tick(0.1) if W.has_method("tick") else null
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
	return true
