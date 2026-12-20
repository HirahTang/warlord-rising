extends Node3D
# 远景人群：离镜头远的普通步兵不再各带一副骨架去摆动作，改成按「装束 × 姿势」预先烘好的静态网格成批画。
# 每种装束烘七个姿势（站、跑四帧、举兵器、落兵器），烘的时候真造一个人摆好姿势，把蒙皮算进顶点里；
# 远处的兵每帧只报一个位置和朝向。近了（FAR_OUT 以内）换回真人，照常做动作。
# 将领、你、骑兵、正攀梯的、倒下的不走这条路。

const H := preload("res://scripts/Humanoid.gd")
const FAR_IN := 38.0       # 比这远：换成远景
const FAR_OUT := 33.0      # 比这近：换回真人（留一段，免得在边上来回换）
const POSES := 7           # 0 站 1-4 跑 5 举 6 落
const BODY_LOD := 2        # 身体用第几级的简模
var far_in := FAR_IN      # 实际用的远近：人特别多的仗收得更近（Battle 里设）
var far_out := FAR_OUT
const SCAN := 8            # 每个兵隔几帧重新看一次远近

static var _cache := {}      # 装束 → [各姿势的网格]
static var _body: Array = []      # 身体各面组的蒙皮数据（只算一次）
static var _mat: StandardMaterial3D
static var _head: ArrayMesh

var battle
var enabled := true
var sets := {}            # 装束 → {"mm": [MultiMesh], "n": [各姿势已排的个数]}
var jobs: Array = []      # 等着烘的装束
var asked := {}
var dummy = null
var job_key := ""
var job_pose := 0
var job_meshes: Array = []
var tick_i := 0
var far_n := 0


static func key_of(u, look: String) -> String:
	return "%s|%s|%s|%s" % [u.team_color.to_html(false), u.kind, u.weapon, look]


func _ok(u) -> bool:
	return not u.dead and u.visible and not u.is_player and not u.is_general and not u.mounted and u.link_t < 0.0 and u.jump_y <= 0.0 \
		and (u.kind == "soldier" or u.kind == "bandit")


# 每个物理帧调一次
func tick() -> void:
	tick_i += 1
	_bake_step()
	for k in sets:
		var nn: Array = sets[k].n
		for i in POSES:
			nn[i] = 0
	var cp: Vector3 = battle.cam_pos
	var in2 := far_in * far_in
	var out2 := far_out * far_out
	var clock: float = battle.clock
	var frame := Engine.get_physics_frames()
	var dt := 1.0 / Engine.physics_ticks_per_second
	far_n = 0
	for tm in 2:
		for u in battle.units[tm]:
			if (tick_i + u.lod_id) % SCAN == 0 or (u.far and u.dead):
				var want: bool = enabled and _ok(u)
				if want:
					var d2: float = u.position.distance_squared_to(cp)
					want = d2 > (out2 if u.far else in2)
				if want and not u.far:
					var k: String = u.far_key
					if k == "":
						k = key_of(u, str(battle.looks[u.team]))
						u.far_key = k
					if not sets.has(k):
						want = false
						if not asked.has(k):
							asked[k] = true
							jobs.append([k, u.team_color, u.kind, u.weapon, str(battle.looks[u.team])])
				if want != u.far:
					u.far = want
					u.model.visible = not want
			if not u.far:
				continue
			var st: Dictionary = sets[u.far_key]
			var pi := 0
			if u.attack_t >= 0.0:
				pi = 5 if u.attack_t < u.windup else 6
			elif u.velocity.length_squared() > 0.5:
				pi = 1 + int(clock * 4.6 + u.lod_id * 0.37) % 4
			var mm: MultiMesh = st.mm[pi]
			var i: int = st.n[pi]
			if i >= mm.instance_count:
				continue
			st.n[pi] = i + 1
			far_n += 1
			# 隔帧才算的兵：两次之间按速度往前推，不然远处的队伍一顿一顿
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, u.rotation.y), u.position + u.velocity * (mini(frame - u.sim_at, 4) * dt)))
	for k in sets:
		var st2: Dictionary = sets[k]
		for i in POSES:
			st2.mm[i].visible_instance_count = st2.n[i]


# 战斗结束、清场时：都换回真人
func release() -> void:
	enabled = false
	for tm in 2:
		for u in battle.units[tm]:
			if u.far:
				u.far = false
				u.model.visible = true


# ───────────── 烘姿势 ─────────────

