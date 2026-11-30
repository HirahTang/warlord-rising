extends SceneTree
# 与地图上非敌对队伍打交道： godot --path . -s tools/talk_test.gd   （需要窗口）
var G
var W
var t := 0.0
var stage := 0
var node = null
var fails := 0
var cv: Dictionary
var pt: Dictionary

func key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)

func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1

func btns() -> Array:
	return node.msg_overlay.find_children("*", "Button", true, false) if node.msg_overlay != null else []

func press(sub: String) -> bool:
	for b in btns():
		if str(b.text).contains(sub):
			b.pressed.emit()
			return true
	return false

func _process(d: float) -> bool:
	t += d
	match stage:
		0:
			G = root.get_node("Game")
			W = root.get_node("World")
			root.get_node("Lang").lang = "zh"
			G.save_prefix = "user://selftest_"
			G.new_game("sanguo")
			G.begin_at("陈留")
			G.player.gold = 500
			G.notices.clear()
			node = load("res://scenes/Main.tscn").instantiate()
			root.add_child(node)
			stage = 1
			t = 0.0
		1:
			if t > 0.8:
				node._leave_city()
				W.parties.clear()
				cv = W.add("caravan", "曹操", "商队", W.player_pos() + Vector2(0.15, 0.0), 14, {"home": "陈留", "to": "濮阳", "cargo": 200})
				key(KEY_SPACE, true)
				stage = 2
				t = 0.0
		2:
			if t > 0.7:
				key(KEY_SPACE, false)
				check(node.near_p == int(cv.id) and node.hint_lbl.text.contains("搭话"), "走近商队，提示可以搭话")
				key(KEY_E, true)
				key(KEY_E, false)
				stage = 3
				t = 0.0
		3:
			if t > 0.5:
				check(btns().size() == 4, "商队：买卖 / 打听 / 劫掠 / 告辞（%d 项）" % btns().size())
				press("打听")
				stage = 4
				t = 0.0
		4:
			if t > 0.5:
				check(node.msg_overlay != null and btns().size() == 1, "打听到一条消息")
				press("多谢")
				key(KEY_E, true)
				key(KEY_E, false)
				stage = 5
				t = 0.0
		5:
			if t > 0.5:
				press("做买卖")
				stage = 6
				t = 0.0
		6:
			if t > 0.5:
				check(node.mode == "trade" and G.trade_caravan == int(cv.id) and G.act_trade("grain", 2) == "" and G.grain() >= 2, "同商队做买卖：买进 2 份粮食")
				key(KEY_ESCAPE, true)
				key(KEY_ESCAPE, false)
				stage = 7
				t = 0.0
		7:
			if t > 0.5:
				check(node.mode == "" and G.trade_caravan == -1 and G.act_trade("grain", 1) != "", "离开商队后不能凭空买卖")
				W.parties.clear()
				pt = W.add("patrol", "袁绍", "颜良", W.player_pos() + Vector2(0.15, 0.0), 30, {"home": "南皮", "gens": ["颜良"]})
				key(KEY_SPACE, true)
				stage = 8
				t = 0.0
		8:
			if t > 0.7:
				key(KEY_SPACE, false)
				key(KEY_E, true)
				key(KEY_E, false)
				stage = 9
				t = 0.0
		9:
			if t > 0.5:
				check(btns().size() == 4, "在野遇将领：投效 / 打听 / 动手 / 告辞（%d 项）" % btns().size())
				press("投效")
				stage = 10
				t = 0.0
		10:
			if t > 0.4:
				check(G.player.f == "袁绍" and G.squad_size() >= 5, "就地投效袁绍（随军 %d 人）" % G.squad_size())
				print("失败项：%d" % fails)
				quit(fails)
				return true
	return false
