extends SceneTree
# 野战地形与水战： godot [--headless] --path . -s tools/terrain_test.gd   （开窗口时顺带存截图 user://terrain_*.png）
var G
var W
var t := 0.0
var stage := 0
var node = null
var fails := 0
var kinds: Array = ["plain", "hill", "mountain", "forest", "coast", "sea"]
var kind := ""
var off_deck := 0
var riders := 0
var flat := {}
var in_trunk := 0
var worst_idle := 0.0
var seen := {}
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _start() -> void:
	kind = str(kinds.pop_front())
	G.new_game("sanguo")
	G.month = 5
	G.notices.clear()
	G.player.name = "测试"
	G.enlist("陈留")
	G.player.lead = 6
	G.grant_squad()
	G.leave_city()
	var p: Dictionary = W.add("army", "袁绍", "", W.player_pos(), 110, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": G.make_battle("南皮", "陈留")})
	G.fight_party(p)
	G.pending_battle["terrain"] = kind
	G.last_result = null
	G.autopilot = true
	node = load("res://scenes/Battle.tscn").instantiate()
	root.add_child(node)
	node.player.hp = 99999.0
	node.archer_los = not OS.has_environment("NOLOS")
	t = 0.0
	# 列阵处的起伏：取一圈点的高差
	var lo := 999.0
	var hi := -999.0
	for ix in range(-100, 101, 10):
		for iz in range(-100, 101, 10):
			var y: float = node.ground_y(ix * (0.28 if kind == "sea" else 1.0), iz * (0.5 if kind == "sea" else 1.0))
			lo = minf(lo, y)
			hi = maxf(hi, y)
	flat[kind] = hi - lo
	print("== ", kind, "  ", node.msg_lbl.text.split("\n")[0], "  起伏 %.1f  攻 %d 守 %d" % [hi - lo, node.units[0].size(), node.units[1].size()])
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		W = root.get_node("World")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		check(W.terrain_kind(Vector2(123.5, 35.0)) == "sea", "黄海上是水面")
		check(W.terrain_kind(Vector2(float(G.cities["陈留"].lon) if G.cities.has("陈留") else 114.3, 34.8)) != "sea", "陈留一带不是水面")
		var seen := {}
		for i in 4000:
			seen[W.terrain_kind(Vector2(75.0 + (i % 80) * 0.6, 20.0 + (i / 80) * 0.45))] = true
		check(seen.size() == 6, "大地图上六种地形都找得到：%s" % str(seen.keys()))
		_start()
		stage = 1
		return false
	if stage == 1:
		if t > 1.2 and DisplayServer.get_name() != "headless" and not node.has_meta("shot"):
			node.set_meta("shot", true)
			root.get_texture().get_image().save_png("user://terrain_%s.png" % kind)
		if kind == "sea":
			for tm in 2:
				for u in node.units[tm]:
					if u.mounted:
						riders += 1
					if not u.dead and not u.fleeing and u.visible and (absf(u.position.x) > 30.0 or absf(u.position.z) > 56.0 or u.position.y < -0.5):
						off_deck += 1
		if kind == "forest":
			for tm in 2:
				for u in node.units[tm]:
					if u.dead or not u.visible:
						continue
					for tr in node.trees:
						if Vector2(u.position.x - tr[0], u.position.z - tr[1]).length() < 0.3 * tr[2] + 0.15:
							in_trunk += 1
					# 贴着树、有敌人可打却长时间不挪窝 = 被树卡住
					var id: int = u.get_instance_id()
					var near_tree: bool = node.tree_push(u.position, 0.8, 1.0).distance_to(u.position) > 0.001
					if not seen.has(id) or u.position.distance_to(seen[id][0]) > 1.0 or not near_tree or u.fleeing or node.over or u.attack_t >= 0.0 or u.is_ranged() or not is_instance_valid(u.target) or u.target.dead or u.position.distance_to(u.target.position) < 6.0:
						seen[id] = [u.position, t]
					else:
						if t - float(seen[id][1]) > worst_idle + 3.0:
							print("    贴树不动 %.0fs 队%d (%.1f, %.1f) %s%s 目标距 %.0f" % [t - float(seen[id][1]), tm, u.position.x, u.position.z, u.weapon, " 骑" if u.mounted else "", u.position.distance_to(u.target.position)])
						worst_idle = maxf(worst_idle, t - float(seen[id][1]))
		var done: bool = (kind != "sea" and kind != "forest" and t > 2.0) or G.last_result != null or not is_instance_valid(node) or t > 400.0
		if done:
			if kind == "sea":
				check(node.naval and riders == 0, "水战：没有人骑马")
				check(off_deck == 0, "水战：没逃的人始终在甲板上")
				check(G.last_result != null, "水战打得完（%.0f 秒）胜方 %s" % [t, str(G.last_result.winner) if G.last_result != null else "-"])
			if kind == "forest":
				print("    密林放箭 %d 支，半路被树干挡下 %d 支" % [node.shots, node.shots_wasted])
				var tr: Array = node.trees[0]
				var gy: float = tr[4]
				check(node.trees.size() > 200, "密林：战场上有 %d 棵树" % node.trees.size())
				check(node.tree_hit(Vector3(tr[0] - 3.0, gy + 1.0, tr[1]), Vector3(tr[0] + 3.0, gy + 1.0, tr[1])), "箭射不穿树干")
				check(not node.tree_hit(Vector3(tr[0] - 3.0, gy + 3.6 * tr[2], tr[1] + 0.5), Vector3(tr[0] + 3.0, gy + 3.6 * tr[2], tr[1] + 0.5)), "树冠不挡箭")
				check(not node.tree_hit(Vector3(tr[0] - 3.0, gy + 1.0, tr[1] + 1.2), Vector3(tr[0] + 3.0, gy + 1.0, tr[1] + 1.2)), "从树干旁边射得过去")
				var out: Vector3 = node.tree_push(Vector3(tr[0] + 0.05, gy, tr[1]), 0.35, 1.0)
				check(Vector2(out.x - tr[0], out.z - tr[1]).length() > 0.3 * tr[2] + 0.3, "人站不进树干里")
				check(in_trunk == 0, "密林打完一场：没人穿进树干（%d 次）" % in_trunk)
				check(G.last_result != null and worst_idle < 10.0, "密林打得完（%.0f 秒），没人被树卡住（贴树不动最久 %.0f 秒）" % [t, worst_idle])
			G.pending_battle = null
			for nd in get_nodes_in_group("battle"):
				nd.set_process(false)
				nd.queue_free()
			if kinds.is_empty():
				check(flat.mountain > flat.hill and flat.hill > flat.plain and flat.plain > flat.coast * 0.99 and flat.sea == 0.0, "起伏：山地 > 丘陵 > 平地 ≥ 水滨，甲板是平的")
				print("FAILS ", fails)
				quit(fails)
				return true
			_start()
	return false
