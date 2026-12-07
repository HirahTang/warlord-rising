extends SceneTree
# 数一个兵身上各部件的面数： godot --headless --path . -s tools/tri_probe.gd
func _process(_d: float) -> bool:
	var H = load("res://scripts/Humanoid.gd")
	for cfg in [["soldier", "dao", false], ["soldier", "bow", false], ["soldier", "spear", true], ["general", "dao", true]]:
		var h = H.new()
		root.add_child(h)
		h.build(Color.RED, cfg[0], cfg[1], "", cfg[2])
		var rows := {}
		var tot := 0
		var n := 0
		for mi in h.find_children("*", "MeshInstance3D", true, false):
			if mi.mesh == null:
				continue
			n += 1
			var t := 0
			var lods := ""
			for s in mi.mesh.get_surface_count():
				var sd: Dictionary = RenderingServer.mesh_get_surface(mi.mesh.get_rid(), s)
				var ic: int = sd.get("index_count", 0)
				t += (ic if ic > 0 else int(sd.get("vertex_count", 0))) / 3
				for l in sd.get("lods", []):
					lods += " %.3f:%d" % [l.edge_length, l.index_data.size() / (2 if sd.vertex_count <= 65536 else 4) / 3]
			tot += t
			var key := "%s/%s 影%d 距%.0f" % [mi.get_parent().name, mi.name, mi.cast_shadow, mi.visibility_range_end]
			if t >= 150:
				print("    %6d  %s  lods%s" % [t, key, lods])
		print(cfg, " 部件 ", n, " 总面 ", tot, " 节点 ", h.find_children("*", "", true, false).size())
		h.queue_free()
	quit()
	return true
