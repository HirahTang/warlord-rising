extends SceneTree
# 你的军团：诏令组建、请饷、自己找仗打： godot --headless --path . -s tools/mylegion_test.gd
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
	var home := str(G.player.city)
	G.cities[home].troops = 800
	var foe := ""
	for n in G.adj[home]:
		if str(G.cities[n].f) != "player" and G.factions.has(str(G.cities[n].f)):
			foe = str(G.cities[n].f)
			break
	var ms: Array = G.my_gens().filter(func(g): return not G.is_gov_gen(g))
	var a: String = ms[0]
	var b: String = ms[1]
	print("君主 ", G.is_lord(), "　驻地 ", home, "　敌 ", foe, "　将 ", a, "、", b)
	for o in G.wars_of("player"):
		G.make_peace("player", o)
	check(G.legion_bases().is_empty() and G.act_legion_form(a, home, foe) != "", "没开战时不能组军团")
	G.declare_war("player", foe)
	check(G.legion_bases().has(home) and G.legion_foes(home).has(foe), "开战后%s是可选的边城" % home)
	check(G.act_legion_form(a, home, foe) == "", "诏令%s组建军团" % a)
	var lg: Dictionary = G.my_legions()[0]
	check(G.legion_of(a) == lg and str(G.gens[a].city) == home and not G.is_follower(a), "主帅到驻地，不再随驾")
	check(G.act_legion_form(a, home, foe) != "", "已在军团的不能再组")
	check(G.act_legion_join(b, int(lg.id)) == "" and lg.gens.size() == 2, "%s编入军团" % b)
	print("    ", G.role_text(a), " / ", G.role_text(b))
	# 没军资：上书请饷
	G._my_legion_month()
	var asked := false
	for o in G.offers():
		if str(o.kind) == "legion":
			asked = true
	check(asked and G._legion_army("player", lg) == null, "军资不够不出兵，上书请饷")
	if asked:
		print("    ", G.offer_text(G.offers()[0]).replace("\n", " "))
		var g0 := int(G.player.gold)
		var want := int(G.offers()[0].gold)
		var msg: String = G.answer_offer(true)
		check(int(G.player.gold) == g0 - want and int(lg.gold) == want, "准了：府库 -%d，军资 +%d" % [want, want])
	var t0 := int(G.cities[home].troops)
	G._my_legion_month()
	var army = G._legion_army("player", lg)
	check(army != null, "拿到钱后自行出兵")
	if army != null:
		print("    ", W.label(army), " ", int(army.men), " 人 → ", army.b.to, "　军资余 ", int(lg.gold), "　", G.legion_text(lg).replace("\n", " "))
		check(str(G.cities[army.b.to].f) == foe, "打的是指定讨伐的那一家")
		check(int(army.men) > t0 - int(G.cities[home].troops), "带走守军并用军资添募了新兵（%d > %d）" % [int(army.men), t0 - int(G.cities[home].troops)])
		check(G.act_legion_disband(int(lg.id)) != "", "征途中不能解散")
		var target := str(army.b.to)
		G.cities[target].troops = 20      # 保证打得下
		for k in 30:
			G.advance(3.0)
			if G._legion_army("player", lg) == null:
				break
		G.notices.clear()
		check(str(G.cities[target].f) == "player", "军团攻克%s" % target)
		check(str(lg.base) == target and str(G.gens[a].city) == target and G.legion_of(a) == lg and G.legion_of(b) == lg, "全军移驻新城，仍是一个军团")
		check(int(lg.gold) >= 60, "缴获充作军资（%d）" % int(lg.gold))
	# 不准请饷：扣忠诚
	lg.gold = 0
	lg.asked = -99
	lg.rest = 0
	G.offers().clear()
	if not G.at_war("player", foe):
		G.declare_war("player", foe)
	var base := str(lg.base)
	G.cities[base].troops = 600
	G._my_legion_month()
	if not G.offers().is_empty() and str(G.offers()[0].kind) == "legion":
		var l0 := int(G.gens[lg.leader].get("loy", 50))
		G.answer_offer(false)
		check(int(G.gens[lg.leader].get("loy", 50)) == l0 - 2 and G._legion_army("player", lg) == null, "驳回请饷：主帅忠诚 -2，按兵不动")
	else:
		print("    （这回没请饷：", G.legion_text(lg).replace("\n", " "), "）")
	# 召回一员：离开军团
	G.act_summon(b)
	check(G.legion_of(b).is_empty(), "召回%s，他就离了军团" % b)
	# 直接拨款、解散退款
	for p in W.parties.duplicate():
		if p.kind == "army":
			W.remove(p)
	G.act_legion_fund(int(lg.id), 200)
	var g1 := int(G.player.gold)
	var lgold := int(lg.gold)
	check(G.act_legion_disband(int(lg.id)) == "" and G.my_legions().is_empty() and int(G.player.gold) == g1 + lgold, "解散：军资 %d 缴回府库" % lgold)
	check(str(G.gens[a].get("hold", "")) != "", "解散后将领留驻原地")
	# 存读档
	G.act_legion_form(a, str(G.gens[a].city), foe) if G.legion_bases().has(str(G.gens[a].city)) else ""
	var n0: int = G.my_legions().size()
	G.autopilot = false
	G.save_game()
	var loaded: bool = G.load_game()
	G.autopilot = true
	check(loaded, "读档成功")
	check(G.my_legions().size() == n0 and (n0 == 0 or not G.legion_of(a).is_empty()), "存读档后军团还在（%d）" % n0)
	# 军团不限将领数：把麾下能编的都编进去
	if n0 > 0:
		var big: Dictionary = G.my_legions()[0]
		var others: Array = G.faction_cities("player")
		for i in 7:      # 人不够就添几员
			var nm := "测试将%d" % i
			G.gens[nm] = G.gens[a].duplicate(true)
			G.gens[nm].erase("road")
			G.gens[nm]["gov"] = ""
			G.gens[nm].city = others[0]
		var joined := 0
		for g in G.my_gens():
			if G.legion_of(g).is_empty() and not G.is_gov_gen(g) and G.act_legion_join(g, int(big.id)) == "":
				joined += 1
		check(big.gens.size() >= 8 and joined >= 7, "一个军团编进 %d 员将，不再有满编一说" % big.gens.size())
	print("FAILS ", fails)
	quit(fails)
	return true
