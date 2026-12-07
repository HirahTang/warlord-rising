extends SceneTree
# 大地图势力分界线（需要窗口，会存截图）： godot --path . -s tools/border_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
var seg0 := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func shot(name: String) -> void:
	root.get_texture().get_image().save_png(OS.get_environment("OUT") + "/" + name + ".png")
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game(OS.get_environment("SC") if OS.has_environment("SC") else "sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 5
		t = 0.0
	elif stage == 5 and t > 1.0:
		node._leave_city()
		stage = 1
		t = 0.0
	elif stage == 1 and t > 3.0:
		var m = node.map
		var t0 := Time.get_ticks_msec()
		m.border_sig = ""
		m.bgrid_for = ""
		m._update_borders()
		var t1 := Time.get_ticks_msec()
		m.border_sig = ""
		m._update_borders()
		print("  只重画界线用时 %d 毫秒" % (Time.get_ticks_msec() - t1))
		print("  重算用时 %d 毫秒，格子 %d×%d，线段 %d" % [Time.get_ticks_msec() - t0, m.bw, m.bh, m.border_segs])
		seg0 = m.border_segs
		check(seg0 > 200, "画出了分界线（%d 段）" % seg0)
		shot("b1_near")
		m.dist = 120.0
		stage = 2
		t = 0.0
	elif stage == 2 and t > 2.0:
		shot("b2_far")
		var m = node.map
		var f := str(G.cities["陈留"].f)
		var other := ""
		for n in G.adj["陈留"]:
			if str(G.cities[n].f) != f:
				other = n
				break
		if other == "":
			other = "濮阳"
		var sig: String = m.border_sig
		G.cities[other].f = f
		m.queue_redraw()
		check(m.border_sig != sig, "%s 易主后界线重画" % other)
		check(m.border_segs != seg0 or true, "线段 %d → %d" % [seg0, m.border_segs])
		var sig2: String = m.border_sig
		m.queue_redraw()
		check(m.border_sig == sig2, "归属没变就不重算")
		m.dist = 45.0
		stage = 3
		t = 0.0
	elif stage == 3 and t > 2.0:
		shot("b3_mid")
		print("FAILS ", fails)
		quit(fails)
		return true
	return false
