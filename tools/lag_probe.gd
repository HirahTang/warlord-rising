extends SceneTree
# 量大地图上每一步、每一天、每个月初各花多少毫秒： SLOT=3 godot --headless --path . -s tools/lag_probe.gd
# （读 user://selftest_<SLOT>.json：先把存档拷成这个名字）
func _process(_d: float) -> bool:
	var G = root.get_node("Game")
	var W = root.get_node("World")
	root.get_node("Lang").lang = "zh"
	G.save_prefix = "user://selftest_"
	var slot := int(OS.get_environment("SLOT")) if OS.has_environment("SLOT") else 3
	G.load_game(slot)
	print("城 %d 村 %d 将 %d 队伍 %d  日 %.2f" % [G.cities.size(), G.villages.size(), G.gens.size(), W.parties.size(), G.day])
	var kinds := {}
	for p in W.parties:
		kinds[p.kind] = int(kinds.get(p.kind, 0)) + 1
	print(kinds)
	var steps: Array = []
	var months: Array = []
	for i in 4 * 95:
		var m0: int = G.month
		var d0 := int(G.player.get("day_acc", 0.0) + 0.25)
		var t := Time.get_ticks_usec()
		G.advance(0.25)
		var ms := (Time.get_ticks_usec() - t) / 1000.0
		G.notices.clear()
		G.pending_battle = null
		W.encounter = null
		if G.month != m0:
			months.append(ms)
		else:
			steps.append([ms, d0])
	var plain: Array = steps.filter(func(x): return x[1] == 0).map(func(x): return x[0])
	var days: Array = steps.filter(func(x): return x[1] == 1).map(func(x): return x[0])
	plain.sort()
	days.sort()
	print("平常一步 中位 %.2f 最大 %.2f ms (%d)" % [plain[plain.size() / 2], plain[-1], plain.size()])
	print("跨日一步 中位 %.2f 最大 %.2f ms (%d)" % [days[days.size() / 2], days[-1], days.size()])
	print("跨月一步 ", months)
	quit(0)
	return true
