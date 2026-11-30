extends SceneTree
# 野战截图（玩家默认视角）： godot --path . -s tools/field_shot.gd   （需要窗口）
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
		G.month = 5
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.player.rank = 3
		G.grant_squad()
		for id in ["steel_dao", "iron_helm", "liangdang", "iron_greaves", "rattan_shield"]:
			G.add_item(id)
			G.equip_press(id)
		G.equip_press("steel_dao")
		G.leave_city()
		var W = root.get_node("World")
		var p: Dictionary = W.add("patrol", "袁绍", "颜良", W.player_pos(), 34, {"home": "南皮", "gens": ["颜良"], "vet": 1.0})
		G.fight_party(p)
		G.notices.clear()
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		root.get_texture().get_image().save_png("user://field_start.png")
		stage = 2
	elif stage == 2 and t > 6.0:
		root.get_texture().get_image().save_png("user://field_mid.png")
		print("fps ", Engine.get_frames_per_second())
		quit()
		return true
	return false
