extends SceneTree
# 攻城战由 AI 两边代打，查有没有人卡住： godot --headless --path . -s tools/siege_test.gd [-- def]
# 每 5 秒按「阵营 × 区域」报一次人数；谁活着、没逃、却 12 秒没挪窝也没人可打，就点名。
var G
var stage := 0
var node = null
var fails := 0
var next_t := 5.0
var seen := {}        # id -> [pos, since]
var worst := 0.0
var stuck_log := {}
var mode := "att"
# [打法, 城内布局, 是否真打一场]：七种布局都查认路，其中三种各打一场
var runs: Array = [["att", "lv", false], ["att", "insula", false], ["att", "village", false], ["att", "camp", false], ["att", "maze", true], ["def", "jie", true], ["wall", "fang", true]]
var sim := true


func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1


func _start() -> void:
	var run: Array = runs.pop_front()
	mode = str(run[0])
	sim = bool(run[2])
	G.new_game("sanguo")
	G.notices.clear()
	G.player.name = "测试"
	G.enlist("陈留")
	G.player.rank = 3
	G.grant_squad()
	G.player.war = 60
	var b: Dictionary = G.make_battle("陈留", "濮阳") if mode == "att" else G.make_battle("濮阳", "陈留")
	b.player_side = 0 if mode == "att" else 1
	if mode == "wall":
		b.leads = true
		b.defense = "wall"
	b["plan"] = str(run[1])
	G.pending_battle = b
	G.last_result = null
	G.autopilot = true
	node = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(node)
	node.player.hp = 99999.0
	node.archer_los = not OS.has_environment("NOLOS")
	seen.clear()
	stuck_log.clear()
	worst = 0.0
	next_t = 5.0
	check(node.plan == str(run[1]) and _layout_ok() and node.solid_at(Vector3(15.6, 3, -60)) and node.solid_at(Vector3(20, 5, -51)) and not node.solid_at(Vector3(0, 2, -80)) and not node.solid_at(Vector3(20, 5, -51), true), "箭穿不过街坊、瓮城墙、城墙；大街上和城头射出的不受挡")
	var gz: float = -200.0
	for u in node.units[1]:
		if u.zone == 2 and absf(u.position.x) < 16.4 and u.position.z > -71.4:
			gz = u.position.z
	check(gz < -100.0, "开战时没有守军站在瓮城里")
	# 认路：城里任取两点，照着 city_route 一步步走，不穿墙就该走得到
	var rr := RandomNumberGenerator.new()
	rr.seed = 7
	var lost := 0
	var spots: Array = []
	while spots.size() < 60:
		var c := Vector3(rr.randf_range(-79.0, 79.0), 0, rr.randf_range(-133.0, -56.5))
		if not node.solid_at(c + Vector3(0, 1, 0)) and not node.solid_at(c + Vector3(0.5, 1, 0)) and not node.solid_at(c + Vector3(-0.5, 1, 0)) and not node.solid_at(c + Vector3(0, 1, 0.5)) and not node.solid_at(c + Vector3(0, 1, -0.5)) and not (absf(c.x) < 16.8 and c.z > -71.8):
			spots.append(c)
	for k in 30:
		var a0: Vector3 = spots[k * 2]
		var goal: Vector3 = spots[k * 2 + 1]
		var okr := false
		for _s in 1400:
			var wp: Vector3 = node.city_route(a0, goal)
			var dv := wp - a0
			if a0.distance_to(goal) < 0.5:
				okr = true
				break
			var nx := a0 + dv.normalized() * minf(0.3, dv.length())
			if node.solid_at(nx + Vector3(0, 1, 0)) or (absf(nx.x) < 16.4 and nx.z > -71.4):
				break
			a0 = nx
		if not okr:
			lost += 1
			print("    走不到 ", spots[k * 2], " → ", goal, " 停在 ", a0)
	check(lost == 0, "城内认路：30 组起止点都走得到（街、巷、后巷），不穿墙")
	print("== ", mode, " ", node.plan, " ", node.rows.size(), " 排 ", node.rows[0].cells.size(), " 座/排 ", "  攻 ", node.units[0].size(), " 守 ", node.units[1].size(), " 护城河 ", node.moat)