# 一帧只做一步：造人，或烘一个姿势——摊开了不卡
func _bake_step() -> void:
	if dummy == null:
		if jobs.is_empty():
			return
		var j: Array = jobs.pop_front()
		job_key = j[0]
		if _cache.has(job_key):
			_make_set(job_key, _cache[job_key])
			return
		dummy = H.new()
		add_child(dummy)
		dummy.visible = false
		dummy.build(j[1], j[2], j[3], "", false, Color("#6b4a2b"), j[4])
		job_pose = 0
		job_meshes = []
		return
	_pose(dummy, job_pose)
	job_meshes.append(_capture(dummy))
	job_pose += 1
	if job_pose >= POSES:
		_cache[job_key] = job_meshes
		_make_set(job_key, job_meshes)
		dummy.queue_free()
		dummy = null


func _make_set(key: String, meshes: Array) -> void:
	if _mat == null:
		_mat = StandardMaterial3D.new()
		_mat.vertex_color_use_as_albedo = true
		_mat.vertex_color_is_srgb = true
		_mat.roughness = 0.8
	var mms: Array = []
	for i in POSES:
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[i]
		mm.instance_count = 640
		mm.visible_instance_count = 0
		mm.custom_aabb = AABB(Vector3(-400, -30, -400), Vector3(800, 120, 800))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = mm
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		mms.append(mm)
	sets[key] = {"mm": mms, "n": [0, 0, 0, 0, 0, 0, 0]}


# 把人摆成第 i 个姿势
func _pose(m, i: int) -> void:
	var table: Dictionary = H.ANIMS[m.wclass]
	var move := ""
	for c in ["shoot", "thrust", "slash_r"]:
		if table.has(c):
			move = c
			break
	if move == "":
		move = str(table.keys()[0])
	if i == 0:
		m.animate(0.6, 0.0, "", 0.0, 0.0, false)
		m.animate(0.3, 0.0, "", 0.0, 0.0, false)
	elif i <= 4:
		m.animate(0.5, 3.7, "", 0.0, 0.0, false)
		m.ap.seek((i - 1) / 4.0 * m.ap.current_animation_length, true)
		m.animate(0.0, 3.7, "", 0.0, 0.0, false)
	else:
		if i == 5:
			m.animate(0.6, 0.0, "", 0.0, 0.0, false)
		var hf := 0.45
		m.animate(0.0, 0.0, move, hf * 0.75 if i == 5 else hf + (1.0 - hf) * 0.22, hf, false)


