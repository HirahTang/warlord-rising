extends SceneTree
# 模拟按键走一遍大地图界面： godot --path . -s tools/ui_test.gd   （需要窗口）
var G
var W
var t := 0.0
var stage := 0
var node = null
var fails := 0

func key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func tap(code: int) -> void:
	key(code, true)
	key(code, false)

func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1

func close_msgs() -> void:
	var guard := 0
	while node.msg_overlay != null and guard < 10:
		guard += 1
		var btns: Array = node.msg_overlay.find_children("*", "Button", true, false)
		btns[0].pressed.emit()

func _process(d: float) -> bool:
	t += d
	match stage:
		0:
			G = root.get_node("Game")
			W = root.get_node("World")
			root.get_node("Lang").lang = "zh"
			G.save_prefix = "user://selftest_"
			G.new_game("sanguo")
			node = load("res://scenes/Main.tscn").instantiate()
			root.add_child(node)
			stage = 1
			t = 0.0
		1:
			if t > 0.5:
				node._close_start() if node.start_overlay != null else null
				node.selected = "陈留"
				node._begin(G.enlist("陈留"))
				stage = 2
				t = 0.0
		2:
			if t > 0.4:
				check(node.msg_overlay != null, "开局弹出大地图说明")
				close_msgs()
				check(G.player.in_city and node.actions.get_child_count() > 6, "城内菜单 %d 项" % node.actions.get_child_count())
				tap(KEY_ESCAPE)
				stage = 3
				t = 0.0
		3:
			if t > 0.3:
				check(not G.player.in_city, "Esc 出城")
				key(KEY_D, true)
				stage = 4
				t = 0.0
		4:
			W.encounter = null if false else W.encounter
			if node.msg_overlay != null:      # 路上撞见敌人：避开
				close_msgs()
			if t > 3.0:
				key(KEY_D, false)
				var px: float = W.player_pos().x
				check(px > float(G.cities["陈留"].lon) + 0.5 and (G.day > 2.0 or G.month > 1), "按住 D 向东行军（经度 %.2f，%s）" % [px, G.date_text()])
				root.get_texture().get_image().save_png("user://ui_travel.png")
				# 回到陈留城下，按 E 进城
				G.player.pos = [float(G.cities["陈留"].lon) + 0.1, float(G.cities["陈留"].lat)]
				key(KEY_A, true)
				stage = 5
				t = 0.0
		5:
			if t > 0.25:
				key(KEY_A, false)
				check(node.near == "陈留", "走到陈留城下（near=%s）" % node.near)
				tap(KEY_E)
				stage = 6
				t = 0.0
		6:
			if t > 0.3:
				close_msgs()
				check(G.player.in_city and G.player.city == "陈留", "E 进城")
				node._set_mode("shop")
				stage = 7
				t = 0.0
		7:
			if t > 0.3:
				check(node.inv_win != null and node.inv_win.tab == "shop" and node.inv_win.tiles.size() >= 8, "市集窗口：%d 个格子" % (node.inv_win.tiles.size() if node.inv_win != null else 0))
				root.get_texture().get_image().save_png("user://ui_shop.png")
				tap(KEY_ESCAPE)
				stage = 8
				t = 0.0
		8:
			if t > 0.3:
				check(node.mode == "", "Esc 关菜单")
				tap(KEY_I)
				stage = 9
				t = 0.0
		9:
			if t > 0.3:
				check(node.mode == "bag" and node.inv_win != null and node.inv_win.tab == "inv", "I 打开装备窗口")
				root.get_texture().get_image().save_png("user://ui_bag.png")
				tap(KEY_ESCAPE)
				node._leave_city()
				var p: Dictionary = W.add("bandit", "", "山贼", W.player_pos() + Vector2(0.1, 0), 9)
				key(KEY_SPACE, true)
				stage = 10
				t = 0.0
		10:
			if t > 1.5:
				key(KEY_SPACE, false)
				print("    状态：mode=", node.mode, " in_city=", G.player.in_city, " overlay=", node.msg_overlay != null, " enc=", W.encounter != null, " notices=", G.notices.size(), " pending=", G.pending_battle != null, " parties=", W.parties.size())
				check(node.msg_overlay != null and W.encounter != null, "原地等候时山贼撞上来，弹出遭遇")
				root.get_texture().get_image().save_png("user://ui_encounter.png")
				print("失败项：%d" % fails)
				quit(fails)
				return true
	return false