func _process(_d: float) -> bool:
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		_start()
		stage = 1
		return false
	if not sim or G.last_result != null or not is_instance_valid(node):
		print("   结果 ", G.last_result)
		if sim and is_instance_valid(node):
			print("   放箭 %d 支，半路被墙、屋、树挡下 %d 支" % [node.shots, node.shots_wasted])
		check(not sim or worst < 12.0, "%s：没有人久站不动（最久 %.0f 秒）" % [mode, worst])
		for k in stuck_log:
			print("    卡住 ", stuck_log[k])
		G.pending_battle = null
		for nd in get_nodes_in_group("battle"):      # 国都陷落后自动接上的宫城战也一并收掉
			nd.set_process(false)
			nd.queue_free()
		if runs.is_empty():
			print("FAILS ", fails)
			quit(fails)
			return true
		_start()
		return false
	var c: float = node.clock
	for tm in 2:
		for u in node.units[tm]:
			if u.dead or u.fleeing or not u.visible or node.over or u.stagger_t > 0.0:
				continue
			var id: int = u.get_instance_id()
			if not seen.has(id) or u.position.distance_to(seen[id][0]) > 1.5 or u.attack_t >= 0.0 or u.link_t >= 0.0 or not _has_work(u):
				seen[id] = [u.position, c]
				continue
			# 原地不动：若是守在该守的地方（眼前没有能去打的敌人）不算
			var idle: float = c - float(seen[id][1])
			if idle > 12.0:
				worst = maxf(worst, idle)
				stuck_log[id] = ("%.0fs " % c) + "队%d 区%d (%.0f, %.0f) %s%s 目标区 %s" % [tm, u.zone, u.position.x, u.position.z, u.weapon,
					" 骑" if u.mounted else "", str(u.target.zone) if is_instance_valid(u.target) else "-"]
	if c >= next_t:
		next_t += 5.0
		if OS.has_environment("PROBE") and int(c) in [10, 20, 30]:
			var k := 0
			for u in node.units[1]:
				if u.zone == 0 and not u.dead and k < 8:
					k += 1
					print("      守外 (%.0f, %.0f) hp %.0f/%.0f %s 目标 %s 距 %.0f 速 %.1f 骑%s" % [u.position.x, u.position.z, u.hp, u.max_hp, u.weapon,
						str(u.target.position.snapped(Vector3.ONE)) if is_instance_valid(u.target) else "-",
						u.position.distance_to(u.target.position) if is_instance_valid(u.target) else -1.0, u.get_real_velocity().length(), u.mounted])
			k = 0
			for u in node.units[0]:
				if not u.dead and k < 5:
					k += 1
					print("      攻 (%.0f, %.0f) hp %.0f/%.0f %s 速 %.1f" % [u.position.x, u.position.z, u.hp, u.max_hp, u.weapon, u.get_real_velocity().length()])
		var s := "%4.0fs " % c
		for tm in 2:
			var z := [0, 0, 0]
			for u in node.units[tm]:
				if not u.dead and not u.fleeing:
					z[u.zone] += 1
			s += " %s 外%d 墙%d 内%d" % ["攻" if tm == 0 else "守", z[0], z[1], z[2]]
		print(s, "  门", "破" if node.gate_open else "%d" % int(node.gate_hp), " 内门", "破" if node.gate2_open else "%d" % int(node.gate2_hp), " 挤", node.jam[0], "  停战 %.0f" % (c - node.last_hit_t))
	return false


# 真卡住：嵌在街坊的实心块里；或者同一区域里有敌人、离着八米开外，自己却不动（排在人堆后面的不算）
func _has_work(u) -> bool:
	if u.zone == 2 and node.solid_at(Vector3(u.position.x * 0.985, 1.0, u.position.z)) and node.solid_at(Vector3(u.position.x * 1.015, 1.0, u.position.z)):
		return true
	if u.is_ranged() or not is_instance_valid(u.target) or u.target.dead or u.target.zone != u.zone:
		return false
	if u.position.distance_to(u.target.position) < 8.0:
		return false
	for a in node.units[u.team]:      # 前头挤着自己人
		if a != u and not a.dead and a.position.distance_to(u.position) < 1.6:
			return false
	return true


# 布局自洽：每座院落挡箭，每条巷子、每条横街是通的，院落不压到大街、瓮城、城墙
func _layout_ok() -> bool:
	for row in node.rows:
		var zc: float = (float(row.z0) + float(row.z1)) / 2.0
		if float(row.z0) > -75.9 or float(row.z1) < -121.6 or row.cells.is_empty():
			return false
		for cell in row.cells:
			if not node.solid_at(Vector3((cell[0] + cell[1]) / 2.0, 2, zc)) or minf(absf(cell[0]), absf(cell[1])) < node.ave - 0.01 or maxf(absf(cell[0]), absf(cell[1])) > 77.01:
				print("    院落不对 ", cell, " z ", zc)
				return false
		for lx in row.lanes:
			if node.solid_at(Vector3(lx, 2, zc)) or node.solid_at(Vector3(lx + 0.9, 2, zc)) or node.solid_at(Vector3(lx - 0.9, 2, zc)):
				print("    巷子不通 ", lx, " z ", zc, " ", row.cells)
				return false
	for bd in node.bands:
		for x in [-70.0, -50.0, -20.0, 0.0, 20.0, 50.0, 70.0]:
			if node.solid_at(Vector3(x, 2, bd[2])):
				return false
	return true
