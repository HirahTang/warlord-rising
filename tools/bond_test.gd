extends SceneTree
# 交情与征召： godot --headless --path . -s tools/bond_test.gd
var G
var W
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _fresh() -> void:
	G.new_game("sanguo")
	G.player.name = "测试"
	G.enlist("陈留")
	G.player.gold = 1000
	G.notices.clear()
	for p in W.parties.duplicate():
		W.remove(p)
	G.declare_war(str(G.cities["陈留"].f), str(G.cities["濮阳"].f), true)
func _resolve(win: bool) -> void:
	var guard := 0
	while G.pending_battle != null and guard < 5:      # 打下国都还有一场宫城之战
		guard += 1
		var b: Dictionary = G.pending_battle
		var r: Dictionary = G.auto_resolve(b)
		r.winner = int(b.player_side) if win else 1 - int(b.player_side)
		r.kills = 3
		r.hp_pct = 0.8
		G.finish_battle(r)
func _process(_d: float) -> bool:
	G = root.get_node("Game")
	W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	_fresh()
	var ld: String = G.my_lord()
	check(ld == "曹操" and G.bond(ld) == 0 and G.bond_name(0) == "平常", "投军后主公是 %s，交情从 0（平常）起" % ld)
	var here: Array = G.peers().filter(func(g): return G.peer_here(g))
	check(G.peers().size() > 0 and G.peers()[0] == ld and not here.is_empty(), "同僚名册 %d 人，主公排第一，同城 %d 人" % [G.peers().size(), here.size()])
	var g0: String = here[0]
	var b0: int = G.bond(g0)
	var m1: String = G.act_treat(g0)
	var b1: int = G.bond(g0)
	var m2: String = G.act_treat(g0)
	check(b1 > b0 and int(G.player.gold) == 970 and G.bond(g0) == b1 and m2.contains("明天再请"), "设宴：%s 交情 %d → %d，花 30 金；当天不能再请" % [g0, b0, b1])
	G.act_present(g0)
	check(G.bond(g0) > b1 and int(G.player.gold) == 870, "厚礼：交情 %d → %d，花 100 金" % [b1, G.bond(g0)])
	var far: String = ""
	for g in G.peers():
		if not G.peer_here(g):
			far = g
			break
	check(far == "" or G.act_treat(far).contains("不在此城"), "不在同城的请不了（%s）" % far)

	# 征召出征，不去 → 抗命
	var p: Dictionary = G.launch_army("陈留", "濮阳")
	G._summon_check(p)
	check(G.summon().get("kind", "") == "attack" and str(G.summon().to) == "濮阳" and G.summon_text().contains("濮阳") and G.notices.size() == 1 and str(G.notices[0]).contains("征召"), "本家出征：点了你的将（%s）" % G.summon_text())
	var before: int = G.bond(ld)
	G.army_arrive(p)
	W.remove(p)
	check(G.pending_battle == null and G.summon().is_empty() and G.bond(ld) == before - 8 and str(G.notices[-1]).contains("抗命"), "人在城里没去：记抗命，主公交情 %d → %d" % [before, G.bond(ld)])

	# 征召出征，到了城下 → 随军攻城 → 应召
	_fresh()
	p = G.launch_army("陈留", "濮阳")
	G._summon_check(p)
	G.leave_city()
	G.player["pos"] = [float(G.cities["濮阳"].lon) + 0.5, float(G.cities["濮阳"].lat)]
	var merit0: int = int(G.player.merit)
	var lead_g: String = str(p.gens[0]) if not p.gens.is_empty() else ""
	var lg0: int = G.bond(lead_g)
	G.army_arrive(p)
	W.remove(p)
	check(G.pending_battle != null and int(G.pending_battle.player_side) == 0 and G.pending_battle.has("summon_id"), "人在濮阳城下：随军攻城")
	_resolve(true)
	check(G.summon().is_empty() and G.bond(ld) >= 6 and int(G.player.merit) >= merit0 + 15, "应召打完：主公交情 0 → %d，功勋 +%d" % [G.bond(ld), int(G.player.merit) - merit0])
	check(lead_g == "" or lead_g == ld or G.bond(lead_g) > lg0, "领兵的 %s 交情 %d → %d" % [lead_g, lg0, G.bond(lead_g)])
	var got := false
	for n in G.notices:
		if str(n).contains("【应召】"):
			got = true
	check(got, "有“应召”的通报")

	# 敌军来犯，人在城中 → 守城 → 应召
	_fresh()
	p = G.launch_army("濮阳", "陈留")
	G._summon_check(p)
	check(G.summon().get("kind", "") == "defend" and str(G.notices[-1]).contains("告急"), "敌军来犯本家的城：命你回援（%s）" % G.summon_text())
	G.army_arrive(p)
	W.remove(p)
	check(G.pending_battle != null and int(G.pending_battle.player_side) == 1 and G.pending_battle.has("summon_id"), "人在陈留城中：上城御敌")
	_resolve(true)
	check(G.summon().is_empty() and G.bond(ld) >= 5, "守住了：主公交情 → %d" % G.bond(ld))

	# 敌军来犯，人不在 → 掉交情
	_fresh()
	p = G.launch_army("濮阳", "陈留")
	G._summon_check(p)
	G.leave_city()
	G.player["pos"] = [float(G.cities["陈留"].lon) + 3.0, float(G.cities["陈留"].lat)]
	G.army_arrive(p)
	W.remove(p)
	check(G.summon().is_empty() and G.bond(ld) == -5, "没回援：主公交情 → %d" % G.bond(ld))

	# 离得太远不点将；大军半路没了，军令撤销、不罚
	_fresh()
	G.leave_city()
	G.player["pos"] = [float(G.cities["陈留"].lon) + 20.0, float(G.cities["陈留"].lat)]
	p = G.launch_army("陈留", "濮阳")
	G._summon_check(p)
	check(G.summon().is_empty(), "离着二十度：不点你的将")
	G.player["pos"] = [float(G.cities["陈留"].lon) + 1.0, float(G.cities["陈留"].lat)]
	G._summon_check(p)
	W.remove(p)
	G._day_tick()
	check(G.summon().is_empty() and G.bond(ld) == 0, "大军半路没了：军令撤销，不罚")

	# 俸禄、逐出、挂印
	_fresh()
	G.player.rank = 3
	G.bond_add(ld, 50)
	G.player.squad.clear()      # 不带兵，免得月初发饷搅进来
	var gold0: int = int(G.player.gold)
	G._month_tick()
	check(int(G.player.gold) - gold0 == 30, "百夫长月俸 20，交情 50 时拿 %d" % (int(G.player.gold) - gold0))
	G.bond_add(ld, -200)
	G._month_tick()
	check(str(G.player.f) == "" and G.my_lord() == "", "交情跌到 -100：被逐出军中")
	_fresh()
	G.act_leave()
	check(G.bond(ld) == -25, "挂印而去：旧主交情 -25")
	print("FAILS ", fails)
	quit(fails)
	return true
