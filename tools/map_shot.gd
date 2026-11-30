extends SceneTree
# 大地图截图： godot --path . -s tools/map_shot.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null

func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"      # 断言比对的是中文文本；只改内存，不动玩家的设置
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist(OS.get_environment("MAP_CITY") if OS.get_environment("MAP_CITY") != "" else "陈留")
		G.player.rank = 3
		G.grant_squad()
		G.notices.clear()
		G.leave_city()
		var W = root.get_node("World")
		for i in 400:
			W.move_player(Vector2(1, 0.2), 0.02)
			G.advance(0.05)
			if W.encounter != null:
				W.encounter.cool = 3.0
				W.encounter = null
		if G.cities["陈留"].f != G.cities["濮阳"].f:
			G.launch_army("陈留", "濮阳")
		G.advance(1.5)
		W.encounter = null
		G.notices.clear()
		G.pending_battle = null
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 2.5:
		root.get_texture().get_image().save_png("user://travel.png")
		G.enter_city(G.player.city)
		node.refresh()
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.6:
		root.get_texture().get_image().save_png("user://city.png")
		node.map.dist = 95.0
		stage = 3
		t = 0.0
	elif stage == 3 and t > 4.0:
		root.get_texture().get_image().save_png("user://far.png")
		print("fps ", Engine.get_frames_per_second(), " chunks ", node.map.chunks.size())
		print(OS.get_user_data_dir())
		quit()
		return true
	return false
