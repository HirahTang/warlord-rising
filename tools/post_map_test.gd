extends SceneTree
# 城很多时在大地图上拖动、再用鼠标点远处的城差遣将领（需要窗口）： godot --path . -s tools/post_map_test.gd
var G
var node = null
var stage := 0
var t := 0.0
var fails := 0
var far := ""
var gen := ""
var drags := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func mouse(at: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = down
	e.position = at
	e.global_position = at
	Input.parse_input_event(e)
func move(at: Vector2, rel: Vector2) -> void:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.global_position = at
	e.relative = rel
	Input.parse_input_event(e)
func screen_of(c: String) -> Vector2:
	var m = node.map
	return m.cam.unproject_position(m.ground(float(G.cities[c].lon), float(G.cities[c].lat)))
func on_screen(c: String) -> bool:
	var m = node.map
	var p: Vector3 = m.ground(float(G.cities[c].lon), float(G.cities[c].lat))
	var s := screen_of(c)
	return not m.cam.is_position_behind(p) and s.x > 260 and s.x < 1150 and s.y > 120 and s.y < 700      # 避开两侧面板和底栏
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		var me := str(G.player.f)
		for c in G.faction_cities(me):
			G.cities[c].f = "player"
		for g in G.gens:
			if str(G.gens[g].f) == me:
				G.gens[g].f = "player"
		G.factions["player"] = G.factions[me].duplicate(true)
		G.player.f = "player"
		# 吞出一大片连成一体的地盘：从陈留一圈圈往外，共 40 座城
		var home := str(G.player.city)
		var q: Array = [home]
		var seen := {home: 0}
		while not q.is_empty() and seen.size() < 40:
			var c: String = q.pop_front()
			for n in G.adj[c]:
				if not seen.has(n) and seen.size() < 40:
					seen[n] = int(seen[c]) + 1
					G.cities[n].f = "player"
					q.append(n)
		var best := 0
		for c in seen:
			if int(seen[c]) > best:
				best = int(seen[c])
				far = c
		gen = G.my_gens()[0]
		G.gens[gen].city = home
		print("己方城 ", G.faction_cities("player").size(), "，最远的 ", far, "，离陈留 ", best, " 站")
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node.sel_gen = gen
		node._open_page("court")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.5:
		node.post_mode = "gov"
		node._set_mode("post")
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.5:
		check(node.mode == "post" and node.map.targets.size() == 40, "选城模式，40 座己方城都可选（%d）" % node.map.targets.size())
		check(not on_screen(far), "最远的%s一开始不在画面里（屏幕坐标 %s）" % [far, str(screen_of(far).round())])
		var nb := 0
		var cancel: Button = null
		for b in node.actions.get_children():
			if b is Button and not b.is_queued_for_deletion():
				nb += 1
				if b.text.contains("取消"):
					cancel = b
		check(nb == 7 and cancel != null and cancel.global_position.y + cancel.size.y < 840.0 and node.hint_lbl.global_position.y > 0.0, "右栏只列最近 6 座，“取消”和说明文字都在屏内（%d 个，取消底边 y=%d）" % [nb, roundi(cancel.global_position.y + cancel.size.y) if cancel != null else -1])
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT"))
		stage = 4
		t = 0.0
	elif stage == 4 and t > 0.25:
		if on_screen(far) or drags >= 12:
			check(on_screen(far), "拖了 %d 次地图后%s进了画面（%s）" % [drags, far, str(screen_of(far).round())])
			check(node.mode == "post", "拖动地图不会误选城、不会退出选城")
			stage = 5
			t = 0.0
			return false
		# 真鼠标拖：按下、分几步移动、松开；朝着目标城的方向把地图拽过来
		var s := screen_of(far)
		var dir := (Vector2(700, 420) - s)
		var step := dir.limit_length(420.0)
		var a := Vector2(700, 420) - step * 0.5
		mouse(a, true)
		for i in 6:
			move(a + step * (i + 1) / 6.0, step / 6.0)
		mouse(a + step, false)
		drags += 1
		t = 0.0
	elif stage == 5 and t > 0.4:
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT").replace(".png", "2.png"))
		var at := screen_of(far)
		move(at, Vector2.ZERO)
		mouse(at, true)
		mouse(at, false)
		stage = 6
		t = 0.0
	elif stage == 6 and t > 0.5:
		check(G.gens[gen].has("post") and str(G.gens[gen].post.to) == far and bool(G.gens[gen].post.gov), "鼠标点中%s：%s领命前往就任太守（%s）" % [far, gen, G.role_text(gen)])
		check(node.mode == "court", "回到将领面板")
		var eta: int = G.post_eta(str(G.gens[gen].city), far)
		check(G.road_party(gen) != null, "地图上有了赴任的队伍")
		for i in 200:
			root.get_node("World").step(0.5)
		check(G.gov_of(far) == gen, "走了 %d 站后到任" % eta)
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
