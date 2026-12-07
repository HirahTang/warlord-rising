extends SceneTree
# 战和、封地、兵种路线： godot --headless --path . -s tools/realm_test.gd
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
	G.player.gold = 2000
	G.notices.clear()
	for p in W.parties.duplicate():
		W.remove(p)
func _process(_d: float) -> bool:
	G = root.get_node("Game")
	W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	_fresh()
	var me: String = str(G.player.f)
	var foe: String = str(G.cities["濮阳"].f)
	# ── 战与和
	var n_war := 0
	var sym := true
	for f in G.factions:
		for o in G.wars_of(f):
			n_war += 1
			if not G.at_war(o, f):
				sym = false
	check(n_war > 20 and sym, "开局各家已有战事（%d 对），交战是相互的" % (n_war / 2))
	G.make_peace(me, foe, 12, true)
	G.factions[me].get("truce", {}).erase(foe)
	G.factions[foe].get("truce", {}).erase(me)
	check(not G.at_war(me, foe) and not G.hostile(foe) and G.can_enter("濮阳"), "没开战：%s不是敌人，进得了濮阳" % foe)
	G.leave_city()
	G.player["pos"] = [float(G.cities["濮阳"].lon) + 0.3, float(G.cities["濮阳"].lat)]
	check(G.act_siege("濮阳").contains("开战") and G.pending_battle == null, "在人麾下：主公没宣战的城不许打")
	check(G.plan_attack(me).is_empty() or str(G.cities[G.plan_attack(me)[1]].f) != foe, "AI 也不打没宣战的")
	G.declare_war(me, foe)
	check(G.at_war(foe, me) and G.hostile(foe) and not G.can_enter("濮阳") and str(G.notices[-1]).contains("宣战"), "宣战后：是敌人了，有通报")
	var army: Dictionary = G.launch_army("陈留", "濮阳")
	G.make_peace(me, foe)
	check(not G.at_war(me, foe) and G.in_truce(me, foe) and W.find(int(army.id)) == null and str(G.notices[-1]).contains("罢兵"), "议和：停战十二个月，路上的大军收兵")
	var before: int = G.wars_of(me).size()
	for i in 12:
		G._war_month()
	check(not G.at_war(me, foe), "停战期内不会再宣战（本家战事 %d → %d）" % [before, G.wars_of(me).size()])
	# 会战
	G.declare_war(me, foe, true)
	var lent: String = ""
	for n in G.adj["陈留"]:
		if n != "濮阳" and lent == "":
			lent = n
	var lent_f: String = str(G.cities[lent].f)
	G.cities[lent].f = me
	G.cities[lent].troops = 400
	G.cities["陈留"].troops = 400
	var camp: Dictionary = G._campaign(me, "陈留", "濮阳")
	check(int(camp.men) > 260, "会战：邻城的兵来会，大军 %d 人（单城只出得了 260）" % int(camp.men))
	W.remove(camp)
	G.cities[lent].f = lent_f

	# ── 封地
	var n_direct := 0
	var n_held := 0
	var bad := 0
	for v in G.villages:
		if G.pros(v) < 40 or G.pros(v) > 70:
			bad += 1
		if G.village_owner(v) == "":
			n_direct += 1
		elif G.gens.has(G.village_owner(v)) and str(G.gens[G.village_owner(v)].f) == G.village_f(v):
			n_held += 1
		else:
			bad += 1
	check(bad == 0 and n_direct > 100 and n_held > 30, "村子都有繁荣度和领主：君主直辖 %d 个，分封给将领 %d 个" % [n_direct, n_held])
	check(G.fief_cap() == 0 and G.act_ask_fief().contains("到头"), "士卒没有封地")
	G.player.merit = 260
	G.check_rank()
	var mf: Array = G.my_fiefs()
	check(int(G.player.rank) == 3 and mf.size() == 1 and G.owner_name(mf[0]) == "测试", "升到百夫长：主公封了一个村（%s）" % str(mf))
	var gold0: int = int(G.player.gold)
	var rent: int = G.fief_rent(mf[0])
	G._fief_month()
	check(int(G.player.gold) - gold0 == G.fief_rent(mf[0]) and rent > 30, "封地每月交租 %d 金" % (int(G.player.gold) - gold0))
	G.enter_village(mf[0])
	G.villages[mf[0]]["pros"] = 50
	rent = G.fief_rent(mf[0])
	var p0: int = G.pros(mf[0])
	var msg: String = G.act_develop()
	check(G.pros(mf[0]) == p0 + 10 and G.fief_rent(mf[0]) > rent, "修渠垦田：繁荣 %d → %d，月租 %d → %d" % [p0, G.pros(mf[0]), rent, G.fief_rent(mf[0])])
	G.leave_city()
	G.player.rank = 4
	check(G.act_ask_fief().contains("交情尚浅"), "交情不够讨不了封")
	G.bond_add(G.my_lord(), 40)
	var lent2: String = ""      # 借一座有村子的城，主公手里才有第二个村子可封
	for c in G.cities:
		if c != "陈留" and c != "濮阳" and lent2 == "" and not G.city_villages(c).is_empty():
			lent2 = c
	var lent2_f: String = str(G.cities[lent2].f)
	G.cities[lent2].f = me
	for v in G.city_villages(lent2):
		G.villages[v]["owner"] = ""
	var bb: int = G.bond(G.my_lord())
	var am: String = G.act_ask_fief()
	if not am.contains("受封"):
		print("    ", am, " cap ", G.fief_cap(), " have ", G.my_fiefs(), " f ", G.player.f, " lord ", G.my_lord())
	check(am.contains("受封") and G.my_fiefs().size() == 2 and G.bond(G.my_lord()) == bb - 10, "交情够了：讨得第二块封地，耗 10 点交情")
	for v in G.city_villages(lent2):
		G.villages[v]["owner"] = ""
	G.cities[lent2].f = lent2_f
	# 劫掠
	var ev: String = G.city_villages("濮阳")[0]
	check(G.enter_village(ev).contains("闭门不出"), "敌境的村子进不去")
	G.make_peace(me, foe, 12, true)
	check(G.act_raid(ev).contains("不是敌境"), "没开战的村子劫不得")
	G.declare_war(me, foe, true)
	G.player.squad.clear()
	check(G.act_raid(ev).contains("不足十人"), "人太少镇不住")
	G.grant_squad(20)
	G.villages[ev]["pros"] = 50
	G.villages[ev].erase("raided")
	var g1: int = int(G.player.gold)
	var ep: int = G.pros(ev)
	var eo: String = G.village_owner(ev)
	var eb: int = G.bond(eo) if eo != "" else 0
	G.player.week_acc = 0
	msg = G.act_raid(ev)
	check(msg.contains("劫掠") and int(G.player.gold) > g1 + 50 and G.pros(ev) == maxi(5, ep - 35), "劫掠：得 %d 金，繁荣 %d → %d" % [int(G.player.gold) - g1, ep, G.pros(ev)])
	check(eo == "" or G.bond(eo) == eb - 15, "被抢的领主 %s 记仇（交情 %d → %d）" % [eo, eb, G.bond(eo) if eo != "" else 0])
	check(G.act_raid(ev).contains("才遭过兵灾"), "才抢过的村子刮不出东西")
	# 城易手，封地没了
	var lost: String = G.my_fiefs()[0]
	G.cities[str(G.villages[lost].city)].f = foe
	G._fief_check()
	check(not G.my_fiefs().has(lost) and str(G.notices[-1]).contains("封地"), "城易手：封地 %s 没了" % lost)

	# 君主分封
	_fresh()
	G.player.rank = 5
	G.player.gov = "陈留"
	G.act_independent()
	var mg: Array = G.my_gens()
	check(G.is_lord() and not mg.is_empty() and G.at_war("player", me), "自立：与旧主开战，麾下 %d 将" % mg.size())
	for v in G.city_villages("陈留"):
		G.villages[v]["owner"] = ""
	var inc0: int = G.income()
	var loy0: int = int(G.gens[mg[0]].get("loy", 50))
	var fl0: int = G.loyalty_floor(mg[0])
	msg = G.act_enfeoff(mg[0])
	check(G.fiefs_of(mg[0]).size() == 1 and int(G.gens[mg[0]].loy) == mini(100, loy0 + 15) and G.income() < inc0 and G.loyalty_floor(mg[0]) == fl0 + 8, "分封：%s 忠诚 %d → %d，底线 +8，府库月入 %d → %d" % [mg[0], loy0, int(G.gens[mg[0]].loy), inc0, G.income()])
	G.act_revoke(mg[0])
	check(G.fiefs_of(mg[0]).is_empty() and G.income() == inc0, "收回封地：月入复原，忠诚 -25（现 %d）" % int(G.gens[mg[0]].loy))
	# ── 太守：截税募兵、求援、守城
	var gv: String = mg[0]
	G.gens[gv]["loy"] = 80
	G.gens[gv].city = "陈留"
	G.act_appoint(gv)
	G.reqs().clear()
	G.cities["陈留"].troops = 100
	var en: String = str(G.adj["陈留"][0])
	for n in G.adj["陈留"]:      # 只留一个交战的邻国，别的都罢兵
		if G.at_war("player", str(G.cities[n].f)):
			G.make_peace("player", str(G.cities[n].f), 12, true)
	G.factions["player"].get("truce", {}).erase(str(G.cities[en].f))
	G.factions[str(G.cities[en].f)].get("truce", {}).erase("player")
	G.declare_war("player", str(G.cities[en].f), true)
	for n in G.adj["陈留"]:
		if str(G.cities[n].f) == str(G.cities[en].f):
			G.cities[n].troops = 40
	G.player.gold = 1000
	check(G.is_gov_gen(gv) and G.city_threat("陈留") == 26 and G.city_pressure("陈留") < 0.8, "太守 %s 镇守陈留：邻敌弱，防务太平" % gv)
	G._gov_month()
	var took0: int = 1000 - int(G.player.gold)
	check(int(G.cities["陈留"].troops) > 100 and took0 > 0 and took0 <= int(G.city_tax("陈留") * 0.2) + 5 and G.reqs().is_empty(), "太平时截两成税募兵：+%d 人，花 %d 金，不求援" % [int(G.cities["陈留"].troops) - 100, took0])
	G.cities[en].troops = 900
	G.cities["陈留"].troops = 100
	G.player.gold = 1000
	G._gov_month()
	var took1: int = 1000 - int(G.player.gold)
	check(took1 > took0 * 3 and G.reqs().size() == 1 and str(G.reqs()[0].g) == gv, "邻城屯了 900 敌军：截八成税（%d 金）仍顶不住，上书求援" % took1)
	G._gov_month()
	check(G.reqs().size() == 1, "两个月内不重复上书")
	var q: Dictionary = G.reqs()[0]
	var kinds: Array = q.opts.map(func(o): return str(o.kind))
	check(kinds.has("gold") and kinds[-1] == "none" and G.req_text(q).contains(gv) and G.req_opt_text(q, q.opts[0]) != "", "上书里拟了几条路：%s" % str(kinds))
	var gi: int = kinds.find("gold")
	var t_b: int = int(G.cities["陈留"].troops)
	var l_b: int = int(G.gens[gv].loy)
	var g_b: int = int(G.player.gold)
	var am2: String = G.answer_req(gi)
	check(int(G.cities["陈留"].troops) > t_b and int(G.player.gold) < g_b and int(G.gens[gv].loy) == mini(100, l_b + 2) and G.reqs().is_empty(), "批了拨钱：守军 %d → %d，太守忠诚 +2" % [t_b, int(G.cities["陈留"].troops)])
	G.gens[gv]["req_m"] = G.NEVER
	G.cities["陈留"].troops = 100
	G._gov_month()
	l_b = int(G.gens[gv].loy)
	G.answer_req(G.reqs()[0].opts.size() - 1)
	check(int(G.gens[gv].loy) == l_b - 3, "让他自己想办法：忠诚 -3")
	var bt := {"to": "陈留", "def_troops": 200}
	G.cities["陈留"].troops = 200
	G.gens[gv]["loy"] = 85
	G._gov_stand(bt)
	check(int(bt.def_troops) == 224, "敌军兵临城下，忠诚 85 的太守发动丁壮：200 → %d" % int(bt.def_troops))
	bt = {"to": "陈留", "def_troops": 200}
	G.cities["陈留"].troops = 200
	G.gens[gv]["loy"] = 30
	G._gov_stand(bt)
	check(int(bt.def_troops) == 176 and G.gov_zeal(gv) == 0.4, "忠诚 30 的太守无心死守：200 → %d，平时募兵也只出四成力" % int(bt.def_troops))
	G.cities[en].troops = 40
	G.reqs().clear()
	var other: String = ""
	for f in G.other_factions():
		if f != me and not G.at_war("player", f):
			other = f
			break
	check(G.act_declare(other).contains("宣战") and G.at_war("player", other) and G.peace_chance(other) > 0.0, "君主宣战 %s；议和成算 %d%%" % [other, roundi(G.peace_chance(other) * 100)])
	var made := false
	for i in 60:
		G.dip(other).cool = 0
		G.dip(other).rel = 80
		if G.act_peace(other).contains("罢兵"):
			made = true
			break
	check(made and not G.at_war("player", other) and G.in_truce("player", other), "遣使议和谈成：停战")

	# ── 兵种路线
	_fresh()
	check(G.troop_title("bow", 4) == "连弩士" and G.troop_title("bow", 2, 1) == "强弓手" and G.troop_title("bow", 3, 1) == "蹶张" and G.troop_title("bow", 5, 1) == "元戎", "两条路线：前两级相同，三级起 神射→连弩士→射声 / 蹶张→强弩→元戎")
	G.player.squad.clear()
	for i in 6:
		var s0: Dictionary = G._recruit(i, "bow")
		s0.xp = 150 + i
		G.player.squad.append(s0)
	var w0: int = G.weekly_wage()
	for s1 in G.player.squad:
		s1.xp = 200 + int(s1.xp) - 150      # 经验过了三级的线（160）
	check(G.pending_count("bow") == 6 and G.elv(G.player.squad[0]) == 2 and G.soldier_rank(G.player.squad[0]) == "强弓手" and G.weekly_wage() == w0, "经验够了不自己升：6 人停在二级等你选路线，军饷也不涨")
	var pm: String = G.act_promote("bow", 1, 2)
	var n_b := 0
	for s2 in G.player.squad:
		if G.elv(s2) == 3 and G.ebr(s2) == 1:
			n_b += 1
	check(pm.contains("蹶张") and n_b == 2 and G.pending_count("bow") == 4 and G.elv(G.player.squad[5]) == 3, "点两人走弩手路线：资历最老的两人晋为蹶张，其余 4 人仍在等")
	G.act_promote("bow", 0, -1)
	var n_a := 0
	for s3 in G.player.squad:
		if G.elv(s3) == 3 and G.ebr(s3) == 0:
			n_a += 1
	check(n_a == 4 and G.pending_count() == 0 and G.weekly_wage() > w0 and G.act_promote("bow", 0).contains("没有"), "其余全部走强弓路线：4 人晋为神射，军饷跟着涨")
	G.player.squad[0].xp = 300
	G.player.squad[5].xp = 300
	check(G.soldier_rank(G.player.squad[5]).ends_with("强弩") and G.soldier_rank(G.player.squad[0]).ends_with("连弩士"), "选定后沿各自路线自己升四级：%s / %s" % [G.soldier_rank(G.player.squad[5]), G.soldier_rank(G.player.squad[0])])
	var e: Dictionary = G._recruit(0, "bow")
	e.xp = 300
	e["br"] = 1
	check(str(e.get("cul", "")) == "han" and G.soldier_rank(e) == "强弩" and str(G.elite_here()[0]) == "bow", "中原招的弓兵记着是中原人（%s），弓兵是这里的看家兵种" % G.soldier_rank(e))
	# 各地谱系
	var D = root.get_node("DB")
	var bad_t := 0
	var names := {}
	for cul in D.CULT_NAME:
		for k in ["dao", "spear", "bow", "cav"]:
			var tr: Dictionary = G.tree(cul, k)
			if tr.base.size() != 2 or tr.routes.size() != 2 or str(tr.routes[0][0]) == str(tr.routes[1][0]):
				bad_t += 1
				continue
			for r in tr.routes:
				if not D.ROUTES[k].has(str(r[0])) or r[1].size() != 3:
					bad_t += 1
			names[cul + k] = G.troop_title(k, 2, 0, cul) + G.troop_title(k, 5, 0, cul) + G.troop_title(k, 5, 1, cul)
	var uniq := {}
	for v in names.values():
		uniq[v] = true
	check(bad_t == 0 and D.CULT_TREE.size() == 12 and uniq.size() == 48, "十二地各有四个兵种的谱系：两级通名 + 两条路线各三级，名号各不相同")
	check(G.troop_title("cav", 5, 1, "steppe") == "具装铁骑" and G.route_name("steppe", "cav", 1) == "具装" and G.route_name("han", "cav", 1) == "轻骑" and G.troop_title("dao", 4, 0, "rome") == "老兵", "草原骑兵第二条路线是具装（中原是轻骑）；罗马刀盾兵四级叫老兵")
	G.player.squad.clear()
	for i in 4:
		var se: Dictionary = G._recruit(i, "cav")
		se["cul"] = "steppe" if i < 2 else "han"
		se.xp = 200
		G.player.squad.append(se)
	G.act_promote("cav", 1, -1, "steppe")
	check(G.pending_count("cav") == 2 and G.soldier_rank(G.player.squad[0]) == "甲骑" and G.soldier_rank(G.player.squad[3]) == "骁骑", "草原、中原的骑兵分开晋升：草原的晋为 %s，中原的还在等" % G.soldier_rank(G.player.squad[0]))
	var FS = load("res://scripts/Fighter.gd")
	var stats: Array = []
	for cfg in [["a", ""], ["b", ""], ["a", "han"], ["c", ""]]:
		var f = FS.new()
		f.model = load("res://scripts/Humanoid.gd").new()
		var base_d: float = f.dmg
		f.apply_troop("bow", 3, str(cfg[0]), str(cfg[1]))
		stats.append([f.dmg / base_d, f.shot_cd])
		f.model.free()
		f.free()
	check(stats[1][0] > stats[0][0] * 1.25 and stats[1][1] > stats[0][1] and stats[2][0] > stats[0][0] * 1.1 and stats[3][1] > stats[0][1] and stats[3][1] < 1.0, "战场上：弩手伤害高、射得慢（%.2f/%.2f 对 %.2f/%.2f），中原弓兵伤害 ×%.2f" % [stats[1][0], stats[1][1], stats[0][0], stats[0][1], stats[2][0] / stats[0][0]])
	# ── 在野：私怨、攻城自立
	G.new_game("sanguo")
	G.player.name = "测试"
	G.begin_at("陈留")
	G.notices.clear()
	for pq in W.parties.duplicate():
		W.remove(pq)
	G.leave_city()
	var pat: Dictionary = W.add("patrol", "袁绍", "颜良", W.player_pos(), 20, {"home": "南皮", "gens": ["颜良"], "vet": 1.0})
	check(str(G.player.f) == "" and not G.hostile("袁绍") and not W.hostile(pat), "在野：与各家本无仇怨")
	G.assault_party(pat)
	G.pending_battle = null
	check(int(G.dip("袁绍").rel) == -20 and G.bond("颜良") == -15 and G.bond("袁绍") == -8 and not G.hostile("袁绍"), "在野打袁绍的将：与袁绍 -20，颜良 -15，袁绍本人 -8")
	var car: Dictionary = W.add("caravan", "袁绍", "商队", W.player_pos(), 12, {"home": "南皮", "to": "邺", "cargo": 200})
	G.assault_party(car)
	G.pending_battle = null
	check(int(G.dip("袁绍").rel) == -45 and G.hostile("袁绍") and W.hostile(pat) and not G.can_enter("南皮") and str(G.stance("袁绍")[0]).contains("通缉"), "再劫它的商队：-45，成了通缉之人——它的兵见你就打，城不放你进")
	for i in 8:
		G._month_tick()
	check(int(G.dip("袁绍").rel) == -37 and not G.hostile("袁绍"), "八个月后恩怨淡了些（%d），不再通缉" % int(G.dip("袁绍").rel))
	W.remove(pat)
	W.remove(car)
	G.pending_battle = null
	G.notices.clear()
	G.player.squad.clear()
	check(G.act_siege("濮阳").contains("攻不了城") and str(G.player.f) == "", "在野攻城也得有兵")
	G.grant_squad(30)
	var df: String = str(G.cities["濮阳"].f)
	G.player["pos"] = [float(G.cities["濮阳"].lon) + 0.3, float(G.cities["濮阳"].lat)]
	G.player["in_city"] = false
	check(G.act_siege("濮阳") == "" and G.pending_battle != null and G.pending_battle.get("found", false) and G.is_lord(), "在野攻濮阳：打起来了")
	var r0: Dictionary = G.auto_resolve(G.pending_battle)
	r0.winner = 1
	r0.kills = 1
	r0.hp_pct = 0.5
	G.finish_battle(r0)
	check(str(G.player.f) == "" and not G.factions.has("player") and G.hostile(df) and str(G.notices[-1]).contains("没有打下来"), "没打下来：仍是在野，%s 从此通缉你" % df)
	G.player.hp = 100
	G.player.squad.clear()
	G.grant_squad(30)
	G.notices.clear()
	G.act_siege("濮阳")
	var guard := 0
	while G.pending_battle != null and guard < 5:
		guard += 1
		var r1: Dictionary = G.auto_resolve(G.pending_battle)
		r1.winner = 0
		r1.kills = 3
		r1.hp_pct = 0.8
		r1["att_left"] = 25
		G.finish_battle(r1)
	var told := false
	for n0 in G.notices:
		if str(n0).contains("据城自立"):
			told = true
	check(G.is_lord() and G.faction_cities("player").has("濮阳") and G.capital_of("player") == "濮阳" and told, "打下来：据濮阳自立为主")

	# ── 附属国
	var big: String = ""
	for f0 in G.other_factions():
		if big == "" and G._power(f0) > G._power("player") * 2.0 and G.overlord(f0) == "":
			big = f0
	G.declare_war("player", big, true)
	var enemy_of_big: Array = G.wars_of(big).filter(func(x): return x != "player")
	G.player.gold = 1000
	var sm: String = G.act_submit(big)
	check(sm.contains("称臣") and G.overlord("player") == big and G.vassals(big).has("player") and not G.at_war("player", big) and G.allied(big) and G.can_enter(G.capital_of(big)), "向 %s 称臣：罢兵，成了它的附属国，它的城放你进" % big)
	var joined := true
	for e0 in enemy_of_big:
		if not G.at_war("player", e0):
			joined = false
	check(joined and G.act_declare(big).contains("盟友") and str(G.stance(big)[0]) == "宗主", "宗主的仗你也跟着打（%d 家）；不能向宗主宣战" % enemy_of_big.size())
	var gold_b: int = int(G.player.gold)
	var inc: int = G.income()
	G._tribute_month()
	check(gold_b - int(G.player.gold) == int(inc * 0.2) and inc > 0, "每月纳贡两成岁入（%d 金）" % (gold_b - int(G.player.gold)))
	var third: String = ""
	for f1 in G.other_factions():
		if third == "" and f1 != big and not G.at_war(big, f1) and not G.bound(big, f1):
			third = f1
	G.declare_war(big, third, true)
	check(G.at_war("player", third), "宗主向 %s 宣战，附属国跟着开战" % third)
	G.make_peace(big, third, 12, true)
	check(not G.at_war("player", third), "宗主罢兵，附属国跟着罢兵")
	check(G.act_break_away().contains("叛离") and G.overlord("player") == "" and G.at_war("player", big), "脱离宗主：翻脸开战")
	# AI 小国撑不住也会称臣
	var small: String = ""
	var strong: String = ""
	for f2 in G.other_factions():
		if small != "" or G.faction_cities(f2).size() > 2 or G.overlord(f2) != "" or not G.vassals(f2).is_empty():
			continue
		for wq in G.wars_of(f2):
			if wq != "player" and G.overlord(wq) == "" and G.vassals(wq).size() < 3 and G._power(wq) > G._power(f2) * 4.5:
				small = f2
				strong = wq
	if small == "":
		for f3 in G.other_factions():
			if small == "" and G.faction_cities(f3).size() <= 2 and G.overlord(f3) == "" and G.vassals(f3).is_empty():
				for o3 in G.neighbors(f3):
					if o3 != "player" and G.overlord(o3) == "" and G.vassals(o3).size() < 3 and G._power(o3) > G._power(f3) * 4.5 and small == "":
						small = f3
						strong = o3
						G.declare_war(f3, o3, true)
	G.factions[small].war[strong] = G.mstamp() - 6
	var tries := 0
	while G.overlord(small) == "" and tries < 400:
		tries += 1
		G._vassal_month()
		if (G.overlord(small) != "" and G.overlord(small) != strong) or G.vassals(strong).size() >= 3:
			break
	var full: bool = G.overlord(small) == "" and G.vassals(strong).size() >= 3      # 强邻的附属国收满了（至多三家），就不再收
	check(full or (G.overlord(small) != "" and not G.at_war(small, G.overlord(small))), ("AI 小国 %s 撑不住，但 %s 的附属国已满三家，不再受降" % [small, strong]) if full else ("AI 小国 %s 被强邻打得撑不住，向 %s 称臣（试了 %d 个月）" % [small, G.overlord(small), tries]))
	print("FAILS ", fails)
	quit(fails)
	return true
