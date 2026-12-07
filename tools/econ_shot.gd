extends SceneTree
# 收支页与村里征税按钮的截图： godot --path . -s tools/econ_shot.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null
var fails := 0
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
		for p in root.get_node("World").parties.duplicate():
			root.get_node("World").remove(p)
		G.grant_squad(40)
		var v: String = G.city_villages("陈留")[0]
		G.villages[v]["owner"] = G.ME
		G.player.gov = "陈留"
		G.book("levy", 54)
		G.leave_city()
		G.enter_village(v)
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 2.5:
		var n := 0
		for b in node.actions.get_children():
			if b is Button and (b.text.contains("征税") or b.text.contains("收齐")):
				n += 1
		print("  ok   " if n == 2 else "  FAIL ", "村里有两个征税按钮：", n)
		fails += 0 if n == 2 else 1
		root.get_texture().get_image().save_png("user://econ_village.png")
		node._open_page("econ")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 3.0:
		var ok: bool = node.inv_win != null and node.inv_win.tab == "econ"
		print("  ok   " if ok else "  FAIL ", "收支页打开")
		fails += 0 if ok else 1
		root.get_texture().get_image().save_png("user://econ_page.png")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
