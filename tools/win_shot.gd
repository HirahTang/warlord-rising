extends SceneTree
# 装备 / 市集 / 货物窗口的截图： godot --path . -s tools/win_shot.gd   （需要窗口）
var G
var t := 0.0
var stage := 0
var node = null
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		G = root.get_node("Game")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.autopilot = true
		G.new_game("sanguo")
		G.player.name = "韩当归"
		G.enlist("洛阳")
		G.player.rank = 3
		G.grant_squad()
		G.player.gold = 800
		for id in ["steel_dao", "liangyin", "iron_helm", "liangdang", "iron_greaves", "rattan_shield", "xiliang", "horn_bow", "fine_arrows", "yanyue", "fish_armor", "qinglong"]:
			G.add_item(id)
		for id in ["iron_helm", "iron_greaves"]:
			G.equip_press(id)
		G.player.goods = {"silk": 4, "grain": 6}
		G.notices.clear()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		stage = 1
		t = 0.0
	elif stage == 1 and (t > 30.0 or (t > 1.5 and root.get_node("Icons").queue.is_empty() and root.get_node("Icons").cur == "")):
		node._set_mode("bag")
		stage = 2
		t = 0.0
	elif stage == 2 and t > 1.2:
		root.get_texture().get_image().save_png("user://win_inv.png")
		node.inv_win.tab = "shop"
		node.inv_win.refresh()
		stage = 3
		t = 0.0
	elif stage == 3 and t > 0.6:
		root.get_texture().get_image().save_png("user://win_shop.png")
		node.inv_win.tab = "trade"
		node.inv_win.refresh()
		stage = 4
		t = 0.0
	elif stage == 4 and t > 0.6:
		root.get_texture().get_image().save_png("user://win_trade.png")
		# 「买满」：驮得下就买到驮满，钱不够就把钱花光
		for case in [[100000, "驮满"], [0, "花光"]]:
			if int(case[0]) > 0:
				G.player.gold = int(case[0])
			else:
				G.player.goods = {}
				G.player.gold = G.price("grain") * 3 + 1
			node.inv_win.refresh()
			var g0: int = G.player.gold
			for tl in node.inv_win.tiles:
				if tl.key == "t:grain:9999":
					tl.pressed.emit()
					break
			print("买满（%s）：驮货 %d / %d，花了 %d，还剩 %d，粮价 %d" % [case[1], G.cargo_used(), G.cargo_cap(), g0 - int(G.player.gold), int(G.player.gold), G.price("grain")])
		G.player.gold = 800
		G.player.goods = {"silk": 4, "grain": 6}
		# 拖拽的规则：行囊 → 兵器栏第 4 格；身上 → 行囊；铺子 → 行囊
		var w = node.inv_win
		w.tab = "inv"
		w.refresh()
		var slot4 = null
		var bag = null
		for tl in w.tiles:
			if tl.key == "slot:w4":
				slot4 = tl
			if tl.side == "bag" and bag == null:
				bag = tl
		var d1 := {"item": "qinglong", "side": "bag", "key": "item:qinglong"}
		print("drop bag→w4 ok=", w.can_drop(slot4, d1), " helm→w4 ok=", w.can_drop(slot4, {"item": "iron_helm", "side": "bag", "key": ""}))
		w.do_drop(slot4, d1)
		print("  w4=", G.player.eq.w4)
		w.do_drop(bag, {"item": "qinglong", "side": "slot", "key": "slot:w4"})
		print("  after unequip w4='", G.player.eq.w4, "'")
		node._set_mode("")
		node._set_mode("hire")
		stage = 5
		t = 0.0
	elif stage == 5 and t > 0.6:
		root.get_texture().get_image().save_png("user://win_hire.png")
		node._set_mode("")
		node._set_mode("face")
		stage = 6
		t = 0.0
	elif stage == 6 and t > 1.0:
		root.get_texture().get_image().save_png("user://win_face.png")
		quit()
		return true
	return false
