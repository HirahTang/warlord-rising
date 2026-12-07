extends SceneTree
# 城门破后骑兵是否还赖在门口： godot --headless --path . -s tools/gate_cav_test.gd
var G
var stage := 0
var node = null
var seen := {}
var next_t := 5.0
var opened := false
var fails := 0
var stuck := {}
var dumped := false
var dump_at := 0.0
func _process(_d: float) -> bool:
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = "测试"
		G.enlist("陈留")
		G.player.rank = 3
		G.player.lead = 60
		G.grant_squad(int(OS.get_environment("SQ")) if OS.has_environment("SQ") else 40)
		var frac := float(OS.get_environment("CAV")) if OS.has_environment("CAV") else 1.0
		for i in G.player.squad.size():
			if float(i) / G.player.squad.size() < frac:
				G.player.squad[i].k = "cav"
		if OS.has_environment("ATT"):
			G.cities["陈留"].troops = int(OS.get_environment("ATT"))
		if OS.has_environment("DEF"):
			G.cities["濮阳"].troops = int(OS.get_environment("DEF"))
		var b: Dictionary = G.make_battle("陈留", "濮阳")
		b.player_side = 0
		if OS.has_environment("PLAN"):
			b["plan"] = OS.get_environment("PLAN")
		G.pending_battle = b
		G.last_result = null
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		var m := 0
		for u in node.units[0]:
			if u.mounted:
				m += 1
		print("攻方 ", node.units[0].size(), " 人，其中骑兵 ", m, "  护城河 ", node.moat)
		stage = 1
		return false
	if G.last_result != null or not is_instance_valid(node) or node.clock > 480.0:
		for k in stuck:
			print("  卡住 ", stuck[k])
		print("  ok   " if stuck.is_empty() else "  FAIL ", "城门破后没有骑兵赖在门口（%d 骑）" % stuck.size())
		quit(0 if stuck.is_empty() else 1)
		return true
	var c: float = node.clock
	if not opened and OS.has_environment("FORCE") and c > float(OS.get_environment("FORCE")):      # 等骑兵在门前挤成一堆，再把两道门都打开
		node.hit_gate(99999.0)
		node.hit_gate(99999.0, true)
	if not opened and node.breached():
		opened = true
		print("  %.0fs 两道门破" % c)
	if c >= next_t:
		next_t += 30.0
		var m2 := 0
		var near := 0
		var ins := 0
		for u in node.units[0]:
			if not u.dead and u.mounted:
				m2 += 1
				if u.zone == 0 and u.position.z < -38.0:
					near += 1
				if u.zone == 2:
					ins += 1
		print("  %3.0fs 骑兵 %d，门口一带 %d，城内 %d，后队 %d  门开 %s/%s" % [c, m2, near, ins, node.pool[0], str(node.gate_open), str(node.gate2_open)])
	if not opened:
		return false
	for u in node.units[0]:
		if node.over:
			seen.clear()
			break
		if u.dead or u.fleeing or not u.mounted or u.is_player or u.zone != 0 or u.position.z > -38.0:
			continue
		var id: int = u.get_instance_id()
		if not seen.has(id) or u.position.distance_to(seen[id][0]) > 1.5:
			seen[id] = [u.position, c]
			continue
		if c - float(seen[id][1]) > 8.0:
			if u.position.z < -47.0:      # 瓮城里排队：门内正在厮杀就不算卡（前头真有人挡着）
				var fight := false
				for e in node.units[1]:
					if not e.dead and e.zone == 2 and absf(e.position.x) < 22.0 and e.position.z > -84.0:
						fight = true
						break
				if fight:
					continue
			stuck[id] = "%.0fs (%.1f, %.1f) 朝向 %.2f 马速 %.1f 实速 %.1f 攻 %.1f 目标 %s sx %.1f yard %s" % [c, u.position.x, u.position.z, u.rotation.y, u.horse_v, u.get_real_velocity().length(), u.attack_t,
				(str(u.target.position.snapped(Vector3.ONE)) + " 区%d" % u.target.zone) if is_instance_valid(u.target) and not u.target.dead else "-", u.siege_x, str(u.yard)] + (" 亲兵 令%d" % node.order_for(u) if u.in_squad else " 友军") + " 主将区%d(%.0f,%.0f)" % [node.player.zone, node.player.position.x, node.player.position.z] + " 该走 %s 晕 %.1f" % [str(u._siege_move().snapped(Vector3.ONE * 0.1)), u.stagger_t]
	if not stuck.is_empty() and not dumped and c - dump_at > 0.0:
		dumped = true
		var rows: Array = []
		for tm in 2:
			for u in node.units[tm]:
				if u.dead or absf(u.position.x) > 19.0 or u.position.z > -44.0 or u.position.z < -82.0 or u.zone == 1:
					continue
				rows.append([u.position.z, "    %s 区%d (%.1f, %.1f)%s 实速 %.1f 攻 %.1f 绕 %.1f 目标 %s%s" % ["攻" if tm == 0 else "守", u.zone, u.position.x, u.position.z, " 骑" if u.mounted else "", u.get_real_velocity().length(), u.attack_t, u.side_t,
					(str(u.target.position.snapped(Vector3.ONE)) + " 区%d" % u.target.zone) if is_instance_valid(u.target) and not u.target.dead else "-", " 亲兵" if u.in_squad else ""] + ((" 马速 %.1f 该走 %s 朝 %.2f 晕 %.1f 冷 %.1f sx %.1f" % [u.horse_v, str(u._siege_move().snapped(Vector3.ONE * 0.1)), u.rotation.y, u.stagger_t, u.cd, u.siege_x]) if u.zone == 0 and tm == 0 else "")])
		rows.sort_custom(func(x, y): return x[0] > y[0])
		print("  %.0fs 门洞到门内一带的人（由外到内）：门 %s/%s 挤 %s over %s" % [c, str(node.gate_open), str(node.gate2_open), str(node.jam), str(node.over)])
		for r in rows:
			print(r[1])
	return false
