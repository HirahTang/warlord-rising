extends SceneTree
# 全图推演：各家城数随年份的变化。 godot --headless --path . -s tools/world_sim.gd -- 剧本 [年数]   （LEGIONS=0 关掉军团作对照；GROW=0 别国军团固定三员）
func _process(_d: float) -> bool:
	var G = root.get_node("Game")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	var args := OS.get_cmdline_user_args()
	var sid: String = args[0] if args.size() > 0 else "sanguo"
	var years: int = int(args[1]) if args.size() > 1 else 30
	G.new_game(sid)
	G.ai_legions = OS.get_environment("LEGIONS") != "0"
	G.legion_grow = OS.get_environment("GROW") != "0"      # GROW=0：别国军团固定三员，作对照
	if OS.has_environment("LMAX"):
		G.legion_max = int(OS.get_environment("LMAX"))
	var start := {}
	for f in G.other_factions():
		start[f] = G.faction_cities(f).size()
	var track: Array = start.keys()
	track.sort_custom(func(a, b): return start[a] > start[b])
	track = track.slice(0, 6)
	print("剧本 %s 军团 %s 共 %d 城 %d 家；开局前六：%s" % [sid, str(G.ai_legions), G.cities.size(), start.size(), "，".join(track.map(func(f): return "%s %d" % [G.fname(f), start[f]]))])
	var marks := [1, 2, 3, 5, 8, 10, 15, 20, 25, 30, 40, 50]
	var who: String = track[0]
	var own := {}
	for c in G.cities:
		own[c] = str(G.cities[c].f)
	var lost := {}
	var won := {}
	var war_sum := 0
	for m in range(1, years * 12 + 1):
		G.advance(30.0)
		if OS.has_environment("TRACK"):
			for c in G.cities:
				var nf := str(G.cities[c].f)
				if nf != own[c]:
					if own[c] == who:
						lost[G.fname(nf)] = int(lost.get(G.fname(nf), 0)) + 1
					elif nf == who:
						won[G.fname(own[c]) if own[c] != "" else "无主"] = int(won.get(G.fname(own[c]) if own[c] != "" else "无主", 0)) + 1
					own[c] = nf
			if G.factions.has(who):
				war_sum += G.wars_of(who).size()
			if m % 60 == 0 and G.factions.has(who):
				var cs: Array = G.faction_cities(who)
				var fr: Array = G.war_fronts(who)
				var ft := 0
				for c in fr:
					ft += int(G.cities[c].troops)
				var ng := 0
				for g in G.gens:
					if str(G.gens[g].f) == who:
						ng += 1
				print("   [%s] %d城 兵%d 府库%d 月入%d 月饷%d | 这五年平均同时交战 %.1f 家，战线城 %d 座（均 %d 兵），军团 %d，将 %d | 得 %s | 失 %s" % [G.fname(who), cs.size(), G.realm_troops(who), G.treasury(who), G.realm_income(who), int(G.realm_troops(who) * G.UPKEEP), war_sum / 60.0, fr.size(), ft / maxi(1, fr.size()), G.legions(who).size(), ng, str(won), str(lost)])
				lost = {}
				won = {}
				war_sum = 0
		if m % 12 == 0 and marks.has(m / 12):
			var fs: Array = G.other_factions().filter(func(f): return not G.faction_cities(f).is_empty())
			fs.sort_custom(func(a, b): return G.faction_cities(a).size() > G.faction_cities(b).size())
			var lg := 0
			var lgens := 0
			var lbig := 0
			var wars := 0
			for f in fs:
				lg += G.legions(f).size()
				for x in G.legions(f):
					lgens += x.gens.size()
					lbig = maxi(lbig, x.gens.size())
				wars += G.wars_of(f).size()
			var tr: Array = []
			for f in track:
				tr.append("%s %d" % [G.fname(f), G.faction_cities(f).size() if G.factions.has(f) else 0])
			var top: Array = []
			for f in fs.slice(0, 4):
				top.append("%s %d城%d兵" % [G.fname(f), G.faction_cities(f).size(), G.realm_troops(f)])
			print("%2d年 %3d家 战事%3d 军团%3d（均 %.1f 将，最大 %d）| 开局前六：%s | 现前四：%s" % [m / 12, fs.size(), wars / 2, lg, lgens / float(maxi(1, lg)), lbig, "，".join(tr), "；".join(top)])
	quit()
	return true
