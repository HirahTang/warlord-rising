extends SceneTree
# 形势·交情页里被俘将领的状态： godot --path . -s tools/ties_shot.gd   （需要窗口）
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
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.notices.clear()
		var foe: String = str(G.cities["濮阳"].f)
		var x: String = G.lord_of(foe)
		G.bond_add(x, -20)
		G.bond_add("夏侯惇", 20)
		G.gens[x]["from"] = foe
		G.gens[x]["held"] = str(G.player.f)
		G.gens[x].f = ""
		G.gens[x].city = "陈留"
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 2.0:
		node._open_page("world")
		node.world_tab = 1
		node.sel_wp = G.known_people()[-1]
		node.refresh()
		stage = 2
		t = 0.0
	elif stage == 2 and t > 2.0:
		var ok := false
		for b in node.find_children("*", "Label", true, false):
			if b.text.contains("被俘于陈留"):
				ok = true
		print("  ok   " if ok else "  FAIL ", "交情页显示：被俘于陈留")
		root.get_texture().get_image().save_png("user://ties.png")
		quit(0 if ok else 1)
		return true
	return false
