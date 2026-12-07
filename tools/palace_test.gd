extends SceneTree
# 宫城之战的兵力接着外城算： godot --headless --path . -s tools/palace_test.gd
var G
var stage := 0
var node = null
var fails := 0
var cases := [[400, 0, true], [400, 5, false], [400, 300, false], [6, 300, false]]      # 外城余部：攻、守、守将是否全倒
var ci := 0
var peak := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _start() -> void:
	G.new_game("sanguo")
	G.player.name = "测试"
	G.enlist("陈留")
	G.player.rank = 3
	G.player.lead = 60
	G.grant_squad(40)
	var b: Dictionary = G.make_battle("陈留", "濮阳")
	b.player_side = 0
	G.pending_battle = b
	G.last_result = null
	var cs: Array = cases[ci]
	var hp := {}
	for g in G.city_gens("濮阳"):
		hp[g] = 0.0 if cs[2] else 0.6
	G.finish_battle({"winner": 0, "att_left": cs[0], "def_left": cs[1], "kills": 2, "gen_kills": 0, "hp_pct": 0.8, "player_down": false, "gen_hp": hp})
func _process(_d: float) -> bool:
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		stage = 1
	if stage == 1:
		if ci >= cases.size():
			print("FAILS ", fails)
			quit(fails)
			return true
		_start()
		var cs: Array = cases[ci]
		var pb = G.pending_battle
		if cs[1] == 0 and cs[2]:
			check(pb != null and pb.type == "palace" and int(pb.def_troops) == 0 and not pb.def_gens.is_empty(), "守军杀光、守将在外城全倒：宫城里只剩守将 %d 人" % (pb.def_gens.size() if pb != null else -1))
		check(pb != null and pb.type == "palace", "外城余 攻 %d / 守 %d：转入宫城" % [cs[0], cs[1]])
		check(int(pb.def_troops) == mini(cs[1], 10 + int(G.cities["濮阳"].size) * 2) and int(pb.att_troops) == clampi(cs[0], 1, 80), "宫城兵力 攻 %d / 守 %d" % [int(pb.att_troops), int(pb.def_troops)])
		node = load("res://scenes/Battle.tscn").instantiate()
		root.add_child(node)
		node.player.hp = 99999.0
		peak = 0
		print("       开场：攻 %d 人在殿内、%d 人候补；守 %d 人在殿内、%d 人候补（含将领）" % [node.units[0].size(), node.pool[0], node.units[1].size(), node.pool[1]])
		for u in node.units[1]:
			if u.is_general and cs[2]:
				check(absf(u.hp / u.max_hp - 0.15) < 0.01, "%s 在外城倒下，宫城里带 %d%% 血上阵" % [u.gname, int(round(u.hp / u.max_hp * 100.0))])
		check(node.soldiers_alive(0) <= 40 and node.soldiers_alive(1) <= mini(cs[1], 40), "殿内一次至多 40 名士兵")
		stage = 2
		return false
	if G.last_result != null or not is_instance_valid(node) or node.clock > 240.0:
		var cs2: Array = cases[ci]
		var r = G.last_result
		check(r != null, "宫城之战打得完")
		if r != null:
			print("       结果：%s，攻余 %d 守余 %d" % ["攻方胜" if int(r.winner) == 0 else "守方胜", int(r.att_left), int(r.def_left)])
			if cs2[0] >= 400 and cs2[1] <= 5:
				check(int(r.winner) == 0, "兵力悬殊时攻方拿下宫城")
		check(peak <= 40, "全程殿内攻方士兵不超过 40（最多 %d）" % peak)
		if is_instance_valid(node):
			node.queue_free()
		node = null
		ci += 1
		stage = 1
		return false
	peak = maxi(peak, node.soldiers_alive(0))
	return false
