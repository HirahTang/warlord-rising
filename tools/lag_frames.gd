extends SceneTree
# 在窗口里沿大地图走一阵，记每帧耗时（需要窗口）： SLOT=3 SECS=40 godot --path . -s tools/lag_frames.gd
# 读 user://selftest_<SLOT>.json：先把存档拷成这个名字
var G
var W
var node = null
var stage := 0
var t := 0.0
var frames: Array = []
var emits := 0
var last_emits := 0
var last_month := 0
var last_day := 0
var last_parties := 0
var last_chunks := 0
var last_figs := 0
var big: Array = []
func _process(d: float) -> bool:
	t += d
	if stage == 0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		G = root.get_node("Game")
		W = root.get_node("World")
		root.get_node("Lang").lang = "zh"
		G.save_prefix = "user://selftest_"
		G.load_game(int(OS.get_environment("SLOT")) if OS.has_environment("SLOT") else 3)
		if G.player.get("in_city", false):
			G.leave_city()
		node = load("res://scenes/Main.tscn").instantiate()
		root.add_child(node)
		G.changed.connect(func(): emits += 1)
		stage = 1
		t = 0.0
	elif stage == 1 and t > 3.0:
		stage = 2
		t = 0.0
		last_month = G.month
	elif stage == 2:
		G.notices.clear()
		G.pending_battle = null
		W.encounter = null
		for p in W.parties.duplicate():
			if p.kind == "bandit" or (p.kind != "convoy" and p.kind != "escort" and W.hostile(p)):
				W.remove(p)
		if node.dest == null:      # 来回走：朝东走一程，再朝西
			var pp: Vector2 = W.player_pos()
			node.dest = Vector2(pp.x + (3.0 if int(t / 12.0) % 2 == 0 else -3.0), pp.y)
		var ms := d * 1000.0
		frames.append(ms)
		var day := int(G.day)
		if ms > 25.0:
			big.append("%.0fms%s%s%s%s%s%s" % [ms, " 月初" if G.month != last_month else "", " 新的一天" if day != last_day else "", " 刷新×%d" % (emits - last_emits) if emits != last_emits else "", " 队伍%+d" % (W.parties.size() - last_parties) if W.parties.size() != last_parties else "",
				" 地块%+d" % (node.map.chunks.size() - last_chunks) if node.map.chunks.size() != last_chunks else "", " 小人%+d" % (node.map.party_nodes.size() - last_figs) if node.map.party_nodes.size() != last_figs else ""])
		last_month = G.month
		last_day = day
		last_emits = emits
		last_parties = W.parties.size()
		last_chunks = node.map.chunks.size()
		last_figs = node.map.party_nodes.size()
		if t > float(OS.get_environment("SECS") if OS.has_environment("SECS") else "40"):
			frames.sort()
			var n := frames.size()
			print("帧数 %d  中位 %.1f ms  95%% %.1f  99%% %.1f  最长 %.1f" % [n, frames[n / 2], frames[n * 95 / 100], frames[n * 99 / 100], frames[-1]])
			print("超过 25ms 的帧 %d 个；刷新界面共 %d 次" % [big.size(), emits])
			for b in big:
				print("   ", b)
			quit(0)
			return true
	return false
