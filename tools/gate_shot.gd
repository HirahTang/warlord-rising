extends SceneTree
# 拍城门、瓮城、城内、宫殿的全貌： OUT=目录 godot --path . -s tools/gate_shot.gd   （需要窗口；MODE=palace 拍宫殿）
var G
var node = null
var t := 0.0
var shot := 0
var cam2: Camera3D
var views := [
	["gate", Vector3(0, 7, -22), Vector3(0, 3, -50)],
	["yard", Vector3(0, 38, -44), Vector3(0, 0, -64)],
	["city", Vector3(0, 95, -34), Vector3(0, 0, -100)],
	["plaza", Vector3(0, 14, -112), Vector3(0, 3, -140)],
]
func _process(d: float) -> bool:
	if node == null:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.notices.clear()
		G.player.name = "测试"
		G.enlist("陈留")
		G.cities["陈留"].troops = 900
		G.cities["濮阳"].troops = 400
		var b: Dictionary = G.make_battle("陈留", "濮阳")
		b.player_side = 0
		if OS.get_environment("MODE") == "palace":
			b["type"] = "palace"
			views = [["palace", Vector3(0, 9, 30), Vector3(0, 2, -10)], ["palace_top", Vector3(0, 60, 10), Vector3(0, 0, 0)]]
		G.pending_battle = b
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		if OS.get_environment("MODE") != "palace":
			node.hit_gate(99999.0)
			node.hit_gate(99999.0, true)
		cam2 = Camera3D.new()
		cam2.far = 600.0
		node.add_child(cam2)
		cam2.current = true
		return false
	t += d
	if shot < views.size():
		var v: Array = views[shot]
		cam2.look_at_from_position(v[1], v[2])
		if t > 2.0 + shot * 1.0:
			root.get_texture().get_image().save_png(OS.get_environment("OUT") + "/shot_%s.png" % v[0])
			shot += 1
		return false
	quit()
	return true
