extends SceneTree
# 野战里后队补上来的近战兵会不会被自家弓箭手那一排挡住： godot --headless --path . -s tools/archer_block_test.gd
var G
var stage := 0
var node = null
var seen := {}
var stuck := {}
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
		G.player.lead = 90
		G.grant_squad(int(OS.get_environment("SQ")) if OS.has_environment("SQ") else 500)
		for i in G.player.squad.size():
			G.player.squad[i].k = "bow" if i % 2 == 0 else ("spear" if i % 4 == 1 else "dao")
		G.leave_city()
		var W = root.get_node("World")
		var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 500, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": {"to": "陈留"}})
		G.fight_party(p)
		G.notices.clear()
		G.last_result = null
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		print("我方上场 ", node.units[node.pteam].size(), " 后队 ", node.pool[node.pteam], "；敌方上场 ", node.units[1 - node.pteam].size(), " 后队 ", node.pool[1 - node.pteam])
		stage = 1
		return false
	if G.last_result != null or not is_instance_valid(node) or node.over or node.clock > 200.0:
		for k in stuck:
			print("  卡住 ", stuck[k])
		print("  ok   " if stuck.is_empty() else "  FAIL ", "没有近战兵被自家弓箭手挡在后面（%d 人，打了 %.0f 秒）" % [stuck.size(), node.clock if is_instance_valid(node) else -1.0])
		quit(0 if stuck.is_empty() else 1)
		return true
	var c: float = node.clock
	for t in 2:
		for u in node.units[t]:
			if u.dead or u.is_ranged() or u.is_player or u.fleeing:
				continue
			var id: int = u.get_instance_id()
			if not seen.has(id) or u.position.distance_to(seen[id][0]) > 1.2 or u.attack_t >= 0.0:
				seen[id] = [u.position, c]
				continue
			if c - float(seen[id][1]) < 6.0 or stuck.has(id):
				continue
			var foe = node.nearest_enemy(u)
			if foe == null or foe.position.distance_to(u.position) < 5.0:
				continue      # 贴着敌人：是在打，不是堵
			var arch := 0
			for a in node.units[t]:
				if a != u and not a.dead and a.is_ranged() and a.position.distance_to(u.position) < 1.6:
					arch += 1
			if arch > 0:
				stuck[id] = "%.0fs 队 %d %s (%.1f, %.1f) 身边弓手 %d 人，离最近的敌人 %.0f 米" % [c, t, u.weapon, u.position.x, u.position.z, arch, foe.position.distance_to(u.position)]
	return false
