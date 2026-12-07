extends SceneTree
# 点击行军、城镇菜单、人物页： godot --path . -s tools/nav_test.gd   （需要窗口）
var G
var W
var t := 0.0
var total := 0.0
var stage := 0
var node = null
var fails := 0
var x0 := 0.0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(d: float) -> bool:
	t += d
	total += d
	if total > 150.0:
		print("  FAIL 超时")
		quit(1)
		return true
	if stage == 0:
		G = root.get_node("Game")
		W = root.get_node("World")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist("陈留")
		G.notices.clear()
		for p in W.parties.duplicate():      # 清场，免得路上撞见人
			W.remove(p)
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 1.0:
		check(node.list_win != null and not node.side_panel.visible and node.actions.get_child_count() > 6, "进城是居中的城镇菜单（%d 项），右侧面板收起" % node.actions.get_child_count())
		root.get_texture().get_image().save_png("user://nav_city.png")
		node._back()
		stage = 2
		t = 0.0
	elif stage == 2 and t > 0.5:
		check(not G.player.in_city and node.bar.visible and node.list_win == null, "出城后只剩地图和底栏")
		# 行军速度：人数、兵种、技能、地形、主将
		var v0: float = W.player_speed(false)
		var keep: Array = G.player.squad.duplicate(true)
		G.player.lead = 30
		G.grant_squad(200)
		var v_big: float = W.player_speed(false)
		check(v_big < v0 * 0.85, "人多走得慢（%s → %s）" % [W.speed_text(v0), W.speed_text(v_big)])
		for e in G.player.squad:
			e.k = "cav"
		var v_cav: float = W.player_speed(false)
		check(v_cav > v_big * 1.2, "全是骑兵走得快（%s）" % W.speed_text(v_cav))
		G.player.squad = keep
		G.player.lead = 10
		G.player.wit = 50
		G.player.sp = 5
		for i in 5:
			G.act_skill("path")
		check(absf(W.player_speed(false) / v0 - 1.15) < 0.01, "行军技能 5 级：快一成五")
		G.player.skills.erase("path")
		check(W.terrain_mult(Vector2(104.0, 31.5)) <= 1.0 and W.terrain_mult(Vector2(125.0, 30.0)) == 0.75, "水路慢两成半，山地林地也慢")
		var pa: Dictionary = W.add("patrol", "袁绍", "颜良", W.player_pos() + Vector2(1.5, 1.0), 30, {"home": "南皮", "gens": ["颜良"], "vet": 1.0})
		var pb: Dictionary = W.add("army", "袁绍", "", W.player_pos() + Vector2(1.5, 1.0), 400, {"home": "南皮", "gens": ["颜良"], "vet": 1.0, "b": {"to": "陈留"}})
		check(W.party_speed(pa, false) > W.party_speed(pb, false) * 1.3, "别家的队伍也一样：三十人的巡队 %s，四百人的大军 %s" % [W.speed_text(W.party_speed(pa, false)), W.speed_text(W.party_speed(pb, false))])
		W.remove(pa)
		W.remove(pb)
		for p0 in W.parties.duplicate():      # 路上别撞见随机生成的山贼、巡队，否则走到一半被拦下
			W.remove(p0)
		W._spawn_t = 99999.0
		x0 = W.player_pos().x
		node._go_to(W.player_pos() + Vector2(1.2, 0.3), "", null)
		stage = 3
		t = 0.0
	elif stage == 3 and (node.dest == null or t > 20.0):
		for p in W.parties.duplicate():
			W.remove(p)
		check(node.dest == null and W.player_pos().x > x0 + 1.0, "点地面：队伍自己走过去，到了就停（东移 %.2f 度）" % (W.player_pos().x - x0))
		W.add("patrol", "陶谦", "臧霸", W.player_pos() + Vector2(0.6, 0.3), 30, {"home": "彭城", "gens": ["臧霸"], "vet": 1.0})
		stage = 31
		t = 0.0
	elif stage == 31 and t > 1.0:
		check(node.map.me.label.text.contains("速"), "地图上各队都标着速度（你：%s）" % node.map.me.label.text)
		root.get_texture().get_image().save_png("user://nav_travel.png")
		for p in W.parties.duplicate():
			W.remove(p)
		node._on_city("陈留")
		check(node.dest_kind == "city", "点一座城：朝它走")
		stage = 4
		t = 0.0
	elif stage == 4 and (G.player.in_city or t > 25.0):
		check(G.player.in_city and G.player.city == "陈留", "走到城下自动进城")
		G.gain_xp(400)
		check(G.plv() >= 3 and int(G.player.ap) >= 2 and int(G.player.sp) >= 4, "得经验升到 %d 级，有属性点、技能点" % G.plv())
		G.notices.clear()
		var hp_cap0: int = G.skill_cap("iron")
		check(G.act_skill("iron") == "" and G.sk("iron") == 1, "加一级铁骨（上限 %d）" % hp_cap0)
		var l0: int = G.squad_cap()
		check(G.act_attr("lead") == "" and G.squad_cap() == l0 + 10, "统率 +1：多带十人")
		node._open_page("char")
		stage = 5
		t = 0.0
	elif stage == 5 and t > 1.0:
		check(node.inv_win != null and node.inv_win.tab == "char", "C：人物页")
		root.get_texture().get_image().save_png("user://nav_char.png")
		node.inv_win.tab = "squad"
		node.inv_win.refresh()
		stage = 6
		t = 0.0
	elif stage == 6 and t > 0.6:
		root.get_texture().get_image().save_png("user://nav_party.png")
		var n0: int = G.squad_size()
		G.act_dismiss_troop(str(G.player.squad[0].k), G.level_of(int(G.player.squad[0].xp)))
		check(G.squad_size() == n0 - 1, "部曲页：遣散一名")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
