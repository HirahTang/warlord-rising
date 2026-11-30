extends SceneTree
# 捏脸界面与一排士兵的脸： godot --path . -s tools/face_shot.gd   （需要窗口）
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
		G.enlist("陈留")
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node._set_mode("face")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.2:
		root.get_texture().get_image().save_png("user://face_ui.png")
		quit()
		return true
	return false
