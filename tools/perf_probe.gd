extends SceneTree
# 量一场大战的帧率和开销： godot --path . -s tools/perf_probe.gd   （需要窗口；MODE=siege|field，MEN=n）
var G
var stage := 0
var node = null
var next_t := 3.0
var rows := []
func _process(_d: float) -> bool:
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = OS.get_environment("NAME") if OS.has_environment("NAME") else "测试"
		G.enlist("陈留")
		G.player.rank = 3
		G.player.lead = 60
		G.grant_squad(40)
		G.cities["陈留"].troops = 900
		G.cities["濮阳"].troops = 400
		var b: Dictionary
		if OS.get_environment("MODE") == "field":
			G.leave_city()
			var W = root.get_node("World")
			var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 400, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": {"from": "南皮", "to": "陈留"}})
			G.fight_party(p)
			if OS.has_environment("MEN"):      # MEN=n：两军各 n 人（量满员野战）
				G.pending_battle.att_troops = int(OS.get_environment("MEN"))
				G.pending_battle.def_troops = int(OS.get_environment("MEN"))
			G.notices.clear()
		else:
			b = G.make_battle("陈留", "濮阳")
			b.player_side = 0
			if OS.has_environment("GENS"):      # GENS=n：攻方带 n 员将（看大军团列阵）
				b.att_gens = G.gens.keys().filter(func(x): return str(G.gens[x].get("held", "")) == "").slice(0, int(OS.get_environment("GENS")))
			G.pending_battle = b
		G.last_result = null
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		if OS.get_environment("HP") != "0":      # HP=0：不给玩家加血（拍截图用，血条才是正常数字）
			node.player.hp = 99999.0
		if OS.has_environment("LODT"):
			root.mesh_lod_threshold = float(OS.get_environment("LODT"))
		if OS.get_environment("SHADOW") == "0":
			node.sun.shadow_enabled = false
		print("窗口 ", root.size, " lod阈值 ", root.mesh_lod_threshold)
		stage = 1
		return false
	if G.last_result != null or not is_instance_valid(node) or node.clock > 75.0:
		quit(0)
		return true
	if node.clock >= next_t:
		next_t += 6.0
		var n: int = node.units[0].size() + node.units[1].size()
		print("%3.0fs 人 %3d  fps %3d  process %5.1fms  physics %5.1fms  draw %5d  面 %7d  节点 %6d  箭 %d" % [node.clock, n, Performance.get_monitor(Performance.TIME_FPS), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME), Performance.get_monitor(Performance.OBJECT_NODE_COUNT), node.arrows.size()])
		if OS.has_environment("OUT") and node.clock > 20.0:
			root.get_texture().get_image().save_png(OS.get_environment("OUT") + "/perf_%d.png" % int(node.clock))
		var lv := [0, 0, 0]
		var cast := 0
		for tm in 2:
			for u in node.units[tm]:
				lv[u.shadow_lv] += 1
		for mi in node.find_children("*", "MeshInstance3D", true, false):
			if mi.cast_shadow != 0 and mi.visible:
				cast += 1
		print("      影子分级 ", lv, " 投影网格 ", cast, " 全部网格 ", node.find_children("*", "MeshInstance3D", true, false).size())
	return false
