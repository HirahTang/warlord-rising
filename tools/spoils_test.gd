extends SceneTree
# 战利品、俘虏、伤兵： godot --path . -s tools/spoils_test.gd   （需要窗口；截图存 user://win_spoils.png）
var G
var W
var t := 0.0
var total := 0.0
var stage := 0
var node = null
var fails := 0
func check(ok: bool, what: String) -> void:
	print("  ok   " if ok else "  FAIL ", what)
	if not ok:
		fails += 1
func _process(d: float) -> bool:
	t += d
	total += d
	if total > 120.0:
		print("  FAIL 超时")
		quit(1)
		return true
	if stage == 0:
		G = root.get_node("Game")
		W = root.get_node("World")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.begin_at("陈留")
		G.player.lead = 12
		G.grant_squad()
		G.leave_city()
		G.notices.clear()
		var n0: int = G.squad_size()
		# 劫一支商队：打赢，名册上倒下 10 人
		var p: Dictionary = W.add("caravan", "陶谦", "商队", W.player_pos(), 20, {"home": "下邳", "to": "陈留", "cargo": 300, "vet": 1.0})
		G.fight_party(p)
		var res: Array = []
		for i in n0:
			res.append({"i": i, "alive": i >= 10, "kills": 1 if i >= 10 else 0})
		G.finish_battle({"winner": 1, "att_left": 4, "def_left": n0 - 10, "kills": 3, "gen_kills": 0, "hp_pct": 0.8, "player_down": false, "loot": [], "squad": res, "gens_down": []})
		var sp: Dictionary = G.spoils()
		check(G.has_spoils() and not sp.goods.is_empty(), "劫了商队，战利品里有货：%s" % str(sp.goods))
		check(not sp.items.is_empty() and not sp.pris.is_empty(), "也有兵器甲仗 %d 件、俘虏 %d 批" % [sp.items.size(), sp.pris.size()])
		var hurt: int = G.wounded_size()
		check(hurt > 0 and hurt < 10 and G.squad_size() == n0 - (10 - hurt), "倒下的 10 人里 %d 人只是负伤，仍在名册上" % hurt)
		check(G.fit_size() == G.squad_size() - hurt, "负伤的不算在能上阵的人里")
		G.advance(12.0)
		check(G.wounded_size() == 0, "养了十二天，伤都好了")
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and (t > 40.0 or (t > 2.0 and root.get_node("Icons").queue.is_empty() and root.get_node("Icons").cur == "")):
		node._pump()
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.5:
		check(node.mode == "spoils" and node.inv_win != null and node.inv_win.tab == "spoils", "回到地图就弹出战利品窗口")
		root.get_texture().get_image().save_png("user://win_spoils.png")
		var sp: Dictionary = G.spoils()
		var items0: int = G.player.items.size()
		var first: String = str(sp.items[0])
		G.spoils_take_item(first)
		check(G.player.items.size() == items0 + 1 or not sp.items.has(first), "收下一件战利品")
		var gk: String = str(sp.goods.keys()[0])
		var had: int = int(G.player.get("goods", {}).get(gk, 0))
		var took: int = G.spoils_take_goods(gk, 99999)
		check(took > 0 and int(G.player.goods.get(gk, 0)) == had + took, "收下货物 %s × %d" % [gk, took])
		var pk: String = str(sp.pris.keys()[0])
		var pn: int = G.spoils_take_pris(pk, 99999)
		check(pn > 0 and G.prisoners_n() == pn, "收押俘虏 %d 名" % pn)
		node._set_mode("")
		check(not G.has_spoils(), "离开战场后，没带走的不再留着")
		G.enter_city("陈留")
		var gold0: int = int(G.player.gold)
		var msg: String = G.act_ransom(pk)
		check(int(G.player.gold) == gold0 + G.ransom_of(pk) * pn and G.prisoners_n() == 0, "进城换赎金：" + msg)
		G.prisoners()["spear:1"] = 6
		var s0: int = G.squad_size()
		var m2: String = G.act_enlist_pris("spear:1")
		check(G.prisoners_n() == 0 and G.squad_size() >= s0, "劝降：" + m2)
		# 擒住的敌将：收押后在俘虏页里看得到，可劝降、索赎
		G.player["spoils"] = {"title": "测试", "items": [], "goods": {}, "pris": {}, "gens": ["颜良", "文丑"], "foe_n": 10, "foe_lost": 5, "dead": 0, "hurt": 0}
		var mk: String = G.spoils_gen("颜良", true)
		G.spoils_gen("文丑", true)
		check(G.captives().has("颜良") and G.captives().has("文丑") and mk.contains("俘虏"), "收押敌将：押在自己军中，俘虏页里看得到")
		G.player.erase("spoils")
		var gd0: int = int(G.player.gold)
		var rm: String = G.act_cap_ransom("文丑")
		check(int(G.player.gold) > gd0 and not G.captives().has("文丑") and G.gens["文丑"].f == "袁绍", "索赎：" + rm)
		G.player.cha = 200
		var cm: String = G.act_cap_recruit("颜良")
		for _k in 30:      # 劝降最多八成把握：没成就当过了一个月再谈
			if not G.captives().has("颜良"):
				break
			G.gens["颜良"].erase("tried")
			cm = G.act_cap_recruit("颜良")
		check(not G.comp("颜良").is_empty() and not G.captives().has("颜良") and G.comps_fit().has("颜良"), "劝降：颜良成了同伴")
		check(G.act_dismiss_comp("颜良") != "" and not G.is_free_agent("颜良") and not G.is_captive("颜良") and str(G.gens["颜良"].f) != "", "辞退后他另投一家，不会在野")
		G.player.cha = 10
		G.spoils()
		G.gens["颜良"].f = "袁绍"
		G.player["spoils"] = {"title": "测试", "items": [], "goods": {}, "pris": {}, "gens": ["颜良"], "foe_n": 10, "foe_lost": 5, "dead": 0, "hurt": 0}
		G.spoils_gen("颜良", true)
		G.player.erase("spoils")
		var hp0: int = 40
		G.player.hp = hp0
		G.act_rest()
		check(int(G.player.hp) >= hp0 + 30 and int(G.player.hp) <= hp0 + 42, "歇一晚：一天，体力 %d → %d" % [hp0, int(G.player.hp)])
		node._set_mode("bag")
		node.inv_win.tab = "pris"
		G.prisoners()["dao:2"] = 4
		G.prisoners()["bandit:0"] = 7
		node.inv_win.refresh()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.8:
		root.get_texture().get_image().save_png("user://win_pris.png")
		print("失败项：", fails)
		quit(fails)
		return true
	return false
