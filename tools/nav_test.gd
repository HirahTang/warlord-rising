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
		x0 = W.player_pos().x
		node._go_to(W.player_pos() + Vector2(1.2, 0.3), "", null)
		stage = 3
		t = 0.0
	elif stage == 3 and (node.dest == null or t > 20.0):
		for p in W.parties.duplicate():
			W.remove(p)
		check(node.dest == null and W.player_pos().x > x0 + 1.0, "点地面：队伍自己走过去，到了就停（东移 %.2f 度）" % (W.player_pos().x - x0))
		root.get_texture().get_image().save_png("user://nav_travel.png")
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
