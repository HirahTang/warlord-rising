extends SceneTree
# 外交：带条件的议和、互市、共伐、劝降、离间、来使： godot --headless --path . -s tools/diplo_test.gd
var fails := 0
var G
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
# 反复试到成（每次清掉冷却），返回试了几次；-1 = 始终不成
func until(act: Callable, done: Callable, f: String, n := 60) -> int:
	for i in n:
		G.dip(f).cool = 0
		G.dip(f)["ask"] = 0
		G.player["discord_m"] = G.NEVER
		G.player.gold = 5000
		act.call()
		if done.call():
			return i + 1
	return -1
func _process(_d: float) -> bool:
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
	G.autopilot = false
	var nb: Array = G.neighbors("player")
	print("君主 ", G.is_lord(), "  邻国 ", nb)
	if not G.is_lord() or nb.size() < 2:
		print("  FAIL 没能搭出局面")
		quit(1)
		return true
	var a: String = nb[0]
	var b: String = nb[1]
	for f in [a, b]:
		G.make_peace("player", f, 1, true)
		G.factions["player"].truce.erase(f)
		G.factions[f].get("truce", {}).erase("player")
	# —— 议和三种条件 ——
	G.declare_war("player", a, true)
	var p0: float = G.peace_chance(a, 0)
	var p1: float = G.peace_chance(a, 1)
	var p2: float = G.peace_chance(a, -1)
	check(p1 > p0 and p0 > p2, "议和：赔款 %.2f > 白和 %.2f > 索款 %.2f" % [p1, p0, p2])
	G.player.gold = 5000
	var pay: int = G.indemnity(a)
	var n := until(func(): G.act_peace(a, 1), func(): return not G.at_war("player", a), a)
	check(n > 0 and int(G.player.gold) == 5000 - pay and G.in_truce("player", a), "赔款求和谈成（试 %d 次）：扣 %d 金，进入停战" % [n, pay])
	G.factions["player"].truce.erase(a)
	G.factions[a].truce.erase("player")
	G.declare_war("player", a, true)
	G.factions[a]["gold"] = 9999
	G.cities[G.faction_cities("player")[0]].troops = 5000      # 占尽上风才索得到款
	check(G.peace_chance(a, -1) > 0.0, "占上风时可以索款（%.2f）" % G.peace_chance(a, -1))
	n = until(func(): G.act_peace(a, -1), func(): return not G.at_war("player", a), a, 200)
	check(n > 0 and int(G.player.gold) == 5000 + pay and G.treasury(a) == 9999 - pay, "索款议和谈成（试 %d 次）：得 %d 金，对方府库相应减少" % [n, pay])
	G.cities[G.faction_cities("player")[0]].troops = 200
	# —— 互市 ——
	G.dip(a).rel = 40
	n = until(func(): G.act_trade_pact(a), func(): return G.trading(a), a)
	check(n > 0 and int(G.dip(a).trade) == G.TRADE_MONTHS, "互市谈成（试 %d 次）" % n)
	var g0 := int(G.player.gold)
	G._trade_month()
	check(int(G.player.gold) == g0 + G.trade_gain(a) and int(G.dip(a).trade) == G.TRADE_MONTHS - 1, "每月互市进账 %d 金，期限减一" % G.trade_gain(a))
	G.factions["player"].truce.erase(a)
	G.factions[a].truce.erase("player")
	G.declare_war("player", a, true)
	check(not G.trading(a), "开战后互市即止")
	# —— 邀盟友共伐 ——
	G.dip(b).pact = 24
	G.dip(b).rel = 80
	G.make_peace(b, a, 1, true)
	if G.factions[b].has("truce"):
		G.factions[b].truce.erase(a)
	check(G.allied(b) and G.call_targets(b).has(a), "盟友%s可邀来打%s" % [G.fname(b), G.fname(a)])
	n = until(func(): G.act_call_ally(b, a), func(): return G.at_war(b, a), b, 300)
	check(n > 0, "盟友应邀向敌国宣战（试 %d 次，胜算 %.2f）" % [n, G.call_chance(b, a)])
	check(G.call_targets(b).is_empty(), "已参战的不再列为可邀对象")
	# —— 劝降 ——
	check(G.vassal_chance(a) == 0.0 or G._power("player") >= G._power(a) * 2.0, "兵力不到两倍时劝降无望（%.2f）" % G.vassal_chance(a))
	G.cities[G.faction_cities("player")[0]].troops = int(G._power(a) * 8.0) + 500
	var vc: float = G.vassal_chance(a)
	check(vc > 0.3, "兵力八倍于它且正交战：劝降有望（%.2f）" % vc)
	n = until(func(): G.act_demand_vassal(a), func(): return G.overlord(a) == "player", a, 200)
	check(n > 0 and not G.at_war("player", a) and G.vassals("player").has(a), "劝降成功（试 %d 次）：它成了附属国，两家罢兵" % n)
	G.cities[G.faction_cities("player")[0]].troops = 200
	# —— 离间 ——
	var src := ""
	var dst := ""
	for f in G.other_factions():
		var ts: Array = G.discord_targets(f)
		if not ts.is_empty() and G.overlord(f) == "":
			src = f
			dst = ts[0]
			break
	check(src != "", "有可离间的对象：%s → %s（%.2f）" % [G.fname(src), G.fname(dst), G.discord_chance(src, dst) if src != "" else 0.0])
	if src != "":
		G.player.gold = 5000
		G.act_discord(src, dst)
		check(int(G.player.gold) == 5000 - G.DISCORD_COST, "离间花 %d 金" % G.DISCORD_COST)
		if not G.at_war(src, dst):
			check(G.act_discord(src, dst).contains("下个月"), "一个月只能派一次细作")
		n = until(func(): G.act_discord(src, dst), func(): return G.at_war(src, dst), src, 200)
		check(n > 0, "离间得手：两家开战")
	# —— 来使 ——
	G.break_away(a, true)
	G.declare_war("player", a, true)
	G.offers().clear()
	G.offers().append({"kind": "peace", "f": a, "gold": 120})
	G.factions[a]["gold"] = 1000
	check(G.offer_valid(G.offers()[0]) and G.offer_text(G.offers()[0]).contains("求和") and G.offer_labels(G.offers()[0]).size() == 2, "求和来使：有文书、有两个选项")
	G.player.gold = 100
	G.answer_offer(true)
	check(not G.at_war("player", a) and int(G.player.gold) == 220 and G.offers().is_empty(), "准和：停战，收到 120 金")
	G.factions["player"].truce.erase(a)
	G.factions[a].truce.erase("player")
	G.offers().append({"kind": "demand", "f": a, "gold": 150})
	G.player.gold = 400
	G.answer_offer(true)
	check(int(G.player.gold) == 250 and G.in_truce("player", a) and not G.at_war("player", a), "勒索·纳金：付 150 金，半年不犯")
	G.factions["player"].truce.erase(a)
	G.factions[a].truce.erase("player")
	G.offers().append({"kind": "demand", "f": a, "gold": 150})
	G.answer_offer(false)
	check(G.at_war("player", a) and int(G.player.gold) == 250, "勒索·斥退：对方宣战，一文不出")
	G.make_peace("player", a, 1, true)
	G.offers().append({"kind": "ally", "f": a})
	G.answer_offer(true)
	check(G.allied(a), "求盟·答应：结盟")
	G.dip(a)["trade"] = 0
	G.offers().append({"kind": "trade", "f": a})
	G.answer_offer(true)
	check(G.trading(a), "请互市·答应：开市")
	G.offers().append({"kind": "peace", "f": a, "gold": 0})
	check(not G.offer_valid(G.offers()[0]), "已不在交战的求和来使作废")
	G.offers().clear()
	# 自己会不会来：把一家打得很惨，跑若干个月看有没有求和来使
	G.dip(a).pact = 0
	G.dip(a)["sent"] = G.NEVER
	G.dip(a).rel = 0
	G.declare_war("player", a, true)
	G.factions["player"].war[a] = G.mstamp() - 10
	G.cities[G.faction_cities("player")[0]].troops = int(G._power(a) * 6.0) + 500
	var came := false
	for i in 80:
		G.offers().clear()
		G.dip(a)["sent"] = G.NEVER
		for f in G.other_factions():
			if f != a:
				G.dip(f)["sent"] = G.mstamp()      # 别家这回不来，只看它
		G._diplo_offers()
		if not G.offers().is_empty() and str(G.offers()[0].kind) == "peace" and str(G.offers()[0].f) == a:
			came = true
			break
	check(came, "被打得招架不住的敌国会自己遣使求和（和议胜算 %.2f）" % G.peace_chance(a))
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
	return true
