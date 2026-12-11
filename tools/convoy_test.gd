extends SceneTree
# 君主指定将领调兵：将领自己挑兵力吃亏的边城，把内地余兵陆续送去： godot --headless --path . -s tools/convoy_test.gd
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
	# 把主公两站之内的城都划过来：一站之内的就成了四面都是自家城的内地
	var ring1: Array = G.adj[home].duplicate()
	var ring2: Array = []
	for c in ring1:
		G.cities[c].f = "player"
		for n in G.adj[c]:
			if n != home and not ring1.has(n) and not ring2.has(n):
				ring2.append(n)
	for c in ring2:
		G.cities[c].f = "player"
	var dest := ""
	var foe := ""
	for c in ring2:
		for n in G.adj[c]:
			var o := str(G.cities[n].f)
			if o != "player" and G.factions.has(o):
				dest = c
				foe = o
		if dest != "":
			break
	if dest == "" or G.my_gens().size() < 2:
		print("  FAIL 没能搭出局面")
		quit(1)
		return true
	if not G.at_war("player", foe):
		G.declare_war("player", foe, true)
	var inner: Array = [home] + ring1
	for c in inner:
		G.cities[c].troops = 400
	for c in ring2:      # 别的边城都兵多将广，只有 dest 吃亏
		G.cities[c].troops = 9000
	G.cities[dest].troops = 100
	var foe_city := ""
	for n in G.adj[dest]:
		if str(G.cities[n].f) == foe:
			foe_city = n
			G.cities[n].troops = 600
	var a: String = G.my_gens()[0]
	var b: String = G.my_gens()[1]
	for g in [a, b]:
		G.gens[g].city = home
		G.gens[g]["gov"] = ""
		G.gens[g]["loy"] = 90
	var total := func() -> int:
		var t := 0
		for c in G.faction_cities("player"):
			t += int(G.cities[c].troops)
		for g in G.my_gens():
			if G.gens[g].has("convoy"):
				t += int(G.gens[g].convoy.men)
		return t
	var t0: int = total.call()
	var W = root.get_node("World")
	var run := func(days: float) -> void:      # 地图上走 days 天，逢 30 天做一次将领月结
		var acc := 0.0
		while acc < days:
			for x in W.parties.filter(func(q): return q.kind == "bandit" or q.kind == "patrol"):      # 野外随机冒出来的山贼、巡逻队不算在这几项里
				W.remove(x)
			W.step(0.5)
			acc += 0.5
			if fmod(acc, 30.0) < 0.25:
				G._free_gens_month()
	print("主公在 ", home, " 内地 ", inner.size(), " 城，目的地 ", dest, "（容量 ", int(G.cities[dest].cap), "，邻敌 ", G.fname(foe), "），距 ", G.post_eta(home, dest), " 站；总兵 ", t0)
	check(G.convoy_front(dest) and not G.convoy_front(home), "目的地算前线，主公所在算内地")
	check(G.convoy_spare(home, dest) == 400 - G.convoy_keep(home) and G.convoy_spare(dest, dest) == 0, "内地可抽 %d（留 %d），缺兵的城自己不抽" % [G.convoy_spare(home, dest), G.convoy_keep(home)])
	check(G.convoy_foe(dest) >= 600 and G.convoy_need(dest) > 0 and G.convoy_need(home) == 0, "%s对面压着 %d，缺 %d；内地不缺" % [dest, G.convoy_foe(dest), G.convoy_need(dest)])
	check(G.act_convoy(a) == "" and G.gens[a].has("convoy") and G.is_posted(a) and not G.is_follower(a), "下令%s调兵：已领命，不再随驾" % a)
	check(str(G.gens[a].convoy.to) == dest, "他自己挑了兵力吃亏的%s" % dest)
	var d0 := int(G.cities[dest].troops)
	var cv: Dictionary = G.gens[a].convoy
	var pa = G.road_party(a)
	print("    刚下令：", G.convoy_text(a), "　地图上：", W.label(pa) if pa != null else "无", " ", int(pa.men) if pa != null else 0, " 人")
	check(pa != null and int(cv.men) > 0 and int(pa.men) == int(cv.men) + G.gen_men(a), "当场收拢本城余兵，地图上出现调兵队（带的兵 + 部曲）")
	check(not G.city_gens(home).has(a), "人已上路，不算在城里")
	W.step(0.5)
	check(W.pos_of(pa).distance_to(W.city_pos(home)) > 0.1, "队伍在地图上动了起来")
	check(total.call() == t0, "路上的兵加城里的兵，总数不变（%d）" % total.call())
	run.call(60.0)
	print("    两个月后：", G.convoy_text(a), "　目的地 ", int(G.cities[dest].troops))
	check(int(G.cities[dest].troops) > d0 and int(cv.total) == int(G.cities[dest].troops) - d0, "目的地从 %d 涨到 %d，与累计已送 %d 对得上" % [d0, int(G.cities[dest].troops), int(cv.total)])
	check(total.call() == t0, "总数仍不变")
	run.call(240.0)
	print("    又八个月：", G.convoy_text(a), "　目的地 ", int(G.cities[dest].troops))
	var lim: int = maxi(int(G.cities[dest].cap) * 2, mini(G.convoy_foe(dest) * 6 / 5, int(G.cities[dest].cap) * 3))
	check(int(G.cities[dest].troops) <= lim and int(G.cities[dest].troops) >= G.convoy_foe(dest), "目的地补到压得住对面，又不超上限（对面 %d ≤ 守军 %d ≤ %d）" % [G.convoy_foe(dest), int(G.cities[dest].troops), lim])
	var drained := true
	for c in inner:
		if int(G.cities[c].troops) < G.convoy_keep(c):
			drained = false
	check(drained, "内地各城都没被抽到留守线以下")
	check(G.convoy_need(dest) == 0, "目的地补够了（守军 %d，对面 %d，容量两倍 %d）" % [int(G.cities[dest].troops), G.convoy_foe(dest), int(G.cities[dest].cap) * 2])
	check(total.call() == t0, "总数仍不变")
	check(cv.get("idle", false) and int(cv.men) == 0 and G.road_party(a) == null, "边城不缺兵后进城待命，地图上不留队伍")
	print("    ", G.convoy_text(a))
	# 另一座边城吃紧了：不用下令，自己转去那边
	var other := ""
	for c in ring2:
		if c != dest and G.post_eta(home, c) > 0:
			other = c
	if other != "":
		for c in inner:
			G.cities[c].troops = 400
		G.cities[other].troops = 20
		var o0: int = G.convoy_foe(other)
		for n in G.adj[other]:
			if str(G.cities[n].f) != "player" and G.factions.has(str(G.cities[n].f)):
				G.cities[n].troops = 800
		run.call(90.0)
		check(int(G.cities[other].troops) > 20, "%s吃紧（对面 %d → %d），他自己转去增援：守军 20 → %d" % [other, o0, G.convoy_foe(other), int(G.cities[other].troops)])
		G.cities[other].troops = 9000
		run.call(60.0)
	# 内地又有了余兵：自动再跑
	G.cities[dest].troops = 100
	G.cities[home].troops = 500
	run.call(60.0)
	check(int(G.cities[dest].troops) > 100 or int(cv.men) > 0, "内地再有余兵，不用再下令就接着调")
	# 带着兵时改派：兵就地入城
	G.cities[home].troops = 500
	G.cities[dest].troops = 100
	var guard := 0
	G._free_gens_month()
	while int(G.gens[a].convoy.men) == 0 and guard < 400:
		run.call(0.5)
		guard += 1
	var carrying := int(G.gens[a].convoy.men)
	var at := str(G.gens[a].city)
	var before := int(G.cities[at].troops)
	if carrying > 0:
		check(G.act_convoy_stop(a) == "" and not G.gens[a].has("convoy") and int(G.cities[at].troops) == before + carrying and G.road_party(a) == null, "带着 %d 人时叫停：兵并入%s，队伍撤下" % [carrying, at])
	else:
		print("    （没赶上带兵在路上的时刻，叫停一项未测）")
		G.act_convoy_stop(a)
	# 路上被截：弱敌击退，强敌把兵打散
	G.cities[home].troops = 500
	G.cities[dest].troops = 100
	G.gens[a].city = home
	G.gens[a]["men"] = 50
	G.act_convoy(a)
	pa = G.road_party(a)
	W.step(0.5)
	var load0: int = G.road_load(pa)
	var weak: Dictionary = W.add("bandit", "", "测试山贼", W.pos_of(pa) + Vector2(0.05, 0.0), 12)
	W.step(0.25)
	check(not W.parties.has(weak) and G.road_party(a) == pa and G.road_load(pa) > 0 and G.road_load(pa) <= load0, "撞上 12 个山贼：击退，接着走（带的兵 %d → %d）" % [load0, G.road_load(pa)])
	print("    ", G.log_lines[-1] if not G.log_lines.is_empty() else "")
	# 山贼见了吃得下的队伍会追
	G.gens[a].convoy.men = 5
	G.gens[a]["men"] = 5
	G._road_sync(pa)
	var hunter: Dictionary = W.add("bandit", "", "测试悍匪", W.pos_of(pa) + Vector2(1.0, 0.0), 900)
	var gap0: float = W.pos_of(hunter).distance_to(W.pos_of(pa))
	hunter.think = 99.0
	W.step(0.5)
	check(W.pos_of(hunter).distance_to(W.pos_of(pa)) < gap0, "一度外的 900 悍匪朝调兵队扑过来")
	hunter.lon = pa.lon + 0.05
	hunter.lat = pa.lat
	G.gens[a].convoy.men = 200
	G._road_sync(pa)
	G.notices.clear()
	var last: String = str(pa.home)
	W.step(0.25)
	check(G.road_party(a) == null and int(G.gens[a].convoy.men) == 0 and str(G.gens[a].city) == last and G.notices.size() == 1, "被 900 悍匪截住：带的兵折半退回，%s退回%s，有败报" % [a, last])
	if not G.notices.is_empty():
		print("    ", str(G.notices[0]).replace("\n", " "))
	check(G.gens[a].has("convoy"), "差事还在，下月再出发")
	W.remove(hunter)
	G._free_gens_month()
	check(G.road_party(a) != null, "月结后重新上路")
	G.act_convoy_stop(a)
	# 太守、军团中人不能派
	G.gens[b]["gov"] = home
	check(G.act_convoy(b) != "", "太守不能派去调兵")
	G.gens[b]["gov"] = ""
	check(G.act_convoy(b) == "", "免职后可以")
	check(G.act_post(b, home, false) == "" and not G.gens[b].has("convoy"), "改派驻守，调兵的差事自动卸下")
	# 存读档
	G.act_convoy(b)
	G.autopilot = false
	G.save_game()
	G.gens[b].erase("convoy")
	var loaded: bool = G.load_game()
	G.autopilot = true
	check(loaded, "读档成功")
	check(G.gens[b].has("convoy") and str(G.gens[b].convoy.to) == dest, "存读档后差事还在")
	check(G.road_party(b) != null and str(G.road_party(b).to) != "", "存读档后地图上的队伍也还在")
	run.call(3.0)
	# 目的地丢了
	G.cities[dest].f = foe
	run.call(30.0)
	check(G.gens[b].has("convoy") and str(G.gens[b].convoy.to) != dest and int(G.gens[b].convoy.men) == 0, "目的地失守：差事还在，不再往那里送（现：%s）" % G.convoy_text(b))
	print("失败 ", fails)
	quit(1 if fails > 0 else 0)
	return true