static func _rel(n: Node3D, root: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != root and c != null:
		t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


# 身体网格的蒙皮数据：只留简模用得到的顶点，去掉头（头另有模型）
static func _body_data(mi: MeshInstance3D) -> Array:
	if not _body.is_empty():
		return _body
	var mesh: ArrayMesh = mi.mesh
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var cs: PackedColorArray = arr[Mesh.ARRAY_COLOR]
		var bs: PackedInt32Array = arr[Mesh.ARRAY_BONES]
		var ws: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
		var per := bs.size() / vs.size()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX]
		var d: Dictionary = RenderingServer.mesh_get_surface(mesh.get_rid(), si)
		var lods: Array = d.get("lods", [])
		if not lods.is_empty():
			var raw: PackedByteArray = lods[mini(BODY_LOD, lods.size() - 1)].index_data
			idx = PackedInt32Array()
			if vs.size() <= 65535:
				for k in raw.size() / 2:
					idx.append(raw.decode_u16(k * 2))
			else:
				for k in raw.size() / 4:
					idx.append(raw.decode_u32(k * 4))
		var remap := {}
		var out := {"v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "b": PackedInt32Array(), "w": PackedFloat32Array(), "i": PackedInt32Array(), "per": per}
		for t in idx.size() / 3:
			var a := idx[t * 3]
			var b := idx[t * 3 + 1]
			var c := idx[t * 3 + 2]
			if cs[a].a < 0.5 or cs[b].a < 0.5 or cs[c].a < 0.5:
				continue
			for vi in [a, b, c]:
				if not remap.has(vi):
					remap[vi] = out.v.size()
					out.v.append(vs[vi])
					out.n.append(ns[vi])
					out.c.append(cs[vi])
					for q in per:
						out.b.append(bs[vi * per + q])
						out.w.append(ws[vi * per + q])
				out.i.append(remap[vi])
		_body.append(out)
	return _body


static func _lin(c: Color, k: float) -> Color:
	var l := c.srgb_to_linear()
	return Color(l.r * k, l.g * k, l.b * k).linear_to_srgb()


# 把摆好姿势的人拍成一个静态网格
func _capture(m) -> ArrayMesh:
	var V := PackedVector3Array()
	var N := PackedVector3Array()
	var C := PackedColorArray()
	var I := PackedInt32Array()
	var skel: Skeleton3D = m.skel
	var sx: Transform3D = _rel(skel, m)
	# 身体：蒙皮算进顶点
	var skin: Skin = m.body_mi.skin
	var mats: Array = []
	for bi in skin.get_bind_count():
		var bone := skin.get_bind_bone(bi)
		if bone < 0:
			bone = skel.find_bone(skin.get_bind_name(bi))
		mats.append(sx * skel.get_bone_global_pose(maxi(bone, 0)) * skin.get_bind_pose(bi))
	var bm: ShaderMaterial = m.body_mi.material_override
	var c_skin: Color = bm.get_shader_parameter("skin")
	var c_tunic: Color = bm.get_shader_parameter("tunic")
	var c_pants: Color = bm.get_shader_parameter("pants")
	var c_boots: Color = bm.get_shader_parameter("boots")
	for part in _body_data(m.body_mi):
		var base := V.size()
		var per: int = part.per
		var pv: PackedVector3Array = part.v
		var pn: PackedVector3Array = part.n
		var pc: PackedColorArray = part.c
		var pb: PackedInt32Array = part.b
		var pw: PackedFloat32Array = part.w
		for vi in pv.size():
			var p := Vector3.ZERO
			var n := Vector3.ZERO
			for q in per:
				var w := pw[vi * per + q]
				if w > 0.0:
					var t: Transform3D = mats[pb[vi * per + q]]
					p += (t * pv[vi]) * w
					n += (t.basis * pn[vi]) * w
			V.append(p)
			N.append(n.normalized())
			var k := pc[vi]
			var rest := clampf(1.0 - k.r - k.g - k.b, 0.0, 1.0)
			C.append(Color(c_skin.r * k.r + c_tunic.r * k.g + c_pants.r * k.b + c_boots.r * rest, c_skin.g * k.r + c_tunic.g * k.g + c_pants.g * k.b + c_boots.g * rest,
				c_skin.b * k.r + c_tunic.b * k.g + c_pants.b * k.b + c_boots.b * rest))
		for x in part.i:
			I.append(base + x)
	# 头：一个肤色的球（脸的细模远处看不出）
	if _head == null:
		var sm := SphereMesh.new()
		sm.radius = 0.125
		sm.height = 0.27
		sm.radial_segments = 8
		sm.rings = 4
		_head = ArrayMesh.new()
		_head.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sm.get_mesh_arrays())
	_add(V, N, C, I, _head, _chain(m.head, m, sx) * Transform3D(Basis.IDENTITY, Vector3(0, 0.03, 0.0)), c_skin, null)
	# 身上的甲、兵器、盾：照各自骨头的位置搬过来（近处才画的小零件不要）
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		if mi == m.body_mi or mi == m.face_mi or not mi.visible or mi.mesh == null:
			continue
		if mi.visibility_range_end > 0.0 and mi.visibility_range_end < FAR_OUT:
			continue
		if not skel.is_ancestor_of(mi):
			continue
		_add(V, N, C, I, mi.mesh, _chain(mi, m, sx), Color.WHITE, mi)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V
	arr[Mesh.ARRAY_NORMAL] = N
	arr[Mesh.ARRAY_COLOR] = C
	arr[Mesh.ARRAY_INDEX] = I
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return out


# 挂在骨头上的节点相对于人的位置：骨头的姿势直接向骨架要（挂件节点自己的位置要等引擎下一帧才更新）
func _chain(n: Node3D, m, sx: Transform3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var c: Node = n
	while c != null and c != m:
		if c is BoneAttachment3D:
			var bi: int = m.skel.find_bone((c as BoneAttachment3D).bone_name)
			return sx * m.skel.get_bone_global_pose(bi) * t
		t = (c as Node3D).transform * t
		c = c.get_parent()
	return t


func _add(V: PackedVector3Array, N: PackedVector3Array, C: PackedColorArray, I: PackedInt32Array, mesh: Mesh, xf: Transform3D, tint: Color, mi) -> void:
	var nb := Transform3D(xf.basis.orthonormalized(), Vector3.ZERO)
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		if vs.is_empty():
			continue
		var col := tint
		if mi != null:
			var mt: Material = mi.material_override
			if mt == null:
				mt = mi.get_surface_override_material(si)
			if mt == null:
				mt = mesh.surface_get_material(si)
			if mt is StandardMaterial3D:
				col = (mt as StandardMaterial3D).albedo_color
		var base := V.size()
		V.append_array(xf * vs)
		N.append_array(nb * (arr[Mesh.ARRAY_NORMAL] as PackedVector3Array))
		var cs = arr[Mesh.ARRAY_COLOR]
		if cs != null and (cs as PackedColorArray).size() == vs.size():
			for c in (cs as PackedColorArray):
				C.append(_lin(col, c.r))
		else:
			for k in vs.size():
				C.append(col)
		var idx = arr[Mesh.ARRAY_INDEX]
		if idx != null and (idx as PackedInt32Array).size() > 0:
			for x in (idx as PackedInt32Array):
				I.append(base + x)
		else:
			for k in vs.size():
				I.append(base + k)
