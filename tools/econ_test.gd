extends SceneTree
# 灭国俘虏、村落征税、收支账目： godot --headless --path . -s tools/econ_test.gd
var G
var W
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(_d: float) -> bool:
	G = root.get_node("Game")
	W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	G.new_game("sanguo")
	G.player.name = "测试"
	G.enlist("陈留")
	G.notices.clear()
	for p in W.parties.duplicate():
		W.remove(p)
	var me: String = str(G.player.f)
	# ── 灭国：不降的关起来，不是放走
	var foe: String = str(G.cities["濮阳"].f)
	var old: Array = []
	for g in G.gens:
		if str(G.gens[g].f) == foe:
			old.append(g)
	for c in G.faction_cities(foe):
		G.capture_city(c, me, 100, 0)
	var joined := 0
	var held := 0
	var loose := 0
	for g in old:
		if str(G.gens[g].f) == me:
			joined += 1
		elif str(G.gens[g].get("held", "")) == me:
			held += 1
		else:
			loose += 1
	check(not G.factions.has(foe) and loose == 0 and held > 0, "%s 灭亡：%d 人里 %d 人归降、%d 人被囚、流落在野 %d 人" % [foe, old.size(), joined, held, loose])
	var jail_ok := true
	for g in G.held_by(me):
		if str(G.cities[G.gens[g].city].f) != me or G.is_free_agent(g) or G.city_gens(str(G.gens[g].city)).has(g):
			jail_ok = false
	check(jail_ok, "俘虏关在胜者城中，不算在野、也不算守将")
	for i in 240:
		G._held_month()
	var held2: int = G.held_by(me).size()
	check(held2 < held, "关久了有人归降或逃脱：%d → %d 人" % [held, held2])
	# ── 村落征税
	var vs: Array = G.city_villages("陈留")
	var v: String = vs[0]
	var v2: String = vs[1] if vs.size() > 1 else v
	G.villages[v]["owner"] = G.ME
	G.villages[v2]["owner"] = "" if v2 != v else G.ME
	check(G.can_levy(v) and (v2 == v or not G.can_levy(v2)), "封地的税归你收；主公直辖的村子轮不到你")
	G.player.gov = "陈留"
	check(G.can_levy(v2), "做了陈留太守：城下直辖的村子也归你收")
	G.villages[v]["pros"] = 60
	G.villages[v]["due"] = G.tax_month(v) * 2
	G.leave_city()
	check(G.enter_village(v) == "", "进村 %s" % v)
	var g0: int = int(G.player.gold)
	var d0: int = G.tax_due(v)
	var t0: int = G.day_stamp()
	check(G.act_levy() == "" and int(G.player.gold) == g0 + G.tax_rate(v) and G.tax_due(v) == d0 - G.tax_rate(v) and G.day_stamp() == t0 + 1, "住一天收 %d 金，存税 %d → %d" % [G.tax_rate(v), d0, G.tax_due(v)])
	g0 = int(G.player.gold)
	d0 = G.tax_due(v)
	var msg: String = G.act_levy_all()
	check(G.tax_due(v) == 0 and int(G.player.gold) >= g0 + d0 and msg.contains("收齐"), "一直住到收齐：再得 %d 金" % d0)
	var pr0: int = G.pros(v)
	check(G.act_levy() != "" and G.act_levy(true) == "" and G.pros(v) == pr0 - 4, "收齐后不能再收；硬要加征则繁荣 %d → %d" % [pr0, G.pros(v)])
	G._fief_month()
	check(G.tax_due(v) >= 40 and G.tax_due(v) <= 60, "下个月又攒下 %d 金" % G.tax_due(v))
	check(int(G.player.book.cur.get("levy", 0)) > 0, "征来的税记在账上")
	# ── 账目
	G.grant_squad(30)
	var lg: Dictionary = G.ledger()
	var si := 0
	for r in lg.inc:
		si += int(r[1])
	var so := 0
	for r in lg["exp"]:
		so += int(r[1])
	check(si == G.stipend() + G.fief_rent(v) and so == G.weekly_wage() and lg.net == si - so, "在人麾下：进项 = 俸禄 %d + 封地租 %d；出项 = 军饷 %d；净 %d" % [G.stipend(), G.fief_rent(v), so, int(lg.net)])
	G.player.gold = 5000
	G._month_tick()
	var last: Dictionary = G.player.book.cur
	check(int(last.get("wage", 0)) == -so and int(last.get("stipend", 0)) == G.stipend() and int(last.get("fief", 0)) > 0, "过一个月：军饷、俸禄、封地租都入了账")
	# 君主
	G.player.gov = ""
	G.player.f = "player"
	G.factions["player"] = {"name": "测", "color": "#c04040"}
	G.cities["陈留"].f = "player"
	G._fix_capital("player")
	lg = G.ledger()
	si = 0
	for r in lg.inc:
		si += int(r[1])
	check(G.is_lord() and si == G.income() + G.fief_rent(v) * G.my_fiefs().size() and str(lg.inc[0][0]).contains("陈留"), "做君主：进项逐城列出，合计 %d = 月入" % si)
	check(G.can_levy(v2), "君主直辖的村子归自己收")
	# ── 关人的那家也亡了：俘虏转到新主手里，不会变成在野
	var fs: Array = G.other_factions().filter(func(f): return not G.faction_cities(f).is_empty())
	var fa: String = fs[0]
	var fb: String = fs[1]
	var fc: String = fs[2]
	var x: String = ""
	for g in G.gens:
		if str(G.gens[g].f) == fc and g != G.lord_of(fc):
			x = g
	G.gens[x]["from"] = fc
	G.gens[x]["held"] = fa
	G.gens[x].f = ""
	G.gens[x].city = G.capital_of(fa)
	for c in G.faction_cities(fa):
		G.capture_city(c, fb, 100, 0)
	check(not G.factions.has(fa) and str(G.gens[x].get("held", "")) == fb, "%s 灭亡，它牢里的 %s 转为 %s 的俘虏" % [fa, x, fb])
	for i in 200:
		G._held_month()
	var loose2 := 0
	for g in G.gens:
		if G.is_free_agent(g):
			loose2 += 1
	check(loose2 == 0 and (str(G.gens[x].f) != "" or G.is_captive(x)), "两百个月后天下没有一个在野的将领；%s 现属 %s" % [x, str(G.gens[x].f) if str(G.gens[x].f) != "" else "牢中"])
	print("FAILS ", fails)
	quit(fails)
	return true
