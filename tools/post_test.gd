extends SceneTree
# 君主远程差遣将领去某城驻守 / 任太守： godot --headless --path . -s tools/post_test.gd
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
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
	for g in G.gens:
		if str(G.gens[g].f) == me:
			G.gens[g].f = "player"
	G.factions["player"] = G.factions[me].duplicate(true)
	G.player.f = "player"
	var home := str(G.player.city)
	var tip := home
	for i in 2:      # 地盘太小：顺着邻城吞出一条两站长的路
		for n in G.adj[tip]:
			if str(G.cities[n].f) != "player":
				G.cities[n].f = "player"
				tip = n
				break
	var mine: Array = G.faction_cities("player")
	# 找一座离主公至少两站的城
	var far := ""
	var near := ""
	for c in mine:
		var e: int = G.post_eta(home, c)
		if e >= 2 and far == "":
			far = c
		if e == 1 and near == "":
			near = c
	if far == "" and near != "":      # 地盘太小就再吞一座邻城拉长路线
		for n in G.adj[near]:
			if str(G.cities[n].f) != "player":
				G.cities[n].f = "player"
				far = n
				break
	print("君主 ", G.is_lord(), " 城 ", mine.size(), " 主公在 ", home, " 近 ", near, " 远 ", far, " 将 ", G.my_gens().size())
	if not G.is_lord() or far == "" or G.my_gens().size() < 2:
		print("  FAIL 没能搭出局面")
		quit(1)
		return true
	var a: String = G.my_gens()[0]
	var b: String = G.my_gens()[1]
	for g in [a, b]:
		G.gens[g].city = home
		G.gens[g]["gov"] = ""
		G.gens[g]["loy"] = 90
	var eta: int = G.post_eta(home, far)
	check(G.act_post(a, far, true) == "" and G.gens[a].has("post") and not G.is_follower(a), "下令%s去%s任太守（%d 站）：已上路，不再随驾" % [a, far, eta])
	check(G.act_post(b, far, false) == "", "下令%s去%s驻守" % [b, far])
	check(G.act_post(a, "不存在", true) != "", "去不是自己的城会被拒")
	var W = root.get_node("World")
	var pa = G.road_party(a)
	check(pa != null and pa.kind == "convoy" and int(pa.men) == G.gen_men(a) and not G.city_gens(home).has(a), "地图上有了%s一行（%d 人），人已不算在%s城里" % [a, int(pa.men) if pa != null else 0, home])
	W.step(0.5)
	check(W.pos_of(pa).distance_to(W.city_pos(home)) > 0.1, "队伍在地图上动了起来")
	G._free_gens_month()
	check(G.road_party(a) == pa and G.gens[a].has("post"), "月结不打扰路上的队伍")
	var days := 0.0
	while G.road_party(a) != null and days < 60.0:
		W.step(0.5)
		days += 0.5
	while G.road_party(b) != null and days < 60.0:
		W.step(0.5)
		days += 0.5
	print("    走了 ", days, " 天（预计 ", G.post_days(home, far), " 天）")
	check(str(G.gens[a].city) == far and G.gov_of(far) == a and not G.gens[a].has("post"), "走了 %d 站后%s到任，是%s太守（在 %s）" % [eta, a, far, str(G.gens[a].city)])
	check(str(G.gens[b].city) == far and str(G.gens[b].get("hold", "")) == far, "%s到%s驻守" % [b, far])
	for i in 12:
		G._free_gens_month()
	check(str(G.gens[b].city) == far, "再过 12 个月驻将没有自己跑回主公身边（在 %s）" % str(G.gens[b].city))
	# 主公到了驻将所在的城，驻将不随驾、不随征
	G.player.city = far
	check(not G.is_follower(b), "主公到了%s，驻将不随驾" % far)
	var cg: Array = G._campaign_gens(far)
	check(not cg[0].has(b) and not cg[0].has(a), "亲征时驻将和太守都留守")
	G.player.city = home
	# 太守改派到别处
	check(G.act_post(a, home, true) == "" and G.gov_of(far) == "", "太守%s可以直接改派，原职自动卸下" % a)
	for i in 120:
		W.step(0.5)
	check(G.gov_of(home) == a, "%s回到%s就任太守" % [a, home])
	# 召回驻将
	check(G.act_summon(b) == "" and not G.is_posted(b), "召回驻将，驻守令解除")
	for i in eta:
		G._free_gens_month()
	check(str(G.gens[b].city) == home and G.is_follower(b), "%s回到身边随驾" % b)
	# 本城就地驻守立即生效
	check(G.act_post(b, home, false) == "" and str(G.gens[b].get("hold", "")) == home and not G.is_follower(b), "就在本城的直接驻守，立即生效")
	# 目的地丢了
	G.act_post(b, far, false)
	G.cities[far].f = me
	for i in 120:
		W.step(0.5)
	G._free_gens_month()
	check(G.road_party(b) == null and not G.gens[b].get("road", false), "队伍退回，不留在地图上")
	check(not G.gens[b].has("post"), "目的地失守，差遣作罢")
	print("FAILS ", fails)
	quit(1 if fails > 0 else 0)
	return true
