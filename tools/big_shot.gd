extends SceneTree
# 大会战的帧率与截图： godot --path . -s tools/big_shot.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null
var fmin := 999.0
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.month = 5
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.grant_squad()
		var W = root.get_node("World")
		G.leave_city()
		var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 1000, {"home": "南皮", "gens": ["颜良", "文丑"], "vet": 1.0, "b": {"to": "陈留"}})
		G.fight_party(p)
		G.notices.clear()
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		print("上场 ", node.field_cap, " 后队 ", node.pool, " 总兵力 ", node.troops)
		stage = 1
		t = 0.0
	elif stage == 1:
		if t > 3.0:
			fmin = minf(fmin, Engine.get_frames_per_second())
		if t > 12.0:
			root.get_texture().get_image().save_png("user://big.png")
			print("process ms ", Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, " physics ms ", Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, " draw calls ", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), " objects ", Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME), " prims ", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
			print("fps 最低 ", fmin, " 现在 ", Engine.get_frames_per_second(), " 场上 ", node.units[0].size(), "/", node.units[1].size(), " 后队 ", node.pool)
			quit()
			return true
	return false
