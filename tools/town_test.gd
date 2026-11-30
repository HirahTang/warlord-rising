extends SceneTree
# 城里 ↔ 界面 的来回切换： godot --path . -s tools/town_test.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var fails := 0
var total := 0.0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(d: float) -> bool:
	t += d
	total += d
	if total > 90.0:      # 兜底：出了岔子也要退出，不要挂着
		print("  FAIL 超时")
		quit(1)
		return true
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.enlist("洛阳")
		G.notices.clear()
		change_scene_to_file("res://scenes/Town.tscn")
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0 and (t > 10.0 or (current_scene != null and current_scene.name == "Town")):
		check(current_scene != null and current_scene.name == "Town" and current_scene.spots.size() == 5, "进到城里，有 5 处可办事")
		current_scene._leave("trade")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.0 and (t > 10.0 or (current_scene != null and current_scene.name == "Main")):
		check(current_scene.name == "Main" and current_scene.mode == "trade" and G.town_return, "走到货栈：打开货物买卖")
		G.player.gold = 500
		var gr0: int = G.grain()
		check(G.act_trade("grain", 3) == "" and G.grain() == gr0 + 3, "买进 3 份粮食")
		current_scene._set_mode("")
		stage = 3
		t = 0.0
	elif stage == 3 and t > 1.0 and (t > 10.0 or (current_scene != null and current_scene.name == "Town")):
		check(current_scene.name == "Town" and not G.town_return, "关掉界面，回到街上")
		current_scene._leave("")
		stage = 4
		t = 0.0
	elif stage == 4 and t > 1.0 and (t > 10.0 or (current_scene != null and current_scene.name == "Main")):
		check(current_scene.name == "Main" and current_scene.mode == "" and G.player.in_city, "从城门回到城市菜单")
		print("失败项：%d" % fails)
		quit(fails)
		return true
	return false
