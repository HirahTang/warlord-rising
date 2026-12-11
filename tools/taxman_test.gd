extends SceneTree
# 指定将领代收村税，八二分成，地图上逐村跑： godot --headless --path . -s tools/taxman_test.gd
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
	G.factions["player"] = G.factions[me].duplicate(true)
	G.player.f = "player"
	var home := str(G.player.city)
	for n in G.adj[home]:      # 多划几座城，村子才够跑
		G.cities[n].f = "player"
	var a: String = G.my_gens()[0]
	var b: String = G.my_gens()[1]
	for g in [a, b]:
		G.gens[g].city = home
		G.gens[g]["gov"] = ""
		G.gens[g]["loy"] = 60
		G.gens[g]["men"] = 60
	var mine: Array = []
	for v in G.villages:
		if G.village_f(v) == "player":
			G.villages[v]["owner"] = ""      # 都算直辖，好多跑几个村
		if G.can_levy(v):
			G.villages[v]["due"] = G.tax_month(v) * 2
			mine.append(v)
	var due0 := 0
	for v in mine:
		due0 += G.tax_due(v)
	var run := func(days: float) -> void:
		var acc := 0.0
		while acc < days:
			for x in W.parties.filter(func(q): return q.kind == "bandit" or q.kind == "patrol"):
				W.remove(x)
			W.step(0.25)
			acc += 0.25
	print("主公在 ", home, "，可收税的村 ", mine.size(), " 个，存税共 ", due0)
	var g0 := int(G.player.gold)
	check(G.act_taxman(a) == "" and G.gens[a].has("tax") and G.is_posted(a), "下令%s代收村税" % a)
	var pa = G.road_party(a)
	check(pa != null and str(pa.vill) != "" and not G.city_gens(home).has(a), "地图上出现%s，直奔%s" % [W.label(pa) if pa != null else "?", str(pa.vill) if pa != null else "?"])
	print("    ", G.role_text(a))
	var first: String = str(pa.vill)
	var d0: float = W.pos_of(pa).distance_to(Vector2(G.villages[first].lon, G.villages[first].lat))
	W.step(0.25)
	check(W.pos_of(pa).distance_to(Vector2(G.villages[first].lon, G.villages[first].lat)) < d0, "队伍朝村子走")
	var guard := 0
	while G.tax_due(first) > 0 and guard < 400:
		run.call(0.25)
		guard += 1
	check(G.tax_due(first) == 0 and int(G.gens[a].tax.bag) > 0 and int(G.player.gold) == g0, "到%s住下收完（用了 %.1f 天），钱先带在身上 %d 金，还没入库" % [first, guard * 0.25, int(G.gens[a].tax.bag)])
	# 两员将不抢同一个村
	G.act_taxman(b)
	var pb = G.road_party(b)
	check(pb != null and G.road_party(a) != null and str(pb.vill) != str(G.road_party(a).vill), "%s也去收税，两人不去同一个村（%s / %s）" % [b, str(G.road_party(a).vill), str(pb.vill) if pb != null else "?"])
	guard = 0
	while (G.road_party(a) != null or G.road_party(b) != null) and guard < 2000:
		run.call(0.25)
		guard += 1
	var left := 0
	for v in mine:
		left += G.tax_due(v)
	var ta: Dictionary = G.gens[a].tax
	var tb: Dictionary = G.gens[b].tax
	var paid := int(ta.total) + int(tb.total)
	var kept := int(ta.kept) + int(tb.kept)
	print("    ", guard * 0.25, " 天后都回城：", G.role_text(a))
	check(G.road_party(a) == null and G.road_party(b) == null and left == 0, "各村都收完，两人回城，地图上不留队伍")
	check(int(G.player.gold) == g0 + paid and paid + kept == due0, "入库 %d + 自留 %d = 存税 %d" % [paid, kept, due0])
	check(abs(kept - due0 * 0.2) <= 4 and kept > 0, "分成是八二（自留 %d，占 %.1f%%）" % [kept, kept * 100.0 / due0])
	check(int(G.gens[a].loy) > 60, "有油水，忠诚涨了（%d）" % int(G.gens[a].loy))
	for l in G.log_lines.slice(-2):
		print("    ", l)
	# 没税可收就待命；攒够了月结后自己再出发
	G._free_gens_month()
	check(G.road_party(a) == null, "没攒够一个月的税，待命不出门")
	for v in mine:
		G.villages[v]["due"] = G.tax_month(v)
	G._free_gens_month()
	check(G.road_party(a) != null, "村里又攒够了，不用再下令就出发")
	# 路上被截：钱被抢
	G.act_taxman_stop(b)
	pa = G.road_party(a)
	G.gens[a].tax.bag = 300
	G.notices.clear()
	var gold1 := int(G.player.gold)
	var bandit: Dictionary = W.add("bandit", "", "测试悍匪", W.pos_of(pa) + Vector2(0.05, 0.0), 900)
	W.step(0.25)
	check(G.road_party(a) == null and int(G.gens[a].tax.bag) == 0 and int(G.player.gold) == gold1 and G.notices.size() == 1, "被 900 悍匪截住：身上 300 金被抢，人退回城")
	if not G.notices.is_empty():
		print("    ", str(G.notices[0]).replace("\n", " "))
	W.remove(bandit)
	check(G.gens[a].has("tax"), "差事还在")
	# 带着钱时叫停：照样八二分
	G._free_gens_month()
	G.gens[a].tax.bag = 100
	gold1 = int(G.player.gold)
	check(G.act_taxman_stop(a) == "" and not G.gens[a].has("tax") and G.road_party(a) == null and int(G.player.gold) == gold1 + 80, "带着 100 金时叫停：入库 80")
	# 改派别的差事、太守
	G.act_taxman(a)
	check(G.act_post(a, home, false) == "" and not G.gens[a].has("tax"), "改派驻守，收税的差事卸下")
	G.gens[b]["gov"] = home
	check(G.act_taxman(b) != "", "太守不能派去收税")
	G.gens[b]["gov"] = ""
	# 存读档
	for v in mine:
		G.villages[v]["due"] = G.tax_month(v) * 2
	G.act_taxman(b)
	run.call(1.0)
	var vb: String = str(G.road_party(b).vill)
	G.autopilot = false
	G.save_game()
	G.gens[b].erase("tax")
	var loaded: bool = G.load_game()
	G.autopilot = true
	check(loaded and G.gens[b].has("tax") and G.road_party(b) != null and str(G.road_party(b).vill) == vb, "存读档后差事和地图上的队伍都还在（去%s）" % vb)
	run.call(2.0)
	print("失败 ", fails)
	quit(1 if fails > 0 else 0)
	return true
