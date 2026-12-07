extends SceneTree
# 各家府库与兵力的推演： godot --headless --path . -s tools/econ_sim.gd [-- 剧本]
func _process(_d: float) -> bool:
	var G = root.get_node("Game")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	G.autopilot = true
	var sid := "sanguo"
	for a in OS.get_cmdline_user_args():
		sid = a
	G.new_game(sid)
	var marks := [0, 12, 36, 60, 120, 240, 360, 600]
	for m in 601:
		if marks.has(m):
			var fs: Array = G.other_factions()
			var tot := 0
			var golds: Array = []
			var broke := 0
			var wars := 0
			var vass := 0
			for f in fs:
				tot += G.realm_troops(f)
				golds.append(G.treasury(f))
				if G.realm_income(f) < int(G.realm_troops(f) * G.UPKEEP):
					broke += 1
				wars += G.wars_of(f).size()
				if G.overlord(f) != "":
					vass += 1
			golds.sort()
			var top: Array = []
			for f in fs.slice(0, 4):
				top.append("%s %d城 %d兵 %d金(入%d 饷%d)" % [G.fname(f), G.faction_cities(f).size(), G.realm_troops(f), G.treasury(f), G.realm_income(f), int(G.realm_troops(f) * G.UPKEEP)])
			print("%3d年 %3d家 总兵 %6d 战事 %3d 附属 %2d 入不敷出 %2d 府库中位 %d | %s" % [m / 12, fs.size(), tot, wars / 2, vass, broke, golds[golds.size() / 2] if not golds.is_empty() else 0, "；".join(top)])
		G.advance(30.0)      # 让大军真的行军、攻城（跨月结算也在里面）
	quit()
	return true
