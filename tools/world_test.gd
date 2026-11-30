extends SceneTree
# 大地图快测： godot --headless --path . -s tools/world_test.gd
var done := false

func _process(_d: float) -> bool:
	if done:
		return true
	done = true
	var G = root.get_node("Game")
	var W = root.get_node("World")
	G.save_prefix = "user://selftest_"
	G.new_game("sanguo")
	G.enlist("陈留")
	G.notices.clear()
	G.leave_city()
	print("pos ", W.player_pos(), " men ", G.party_men(), " speed ", W.player_speed())
	var enc := 0
	var fights := 0
	for i in 4000:
		W.move_player(Vector2(1 if (i / 400) % 2 == 0 else -1, 0.3 if (i / 200) % 2 == 0 else -0.3), 0.02)
		G.advance(0.02)
		if W.encounter != null:
			enc += 1
			var p = W.encounter
			G.fight_party(p)
			var b = G.pending_battle
			var r = G.auto_resolve(b)
			r.winner = 1 if enc % 2 == 1 else 0
			r.kills = 2
			r.hp_pct = 0.7
			r.def_left = G.party_men()
			G.finish_battle(r)
			fights += 1
			if G.player.in_city:
				G.leave_city()
		if G.pending_battle != null:
			var b2 = G.pending_battle
			print("  pending ", b2.type, " ", b2.att_f, "->", b2.to, " side ", b2.player_side)
			G.finish_battle(G.auto_resolve(b2))
	var kinds := {}
	for p in W.parties:
		kinds[p.kind] = int(kinds.get(p.kind, 0)) + 1
	print(G.date_text(), " parties ", kinds, " encounters ", enc, " merit ", G.player.merit, " rank ", G.rank_name(), " gold ", G.player.gold)
	for n in G.notices.slice(0, 6):
		print("  > ", str(n).replace("\n", " / "))
	# 点兵、攻城
	G.notices.clear()
	G.player.rank = 5
	G.enter_city("陈留") if G.can_enter("陈留") else null
	G.player.city = "陈留"; G.player.in_city = true; G.player.f = G.cities["陈留"].f
	G.cities["陈留"].troops = 60000
	G.leave_city()
	var tgt := ""
	for n in G.adj["陈留"]:
		if G.cities[n].f != G.player.f:
			tgt = n
	print("siege ", tgt, ": '", G.act_siege(tgt), "'")
	var guard := 0
	while G.pending_battle != null and guard < 5:
		guard += 1
		var r2 = G.auto_resolve(G.pending_battle)
		r2.winner = 0
		r2.kills = 1; r2.hp_pct = 0.9
		G.finish_battle(r2)
	print("  after siege: ", tgt, " f=", G.cities[tgt].f, " player city ", G.player.city, " in_city ", G.player.in_city, " gov ", G.player.gov, " army ", G.player.army)
	# 存读
	G.autopilot = false
	G.slot = 1
	G.save_game()
	var np: int = W.parties.size()
	G.new_game()
	print("load ", G.load_game(1), " parties ", W.parties.size(), "/", np, " day ", G.day, " pos ", W.player_pos())
	G.delete_slot(1)
	# 30 年推演的耗时
	G.autopilot = true
	G.new_game("sanguo")
	var t0 := Time.get_ticks_msec()
	for i in 360:
		G.end_month()
		if G.pending_battle != null:
			G.finish_battle(G.auto_resolve(G.pending_battle))
	var armies := 0
	for p in W.parties:
		if p.kind == "army":
			armies += 1
	print("30y sim ", Time.get_ticks_msec() - t0, " ms, factions ", G.factions.size(), " armies en route ", armies, " ", G.date_text())
	quit()
	return true
