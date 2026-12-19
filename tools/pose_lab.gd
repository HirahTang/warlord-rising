extends SceneTree
# 摆姿势看效果（开发用）： godot --path . -s tools/pose_lab.gd -- <兵器> <招式,招式…> [进度,进度…] [镜头角度]
# 例： godot --path . -s tools/pose_lab.gd -- dao slash_r,chop 0.2,0.5,0.8
# 环境变量：LOOK=文化:年代（如 rome:sanguo）　KIND=soldier/general/player/bandit　POSE_CAM=镜头位置与朝向
var t := 0.0
var stage := 0
var rows: Array = []
const H = preload("res://scripts/Humanoid.gd")

func _process(d: float) -> bool:
	t += d
	if stage == 0:
		stage = 1
		var args := OS.get_cmdline_user_args()
		var wpn: String = args[0] if args.size() > 0 else "dao"
		var moves: PackedStringArray = (args[1] if args.size() > 1 else "guard").split(",")
		var fr: PackedStringArray = (args[2] if args.size() > 2 else "0.3,0.5,0.8").split(",")
		var ang := float(args[3]) if args.size() > 3 else 0.6
		var env := WorldEnvironment.new()
		env.environment = Environment.new()
		env.environment.background_mode = Environment.BG_COLOR
		env.environment.background_color = Color("#9fb0bf")
		env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.environment.ambient_light_color = Color.WHITE
		env.environment.ambient_light_energy = 0.55
		root.add_child(env)
		var sun := DirectionalLight3D.new()
		sun.rotation_degrees = Vector3(-45, -30, 0)
		sun.shadow_enabled = true
		root.add_child(sun)
		var fl := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(40, 40)
		fl.mesh = pm
		fl.material_override = H.mat(Color("#7f8f6a"))
		root.add_child(fl)
		var n := 0
		for mi in moves.size():
			for fi in fr.size():
				var m = H.new()
				root.add_child(m)
				var kinds := ["soldier", "general", "player", "bandit"]
				m.build(Color("#3f6fb8") if mi % 2 == 0 else Color("#b83f3f"), OS.get_environment("KIND") if OS.has_environment("KIND") else (kinds[mi % 4] if args.size() > 4 else "soldier"), wpn, "关羽" if args.size() > 4 else "", args.size() > 5, Color("#6b4a2b"), OS.get_environment("LOOK") if OS.has_environment("LOOK") else "han:sanguo")
				m.position = Vector3(fi * 1.7, 0, -mi * 2.2)
				rows.append([m, moves[mi], float(fr[fi])])
				n += 1
		var cam := Camera3D.new()
		root.add_child(cam)
		var cx := (fr.size() - 1) * 0.85
		var cz := -(moves.size() - 1) * 1.1
		var dist := 2.6 + maxf(fr.size(), moves.size()) * 1.25
		cam.position = Vector3(cx + sin(ang) * dist, 1.9, cz - cos(ang) * dist)
		cam.fov = 45
		cam.look_at(Vector3(cx, 1.05, cz))
		var cs := OS.get_environment("POSE_CAM").split_floats(",")
		if cs.size() >= 6:
			cam.position = Vector3(cs[0], cs[1], cs[2])
			cam.fov = cs[6] if cs.size() > 6 else 40.0
			cam.look_at(Vector3(cs[3], cs[4], cs[5]))
		cam.make_current()
	elif stage == 1:
		for r in rows:
			var mv: String = r[1]
			if mv == "guard":
				r[0].animate(d, 0.0, "", 0.0, 0.0, false)
			elif mv == "block":
				r[0].animate(d, 0.0, "", 0.0, 0.0, true)
			elif mv == "run":
				r[0].animate(d, 4.0, "", 0.0, 0.0, false)
			else:
				r[0].animate(d, 0.0, mv, r[2], 0.4, false)
		if t > 0.8:
			root.get_texture().get_image().save_png("user://pose.png")
			quit()
			return true
	return false
