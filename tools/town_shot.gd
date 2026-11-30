extends SceneTree
# 城里、村里的截图： godot --path . -s tools/town_shot.gd   （需要窗口）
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
		G.player.name = "韩当归"
		G.enlist("洛阳")
		for id in ["iron_helm", "liangdang", "iron_greaves"]:
			G.add_item(id)
			G.equip_press(id)
		node = load("res://scenes/Town.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.5:
		root.get_texture().get_image().save_png("user://town1.png")
		node.body.position = Vector3(-6.5, 0, 14.0)
		node.yaw = PI * 0.25
		node.pitch = 0.2
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.0:
		root.get_texture().get_image().save_png("user://town2.png")
		print("spot ", node.cur.name if node.cur != null else "-", " fps ", Engine.get_frames_per_second())
		node.queue_free()
		var v: String = ""
		for vn in G.villages:
			if G.villages[vn].city == "洛阳":
				v = vn
		print("village ", v, " ", G.enter_village(v))
		node = load("res://scenes/Town.tscn").instantiate()
		root.add_child(node)
		stage = 3
		t = 0.0
	elif stage == 3 and t > 1.5:
		node.pitch = 0.35
		root.get_texture().get_image().save_png("user://village.png")
		quit()
		return true
	return false
