extends SceneTree
# 实打一场野战，查新的战斗规则： godot --path . -s tools/fight_test.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null
var fails := 0
var unhorsed := 0
var cav0 := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _mounted() -> int:
	var n := 0
	for tm in 2:
		for u in node.units[tm]:
			if u.mounted and not u.dead:
				n += 1
	return n
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = false
		G.new_game("sanguo")
		G.month = 5
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.player.lead = 6
		G.grant_squad()
		G.add_item("steel_dao")
		G.leave_city()
		var W = root.get_node("World")
		var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 90, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": {"to": "陈留"}})
		G.fight_party(p)
		G.notices.clear()
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		cav0 = _mounted()
		# 出手方向跟着视角走
		var pl = node.player
		node.look_acc = Vector2(40, 0)
		check(pl._pick_player_move(0.0, 0.0) == "slash_r", "视角往右带：右斩")
		node.look_acc = Vector2(-3, -40)
		check(pl._pick_player_move(0.0, 0.0) == "chop", "视角往上带：当头劈下")
		node.look_acc = Vector2(0, 40)
		check(pl._pick_player_move(0.0, 0.0) == "thrust", "视角往下带：突刺")
		node.look_acc = Vector2.ZERO
		check(pl._pick_player_move(0.0, -1.0) == "slash_l", "视角不动、脚下往左：左斩")
		pl.start_attack("slash_r")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.6:
		check(node.dir_arrow != null, "准星旁有出手方向的箭头")
		root.get_texture().get_image().save_png("user://fight_a.png")
		stage = 3
		t = 0.0
	elif stage == 3 and t > 14.0:
		root.get_texture().get_image().save_png("user://fight_b.png")
		check(cav0 > 0, "开战时有 %d 骑；打了一阵还骑着马的 %d 骑" % [cav0, _mounted()])
		# 主角倒下：战斗继续，镜头跟着部下
		var pl = node.player
		if is_instance_valid(pl) and not pl.dead:
			pl.invuln = 0.0
			pl.blocking = false
			pl.horse_hp = 0.0
			pl.take_damage(99999.0, null, pl.position + Vector3(0, 0, 1))
		check(node.player_down and (node.spectating or node.over), "主角倒下后战斗没有立刻结束（观战 %s）" % str(node.spectating))
		stage = 4
		t = 0.0
	elif stage == 4 and t > 4.0:
		check(node.over or (node.spec != null and is_instance_valid(node.spec)), "镜头跟上了还在打的部下")
		root.get_texture().get_image().save_png("user://fight_c.png")
		if not node.over:
			node._finish_numeric()
		stage = 5
		t = 0.0
	elif stage == 5 and t > 3.0:
		check(node.over and node.winner >= 0, "交给余部了结，分出胜负")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
