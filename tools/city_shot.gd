extends SceneTree
# 攻城战城内截图（看街坊的坊墙）： godot --path . -s tools/city_shot.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null

func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		var c_from := OS.get_environment("FROM") if OS.has_environment("FROM") else "陈留"
		var c_to := OS.get_environment("TO") if OS.has_environment("TO") else "濮阳"
		G.enlist(c_from)
		G.player.rank = 3
		G.grant_squad()
		var b: Dictionary = G.make_battle(c_from, c_to)
		b.player_side = 0
		if OS.has_environment("PLAN"):
			b["plan"] = OS.get_environment("PLAN")
		G.pending_battle = b
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		stage = 1
		t = 0.0
	elif stage == 1 and t > 0.5:
		node.player.set_physics_process(false)
		for tm in 2:
			for u in node.units[tm]:
				if u != node.player:
					u.set_physics_process(false)
		node.player.set_mounted(false)
		node.player.place(Vector3(0, 0, -26), 0)
		node.yaw = 0.0
		node.pitch = 0.12
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.0:
		root.get_texture().get_image().save_png("user://city_gate.png")
		node.hit_gate(9999.0)
		node.player.place(Vector3(5, 0, -57), 0)
		node.yaw = 0.5
		node.pitch = 0.3
		stage = 3
		t = 0.0
	elif stage == 3 and t > 1.0:
		root.get_texture().get_image().save_png("user://city_yard.png")
		node.player.place(Vector3(0, 0, -72), 2)
		node.player.visible = false
		node.yaw = -PI / 2 + 0.9
		node.pitch = 1.05
		node.cam_dist = 30.0
		stage = 4
		t = 0.0
	elif stage == 4 and t > 1.0:
		root.get_texture().get_image().save_png("user://city_%s.png" % node.plan)
		quit()
		return true
	return false
