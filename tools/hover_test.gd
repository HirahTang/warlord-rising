extends SceneTree
# 大地图悬停提示： godot --path . -s tools/hover_test.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _at(lon: float, lat: float) -> void:
	var m = node.map
	Input.warp_mouse(m.cam.unproject_position(m.pos3(lon, lat, 0.15)))
func _tip_matches() -> bool:
	var m = node.map
	var sp: Array = m.spot_at(m._ray_ll(root.get_mouse_position()))
	var shown: bool = m.tip != null and m.tip.visible
	if sp[0] == "":
		return not shown
	var f: String = str(G.cities[sp[1]].f) if sp[0] == "city" else G.village_f(str(sp[1]))
	return shown and m.tip_lb.text.contains(str(sp[1])) and m.tip_lb.text.contains(G.fname(f))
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
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node._back()
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.0:
		_at(float(G.cities["陈留"].lon), float(G.cities["陈留"].lat))
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		var m = node.map
		var c_ll := Vector2(float(G.cities["陈留"].lon), float(G.cities["陈留"].lat))
		check(m.spot_at(c_ll) == ["city", "陈留"], "城的位置认得出是这座城")
		check(_tip_matches(), "光标下是什么，牌子就写什么（%s）" % (m.tip_lb.text.replace("\n", " / ") if m.tip != null and m.tip.visible else "无"))
		root.get_texture().get_image().save_png("user://hover_city.png")
		var v: String = ""
		for k in G.villages:
			if G.villages[k].city == "濮阳":
				v = k
		check(m.spot_at(Vector2(float(G.villages[v].lon), float(G.villages[v].lat))) == ["village", v], "村的位置认得出是这个村")
		_at(float(G.villages[v].lon), float(G.villages[v].lat))
		stage = 4
		t = 0.0
	elif stage == 4 and t > 0.6:
		var m = node.map
		check(_tip_matches(), "换个地方也对得上（%s）" % (m.tip_lb.text.replace("\n", " / ") if m.tip.visible else "无"))
		root.get_texture().get_image().save_png("user://hover_village.png")
		_at(float(G.cities["陈留"].lon) + 1.2, float(G.cities["陈留"].lat) + 1.1)
		stage = 5
		t = 0.0
	elif stage == 5 and t > 0.6:
		check(_tip_matches(), "第三处也对得上")
		check(node.map.spot_at(Vector2(60.0, 60.0))[0] == "", "荒地上什么都不是")
		print("FAILS ", fails)
		quit(fails)
		return true
	return false
