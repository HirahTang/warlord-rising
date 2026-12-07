extends SceneTree
# 不用鼠标：J 攻击、K 格挡、方向键转视角（需要窗口）： godot --path . -s tools/keys_test.gd
var G
var t := 0.0
var stage := 0
var node = null
var fails := 0
var yaw0 := 0.0
var pitch0 := 0.0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func key(code: int, down: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = code
	e.keycode = code
	e.pressed = down
	Input.parse_input_event(e)
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		G.grant_squad()
		G.leave_city()
		var W = root.get_node("World")
		var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 60, {"home": "南皮", "gens": [], "vet": 1.0, "b": {"to": "陈留"}})
		G.fight_party(p)
		G.notices.clear()
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE      # 就当没有鼠标
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		node.player.hp = 99999.0
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		root.get_viewport().get_texture().get_image().save_png(OS.get_environment("SHOT"))
		key(KEY_J, true)
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.5:
		check(node.player.attack_t >= 0.0 and node.player.holding, "按住 J：举起兵器蓄势（attack_t %.2f holding %s）" % [node.player.attack_t, str(node.player.holding)])
		key(KEY_J, false)
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.15:
		check(not node.player.holding, "松开 J：出手")
		stage = 4
		t = 0.0
	elif stage == 4 and t > 1.5:
		key(KEY_K, true)
		stage = 5
		t = 0.0
	elif stage == 5 and t > 0.3:
		check(node.player.blocking, "按住 K：格挡")
		key(KEY_K, false)
		yaw0 = node.yaw
		pitch0 = node.pitch
		key(KEY_RIGHT, true)
		stage = 6
		t = 0.0
	elif stage == 6 and t > 0.4:
		check(not node.player.blocking, "松开 K：放下")
		check(node.yaw < yaw0 - 0.3 and node.look_acc.x > 5.0, "按住 →：视角右转 %.2f，出招方向带向右（%.0f）" % [yaw0 - node.yaw, node.look_acc.x])
		check(node.player._pick_player_move(0.0, 0.0) == "slash_r", "此时出手是右斩")
		key(KEY_RIGHT, false)
		key(KEY_UP, true)
		stage = 7
		t = 0.0
	elif stage == 7 and t > 0.4:
		check(node.pitch < pitch0 - 0.1 or node.pitch <= -0.44, "按住 ↑：视角上抬（%.2f → %.2f）" % [pitch0, node.pitch])
		key(KEY_UP, false)
		print("FAILS ", fails)
		quit(1 if fails > 0 else 0)
		return true
	return false
