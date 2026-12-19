extends SceneTree
# 野战列阵：列阵而进、接敌散阵、后排压紧、撑不住的兵各自溃逃。
#   godot --path . -s tools/form_test.gd      （OUT=目录 时从高处拍几张图，需要窗口；FOE=敌军人数）
var G
var stage := 0
var node = null
var fails := 0
var oks := 0
var shot_i := 0
var eye: Camera3D
var z_start := [0.0, 0.0]
var checked_march := false
var hit_at := -1.0
var max_flee := [0, 0]
var fled_seen := [0, 0]
var squeezed := false
var next_log := 0.0
var shot_plan := [6.0, -1.0, -1.0]

func check(ok: bool, what: String) -> void:
	if ok:
		oks += 1
	else:
		fails += 1
	print(("  ok   " if ok else "  FAIL ") + what)

func row_spread(team: int) -> float:      # 还在阵里的头排近战：站得齐不齐（z 的标准差）
	var zs: Array = []
	for u in node.units[team]:
		if u.formed and not u.is_ranged() and not u.mounted and not u.in_squad and not u.is_general and not u.is_player:
			zs.append(u.position.z - node.slot_pos(u).z)
	if zs.size() < 5:
		return -1.0
	var m := 0.0
	for z in zs:
		m += z
	m /= zs.size()
	var v := 0.0
	for z in zs:
		v += (z - m) * (z - m)
	return sqrt(v / zs.size())

func shot(tag: String) -> void:
	if not OS.has_environment("OUT"):
		return
	root.get_texture().get_image().save_png(OS.get_environment("OUT") + "/form_%d_%s.png" % [shot_i, tag])
	shot_i += 1

func _process(_d: float) -> bool:
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.month = 5
		G.player.name = "测试"
		G.enlist("陈留")
		G.player.rank = 3
		G.player.lead = 60
		G.grant_squad(30)
		G.cities["陈留"].troops = 900
		G.leave_city()
		var W = root.get_node("World")
		var foe := int(OS.get_environment("FOE")) if OS.has_environment("FOE") else 260
		var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), foe, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": {"to": "陈留", "from": "南皮", "att_f": "袁绍"}})
		G.fight_party(p)
		G.notices.clear()
		G.last_result = null
		var mine := int(OS.get_environment("MINE")) if OS.has_environment("MINE") else 240
		G.pending_battle["def_troops" if int(G.pending_battle.player_side) == 1 else "att_troops"] = mine
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		print("兵力 ", node.troops, " 上场 ", [node.units[0].size(), node.units[1].size()], " 列阵 ", node.form_on)
		check(node.form_on[0] and node.form_on[1], "野战两军都列阵")
		z_start = [node.form_z[0], node.form_z[1]]
		if OS.has_environment("OUT"):
			eye = Camera3D.new()
			eye.fov = 50.0
			eye.far = 600.0
			root.add_child(eye)
			eye.position = Vector3(95, 60, 0)
			eye.look_at(Vector3(0, 0, 0))
			eye.current = true
		stage = 1
		return false
	if stage == 2:
		return true
	var over: bool = G.last_result != null or not is_instance_valid(node)
	if not over:
		var c: float = node.clock
		for t in 2:
			var nf := 0
			for u in node.units[t]:
				if u.fleeing:
					nf += 1
			if not node.over:
				max_flee[t] = maxi(max_flee[t], nf)
			fled_seen[t] = node.fled[t]
		if node.form_sq[0] < 0.9 or node.form_sq[1] < 0.9:
			squeezed = true
		if hit_at < 0.0 and (node.form_hit[0] or node.form_hit[1]):
			hit_at = c
			shot_plan[1] = c + 4.0
			shot_plan[2] = c + 25.0
		if eye != null:
			eye.current = true
			var mz: float = (node.form_z[0] + node.form_z[1]) * 0.5
			eye.position = Vector3(95, 60, mz)
			eye.look_at(Vector3(0, 0, mz))
			for i in 3:
				if shot_plan[i] > 0.0 and c >= shot_plan[i]:
					shot_plan[i] = -1.0
					shot(["march", "clash", "melee"][i])
		if not checked_march and c >= 8.0:
			checked_march = true
			check(node.form_z[0] < z_start[0] - 12.0 and node.form_z[1] > z_start[1] + 12.0, "八秒后两条阵线都往前推了十几米（%.0f→%.0f，%.0f→%.0f）" % [z_start[0], node.form_z[0], z_start[1], node.form_z[1]])
			var s0 := row_spread(0)
			var s1 := row_spread(1)
			check(s0 >= 0.0 and s0 < 0.6 and s1 >= 0.0 and s1 < 0.6, "行进中各人都在自己的位置上（前后偏差 %.2f / %.2f 米）" % [s0, s1])
		if c >= next_log:
			next_log += 5.0
			var fm := [0, 0]
			for t in 2:
				for u in node.units[t]:
					if u.formed:
						fm[t] += 1
			print("%3.0fs 场上 %s 后队 %s 在阵 %s 阵线 %.0f/%.0f 进深 %.2f/%.2f 在逃 %s 已逃 %s" % [c, [node.units[0].size(), node.units[1].size()], node.pool, fm, node.form_z[0], node.form_z[1], node.form_sq[0], node.form_sq[1], max_flee, node.fled])
		if c > 400.0:
			check(false, "四百秒还没打完")
			over = true
	if over:
		check(hit_at > 0.0 and hit_at < 40.0, "四十秒内接战（%.1f 秒）" % hit_at)
		check(squeezed, "接敌后后排往前压紧")
		check(max_flee[0] + max_flee[1] > 0, "溃败之前就有人先逃（最多同时 %s 人在逃，逃出战场 %s 人）" % [max_flee, fled_seen])
		var r = G.last_result
		check(r != null, "打出了结果")
		if r != null:
			print("结果 ", {"winner": r.winner, "att_left": r.att_left, "def_left": r.def_left})
			check(int(r.att_left) <= node.troops[0] if is_instance_valid(node) else true, "攻方余部不超过原有兵力")
		print("FAILS %d  ok %d" % [fails, oks])
		stage = 2
		quit(1 if fails > 0 else 0)
		return true
	return false
