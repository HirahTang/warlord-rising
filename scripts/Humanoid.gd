extends Node3D
# 人物模型：带骨骼的人体（Quaternius Universal Animation Library，CC0）+ 挂在骨头上的盔甲兵器。
# 下半身与躯干用动捕动作（站、走、跑、冲刺、翻滚、倒地）；持兵器的双臂按关键姿势做反向运动学，
# 所以每种兵器、每个方向的劈砍刺挡都能单独设计。模型朝向 -Z，兵器沿 weapon_node 的 -Z 伸出。

const SCENE := preload("res://assets/mannequin/mannequin.gltf")
const HEAD := preload("res://assets/head/head.gltf")      # MakeHuman 的头，CC0；有五官，脸型可调
const HORSE := preload("res://assets/horse/horse.fbx")      # Quaternius Farm Animals，CC0
const HS := 0.3            # 马模型的缩放
const RIDE_Y := 0.84         # 骑手骨架抬高多少正好坐在鞍上
const RIG_X := Transform3D(Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, -1)), Vector3.ZERO)      # 骨架朝 +Z，转过来朝 -Z

static var _meshes := {}
static var _mats := {}
static var _body_mats := {}
static var _shader: Shader
static var _face_mat: ShaderMaterial
static var _horse_mesh: ArrayMesh

# 关键姿势：[右腕位置, 兵器指向, 腰扭转(正=向左转), 前倾]。位置与指向都在“胸口坐标”里：
# 原点在上胸，x 向右、y 向上、z 向前（米）。右肩大约在 (0.19, 0.13, 0)，臂长 0.55。
const GUARD := {
	"1h": [Vector3(0.27, -0.12, 0.26), Vector3(-0.12, 0.72, 0.68), 0.0, 0.03],
	"2h": [Vector3(0.24, -0.3, 0.02), Vector3(-0.3, 0.3, 0.9), -0.35, 0.05],
	"bow": [Vector3(0.24, -0.25, 0.12), Vector3(0.0, 0.2, 1.0), 0.0, 0.0],
}
const BLOCK := {
	"1h": [Vector3(0.22, 0.18, 0.38), Vector3(-0.92, 0.38, 0.1), 0.1, 0.0],
	"2h": [Vector3(0.3, 0.12, 0.3), Vector3(-0.9, 0.42, 0.12), 0.0, 0.0],
	"bow": [Vector3(0.22, 0.1, 0.3), Vector3(-0.8, 0.5, 0.2), 0.0, 0.0],
}
# 每招三个关键姿势：[蓄势, 着力, 收势]
const ANIMS := {
	"1h": {
		"slash_r": [[Vector3(0.44, 0.24, -0.06), Vector3(0.72, 0.5, -0.48), -0.55, 0.0], [Vector3(0.26, 0.06, 0.5), Vector3(0.15, 0.02, 1.0), 0.1, 0.1], [Vector3(-0.14, -0.06, 0.4), Vector3(-0.9, -0.12, 0.42), 0.6, 0.12]],
		"slash_l": [[Vector3(-0.12, 0.26, 0.2), Vector3(-0.8, 0.5, -0.32), 0.55, 0.0], [Vector3(0.2, 0.08, 0.5), Vector3(-0.1, 0.03, 1.0), -0.05, 0.1], [Vector3(0.5, -0.04, 0.22), Vector3(0.92, -0.08, 0.38), -0.55, 0.12]],
		"chop": [[Vector3(0.2, 0.5, -0.04), Vector3(0.08, 0.55, -0.83), -0.1, -0.15], [Vector3(0.2, 0.3, 0.46), Vector3(0.0, 0.45, 0.9), 0.0, 0.12], [Vector3(0.18, -0.22, 0.42), Vector3(0.0, -0.5, 0.86), 0.05, 0.32]],
		"upper": [[Vector3(0.32, -0.36, -0.06), Vector3(0.2, -0.8, -0.56), -0.3, 0.22], [Vector3(0.26, -0.06, 0.46), Vector3(0.0, -0.2, 0.98), 0.0, 0.05], [Vector3(0.14, 0.46, 0.3), Vector3(-0.12, 0.9, 0.42), 0.3, -0.12]],
		"thrust": [[Vector3(0.3, 0.02, -0.14), Vector3(0.0, 0.05, 1.0), -0.45, 0.0], [Vector3(0.24, 0.04, 0.3), Vector3(0.0, 0.02, 1.0), 0.0, 0.12], [Vector3(0.16, 0.05, 0.54), Vector3(0.0, 0.0, 1.0), 0.35, 0.28]],
		"dash": [[Vector3(0.3, 0.02, -0.14), Vector3(0.0, 0.05, 1.0), -0.45, 0.1], [Vector3(0.24, 0.04, 0.3), Vector3(0.0, 0.02, 1.0), 0.0, 0.25], [Vector3(0.14, 0.05, 0.54), Vector3(0.0, 0.0, 1.0), 0.35, 0.4]],
		"sweep": [[Vector3(0.46, 0.16, -0.1), Vector3(0.85, 0.2, -0.5), -0.8, 0.05], [Vector3(0.26, 0.02, 0.5), Vector3(0.1, 0.0, 1.0), 0.1, 0.15], [Vector3(-0.16, -0.04, 0.38), Vector3(-0.92, -0.05, 0.38), 0.8, 0.18]],
		"spin": [[Vector3(0.46, 0.1, 0.0), Vector3(0.95, 0.15, 0.2), -0.4, 0.0], [Vector3(0.48, 0.08, 0.1), Vector3(0.95, 0.05, 0.3), -0.3, 0.05], [Vector3(0.46, 0.06, 0.12), Vector3(0.93, 0.0, 0.36), -0.2, 0.05]],
	},
	"2h": {
		"slash_r": [[Vector3(0.4, 0.1, -0.12), Vector3(0.5, 0.6, -0.1), -0.7, 0.0], [Vector3(0.24, -0.12, 0.2), Vector3(0.0, 0.1, 1.0), 0.0, 0.12], [Vector3(-0.02, -0.26, 0.16), Vector3(-0.75, -0.2, 0.62), 0.55, 0.18]],
		"slash_l": [[Vector3(0.08, 0.16, 0.05), Vector3(-0.72, 0.62, 0.1), 0.6, 0.0], [Vector3(0.22, -0.1, 0.22), Vector3(-0.1, 0.1, 1.0), 0.0, 0.12], [Vector3(0.4, -0.24, 0.08), Vector3(0.72, -0.2, 0.66), -0.6, 0.18]],
		"chop": [[Vector3(0.26, 0.22, -0.1), Vector3(-0.1, 0.92, -0.2), -0.25, -0.12], [Vector3(0.24, 0.0, 0.16), Vector3(-0.12, 0.5, 0.86), -0.1, 0.12], [Vector3(0.22, -0.34, 0.14), Vector3(-0.12, -0.3, 0.94), 0.0, 0.34]],
		"upper": [[Vector3(0.32, -0.3, -0.14), Vector3(-0.1, -0.7, 0.7), -0.4, 0.25], [Vector3(0.26, -0.2, 0.1), Vector3(-0.1, -0.1, 1.0), -0.1, 0.1], [Vector3(0.2, 0.06, 0.2), Vector3(-0.15, 0.75, 0.64), 0.2, -0.1]],
		"thrust": [[Vector3(0.3, -0.2, -0.24), Vector3(-0.14, 0.06, 1.0), -0.6, 0.0], [Vector3(0.24, -0.14, 0.1), Vector3(-0.1, 0.03, 1.0), -0.2, 0.14], [Vector3(0.16, -0.08, 0.42), Vector3(-0.06, 0.0, 1.0), 0.25, 0.3]],
		"dash": [[Vector3(0.3, -0.2, -0.24), Vector3(-0.14, 0.06, 1.0), -0.6, 0.1], [Vector3(0.24, -0.14, 0.1), Vector3(-0.1, 0.03, 1.0), -0.2, 0.25], [Vector3(0.14, -0.08, 0.44), Vector3(-0.06, 0.0, 1.0), 0.25, 0.42]],
		"sweep": [[Vector3(0.42, -0.02, -0.18), Vector3(0.7, 0.25, 0.2), -0.95, 0.05], [Vector3(0.24, -0.16, 0.2), Vector3(0.0, 0.02, 1.0), 0.0, 0.16], [Vector3(-0.04, -0.26, 0.14), Vector3(-0.85, -0.08, 0.5), 0.9, 0.2]],
		"spin": [[Vector3(0.4, -0.06, -0.1), Vector3(0.8, 0.1, 0.55), -0.5, 0.0], [Vector3(0.4, -0.1, 0.0), Vector3(0.82, 0.02, 0.56), -0.4, 0.06], [Vector3(0.4, -0.12, 0.02), Vector3(0.8, 0.0, 0.6), -0.3, 0.06]],
	},
	"bow": {      # 弓：位置按身体正前方算（不跟腰转）。搭箭 → 半开 → 满弓
		"shoot": [[Vector3(-0.04, 0.1, 0.4), Vector3(0.0, 0.0, 1.0), -0.75, 0.0], [Vector3(0.03, 0.11, 0.2), Vector3(0.0, 0.0, 1.0), -0.75, 0.0], [Vector3(0.1, 0.12, -0.02), Vector3(0.0, 0.0, 1.0), -0.75, 0.0]],
		"power_shot": [[Vector3(-0.04, 0.1, 0.4), Vector3(0.0, 0.0, 1.0), -0.8, 0.0], [Vector3(0.03, 0.11, 0.2), Vector3(0.0, 0.0, 1.0), -0.8, -0.04], [Vector3(0.12, 0.12, -0.06), Vector3(0.0, 0.0, 1.0), -0.8, -0.08]],
	},
}

var rig: Node3D
var skel: Skeleton3D
var ap: AnimationPlayer
var body_mi: MeshInstance3D
var hips: Node3D
var chest: Node3D
var head: Node3D
var weapon_node: Node3D
var off_node: Node3D
var shield_node: Node3D
var back_node: Node3D
var color := Color.WHITE
var kind := "soldier"
var weapon := "dao"
var wclass := "1h"
var has_shield := false
var shield_kind := "round"
var look := {}
var two_handed := false
var phase := 0.0
var flinch := 0.0
var hit_side := 0.0        # 这一下从哪边来：+1 右 / -1 左（身子往另一边拧）
var hit_front := 1.0       # +1 迎面挨的（后仰），-1 背后挨的（前扑）
var react_t := 0.0         # 正在放受击的动捕（胸口 / 头上挨了一记重的）
var recoil := 0.0          # 兵器被挡住弹回来
var death_hold := 0.0      # 被近身击杀：先中招僵一下，再倒
var flash_v := 0.0
var cur: Array = []
var cur_clip := ""
var dead := false
var roll_t := 0.0
var mounted := false
var horse: Node3D
var horse_ap: AnimationPlayer
var horse_skel: Skeleton3D
var horse_body := -1
var horse_rest_y := 0.0
var horse_clip := ""
var saddle: Node3D
# 骨头序号
var b_sp2 := -1
var b_sp3 := -1
var b_neck := -1
var b_ua := [-1, -1]      # 0 右 1 左
var b_fa := [-1, -1]
var b_hd := [-1, -1]
var b_th := [-1, -1]
var b_sh := [-1, -1]
var len_ua := 0.28
var len_fa := 0.27
var rest_ua := [Basis(), Basis()]
var rest_fa := [Basis(), Basis()]
var fingers: Array = []
var sh_block := 0.0
var gear := {}            # 玩家：按身上的装备覆盖默认装束
var shield_ok := true     # 玩家：手里有没有盾
var face: Array = []      # 脸型参数；空着就按姓名（或随机）生成
var face_key := ""        # 生成长相的种子（亲兵用名册上的姓名）
var face_mi: MeshInstance3D
var cape_mi: MeshInstance3D
var guard_m: Material = null      # 顿项（盔后的护颈）用的材质：札甲兵和身甲一色
var unarmed := false      # 空手（城里的百姓、逛街时的你）：双臂也交给动捕


# ───────────── 网格与材质缓存 ─────────────

# Blender 里做的甲胄网格（tools/blender/make_armor.py 生成，原创）：札甲身、裙甲、披膊、铁胄
static var _armor := {}

static func armor(id: String) -> Mesh:
	if _armor.is_empty():
		var sc: Node = (load("res://assets/armor/armor.glb") as PackedScene).instantiate()
		for mi in sc.find_children("*", "MeshInstance3D", true, false):
			_armor[str(mi.name)] = mi.mesh
		sc.free()
	return _armor[id]


static func box(sz: Vector3) -> Mesh:
	var k := "b%s" % sz
	if not _meshes.has(k):
		var m := BoxMesh.new()
		m.size = sz
		_meshes[k] = m
	return _meshes[k]


static func cyl(r_top: float, r_bot: float, h: float, seg := 14) -> Mesh:
	var k := "c%f_%f_%f_%d" % [r_top, r_bot, h, seg]
	if not _meshes.has(k):
		var m := CylinderMesh.new()
		m.top_radius = r_top
		m.bottom_radius = r_bot
		m.height = h
		m.radial_segments = seg
		m.rings = 1
		_meshes[k] = m
	return _meshes[k]


static func ball(r: float) -> Mesh:
	var k := "s%f" % r
	if not _meshes.has(k):
		var m := SphereMesh.new()
		m.radius = r
		m.height = r * 2
		# 球越小分得越粗：钉、扣、珠子这类看不出棱角，省下的面数很可观（一个兵身上有六七个球）
		m.radial_segments = 8 if r < 0.04 else (12 if r < 0.1 else (18 if r < 0.25 else 24))
		m.rings = m.radial_segments / 2
		_meshes[k] = m
	return _meshes[k]


static func capsule(r: float, h: float) -> Mesh:
	var k := "p%f_%f" % [r, h]
	if not _meshes.has(k):
		var m := CapsuleMesh.new()
		m.radius = r
		m.height = h
		m.radial_segments = 14
		m.rings = 6
		_meshes[k] = m
	return _meshes[k]


static func mat(c: Color, metallic := 0.0) -> StandardMaterial3D:
	var k := "%s_%f" % [c.to_html(), metallic]
	if not _mats.has(k):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.metallic = metallic
		m.roughness = 0.4 if metallic > 0.0 else 0.9
		m.vertex_color_use_as_albedo = true      # 甲片的明暗烘在顶点色里；没有顶点色的零件按白色算
		_mats[k] = m
	return _mats[k]


func part(parent: Node3D, mesh: Mesh, m: Material, pos: Vector3, rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.position = pos
	mi.rotation = rot
	mi.scale = scl
	# 小零件：不投影；离镜头远了就不画（看不出来，省下大半绘制调用）
	var ext := (mesh.get_aabb().size * scl.abs()).length()
	if ext < 0.3:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 32.0
		mi.visibility_range_end_margin = 3.0
	elif ext < 0.6:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 70.0
		mi.visibility_range_end_margin = 5.0
	mi.set_meta("p", true)      # part() 造的零件，可以并进合并网格
	parent.add_child(mi)
	return mi


func joint(parent: Node3D, pos: Vector3) -> Node3D:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	return n


# ───────────── 搭建 ─────────────

# 各地各代的装束。cul 文化区，era 年代。
static func look_for(cul: String, era: String) -> Dictionary:
	var d := {"skin": "#e2b88e", "shin": "iron", "arm": "iron", "skirt": "plates", "chest": "mirror", "sh": "ball",
		"metal": "#3a3c44", "helm": "han", "helm_g": "han_g", "shield": "round", "wrap": false, "feather": false}
	var late := era == "suitang" or era == "wudai"
	match cul:
		"han", "korea":
			if era == "zhanguo":      # 皮甲、发髻、青铜胄
				d.merge({"shin": "leather", "arm": "leather", "chest": "leather", "sh": "none", "metal": "#9a7a44", "helm": "bun", "helm_g": "pheasant"}, true)
			elif era == "suitang":    # 明光铠
				d.merge({"chest": "mirror2", "sh": "big"}, true)
			elif era == "wudai":      # 范阳笠、凤翅盔
				d.merge({"chest": "mirror2", "sh": "big", "helm": "li", "helm_g": "wing"}, true)
			elif era == "sanguo":     # 汉末：札甲
				d["chest"] = "lamellar"
			d["feather"] = cul == "korea"
		"wa":
			if era == "zhanguo" or era == "sanguo":      # 弥生：贯头衣、美豆良、木盾
				d.merge({"shin": "skin", "arm": "skin", "chest": "none", "sh": "none", "skirt": "dhoti", "helm": "mizura", "helm_g": "bronze_g", "shield": "long", "metal": "#9a7a44"}, true)
			elif era == "suitang":                        # 古坟：短甲
				d.merge({"chest": "cuirass", "sh": "none", "shield": "long", "helm_g": "bronze_g"}, true)
			else:                                         # 平安：大铠、星兜
				d.merge({"chest": "leather", "sh": "sode", "helm": "kabuto", "helm_g": "kabuto_g", "shield": "none", "shin": "leather"}, true)
		"steppe":      # 皮袍、毡帽
			d.merge({"skin": "#d8a878", "shin": "leather", "arm": "leather", "chest": "leather", "sh": "none", "helm": "fur", "helm_g": "fur_g", "skirt": "long"}, true)
		"xiyu":        # 尖顶毡帽、长袍
			d.merge({"skin": "#dcae84", "shin": "cloth", "arm": "cloth", "chest": "scale", "sh": "none", "helm": "felt", "helm_g": "cone_g", "skirt": "long"}, true)
		"tibet":       # 长身札甲
			d.merge({"skin": "#c99a6e", "chest": "scale", "helm": "fur", "helm_g": "cone_g", "skirt": "long", "shin": "leather"}, true)
		"india":       # 缠头、白裙、赤足
			d.merge({"skin": "#a9774c", "shin": "skin", "arm": "skin", "chest": "none", "sh": "none", "helm": "turban", "helm_g": "turban_g", "skirt": "dhoti"}, true)
		"sea":         # 纱笼、长木盾、金冠
			d.merge({"skin": "#a87a50", "shin": "skin", "arm": "skin", "chest": "none", "sh": "none", "helm": "band", "helm_g": "crown", "skirt": "sarong", "shield": "long"}, true)
		"persia":
			d.merge({"skin": "#d2a274", "shin": "cloth", "arm": "iron", "chest": "scale", "sh": "none", "helm": "cone", "helm_g": "cone_g", "skirt": "long", "shield": "oval"}, true)
			if era == "zhanguo":
				d.merge({"helm": "bashlyk", "chest": "leather", "arm": "cloth"}, true)
			elif era == "suitang":
				d["helm_g"] = "korymbos"
			elif era == "wudai":
				d["wrap"] = true
		"arab":        # 缠头、长袍
			d.merge({"skin": "#c99766", "shin": "cloth", "arm": "cloth", "chest": "none", "sh": "none", "helm": "turban", "helm_g": "cone_g", "skirt": "robe", "wrap": true}, true)
		"rome":
			if era == "zhanguo":      # 希腊化：青铜盔、胸甲、大圆盾
				d.merge({"skin": "#dfb48c", "metal": "#b08a4a", "shin": "bronze", "arm": "skin", "chest": "cuirass", "sh": "none", "helm": "corinth", "helm_g": "crest_t", "skirt": "kilt", "shield": "big"}, true)
			elif era == "sanguo":     # 罗马军团：环片甲、方盾
				d.merge({"skin": "#dfb48c", "metal": "#8a8e96", "shin": "skin", "arm": "skin", "chest": "bands", "sh": "bands", "helm": "gallic", "helm_g": "crest_t", "skirt": "kilt", "shield": "rect"}, true)
			else:                     # 拜占庭：尖盔、札甲、长盾
				d.merge({"skin": "#dfb48c", "metal": "#8a8e96", "shin": "leather", "arm": "cloth", "chest": "scale", "sh": "none", "helm": "cone", "helm_g": "cone_g", "skirt": "long", "shield": "oval"}, true)
		"north":
			if late:      # 法兰克、维京：锁子甲、护鼻盔、圆盾
				d.merge({"skin": "#e6c0a0", "hair": "#8a5a2a", "metal": "#8a8e96", "shin": "leather", "arm": "cloth", "chest": "scale", "sh": "none", "helm": "nasal", "helm_g": "cone_g", "skirt": "long"}, true)
			else:         # 凯尔特、日耳曼：披发、格子裤、长木盾
				d.merge({"skin": "#e6c0a0", "hair": "#a8742a", "metal": "#9a7a44", "shin": "cloth", "arm": "skin", "chest": "none", "sh": "none", "helm": "wild", "helm_g": "bronze_g", "skirt": "sarong", "shield": "oval"}, true)
	if late and cul == "india":
		d["helm_g"] = "turban_g"
	return d


static func _body_mat(skin: Color, tunic: Color, pants: Color, boots: Color) -> ShaderMaterial:
	var k := "%s%s%s%s" % [skin.to_html(false), tunic.to_html(false), pants.to_html(false), boots.to_html(false)]
	if not _body_mats.has(k):
		if _shader == null:
			_shader = Shader.new()
			_shader.code = """shader_type spatial;
uniform vec3 skin : source_color;
uniform vec3 tunic : source_color;
uniform vec3 pants : source_color;
uniform vec3 boots : source_color;
instance uniform float flash = 0.0;
void fragment() {
	if (COLOR.a < 0.5) {
		discard;      // 头部不画：换成有五官的头
	}
	vec3 m = COLOR.rgb;
	float rest = clamp(1.0 - m.r - m.g - m.b, 0.0, 1.0);
	ALBEDO = skin * m.r + tunic * m.g + pants * m.b + boots * rest;
	ROUGHNESS = mix(0.9, 0.65, m.r);
	EMISSION = vec3(flash * 1.6);
}"""
		var m := ShaderMaterial.new()
		m.shader = _shader
		m.set_shader_parameter("skin", skin)
		m.set_shader_parameter("tunic", tunic)
		m.set_shader_parameter("pants", pants)
		m.set_shader_parameter("boots", boots)
		_body_mats[k] = m
	return _body_mats[k]


# 脸的材质：顶点色分出嘴唇、眉、须、发；肤色、发色、胡须浓淡按人各异
static func face_material() -> ShaderMaterial:
	if _face_mat == null:
		var sh := Shader.new()
		sh.code = """shader_type spatial;
instance uniform vec3 skin : source_color = vec3(0.88, 0.72, 0.56);
instance uniform vec3 hairc : source_color = vec3(0.1, 0.09, 0.09);
instance uniform float beard = 0.0;
instance uniform float fflash = 0.0;
void fragment() {
	vec3 c = skin;
	c = mix(c, skin * vec3(0.86, 0.55, 0.5), COLOR.r * 0.8);
	c = mix(c, hairc, clamp(COLOR.g * 1.3, 0.0, 1.0) * 0.92);
	c = mix(c, hairc, COLOR.b * beard);
	c = mix(c, hairc, COLOR.a);
	ALBEDO = c;
	ROUGHNESS = mix(0.62, 0.85, max(COLOR.a, COLOR.g));
	SSS_STRENGTH = 0.25 * (1.0 - COLOR.a);
	EMISSION = vec3(fflash * 1.6);
}"""
		_face_mat = ShaderMaterial.new()
		_face_mat.shader = sh
	return _face_mat


# 按种子生成一张脸（十八个脸型参数，各在 -1…1）
static func random_face(seed_v: int) -> Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed_v
	var out: Array = []
	for i in 18:
		out.append(clampf(r.randfn(0.0, 0.36), -0.85, 0.85))
	out[3] = clampf(float(out[3]) + 0.15, -0.6, 0.9)      # 行伍中人，偏沧桑些
	return out


func set_face(vals: Array) -> void:
	if face_mi == null:
		return
	for i in mini(vals.size(), face_mi.get_blend_shape_count() / 2):
		var v := clampf(float(vals[i]) + (0.35 if i == 12 else 0.0), -1.0, 1.0)      # 眼睛整体略放大些，免得眯成缝
		face_mi.set_blend_shape_value(i * 2, maxf(0.0, -v))
		face_mi.set_blend_shape_value(i * 2 + 1, maxf(0.0, v))


# 挂在某根骨头上的一个参考系：骨架站直时，它在模型空间里位于 at、坐标轴与模型一致
func _frame(bone: String, at: Vector3, scl := Vector3.ONE) -> Node3D:
	var ba := BoneAttachment3D.new()
	skel.add_child(ba)
	ba.bone_name = bone
	var n := Node3D.new()
	ba.add_child(n)
	var g: Transform3D = RIG_X * skel.get_bone_global_rest(skel.find_bone(bone))
	n.transform = g.affine_inverse() * Transform3D(Basis.from_scale(scl), at)
	return n


func _attach(bone: String, xf: Transform3D) -> Node3D:
	var ba := BoneAttachment3D.new()
	skel.add_child(ba)
	ba.bone_name = bone
	var n := Node3D.new()
	ba.add_child(n)
	n.transform = xf
	return n


func _setup_body(skin_c: Color, tunic: Color, pants: Color, boots: Color) -> void:
	rig = SCENE.instantiate()
	add_child(rig)
	rig.transform = RIG_X
	skel = rig.find_child("Skeleton3D", true, false)
	ap = rig.find_child("AnimationPlayer", true, false)
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	body_mi = skel.find_children("*", "MeshInstance3D", true, false)[0]
	body_mi.material_override = _body_mat(skin_c, tunic, pants, boots)
	body_mi.set_instance_shader_parameter("flash", 0.0)
	# 手指不走动捕：从所有动作里去掉手指的轨道（动作资源各实例共用，只需做一次），握拳的姿势定一次就不再变
	var probe := ap.get_animation("Idle")
	var has_finger := false
	for ti in probe.get_track_count():
		var tp := str(probe.track_get_path(ti))
		if tp.contains("f_") or tp.contains("thumb"):
			has_finger = true
			break
	if has_finger:
		for an in ap.get_animation_list():
			var a := ap.get_animation(an)
			for ti in range(a.get_track_count() - 1, -1, -1):
				var tp2 := str(a.track_get_path(ti))
				if tp2.contains("f_") or tp2.contains("thumb"):
					a.remove_track(ti)
	for bi in skel.get_bone_count():
		var bn := skel.get_bone_name(bi)
		if bn.contains("f_"):
			skel.set_bone_pose_rotation(bi, skel.get_bone_rest(bi).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, 1.25 if bn.contains(".01") else 1.4))
		elif bn.contains("thumb.02") or bn.contains("thumb.03"):
			skel.set_bone_pose_rotation(bi, skel.get_bone_rest(bi).basis.get_rotation_quaternion() * Quaternion(Vector3.RIGHT, 0.5))
	b_sp2 = skel.find_bone("DEF-spine.002")
	b_sp3 = skel.find_bone("DEF-spine.003")
	b_neck = skel.find_bone("DEF-neck")
	for i in 2:
		var sfx := ".R" if i == 0 else ".L"
		b_ua[i] = skel.find_bone("DEF-upper_arm" + sfx)
		b_fa[i] = skel.find_bone("DEF-forearm" + sfx)
		b_hd[i] = skel.find_bone("DEF-hand" + sfx)
		b_th[i] = skel.find_bone("DEF-thigh" + sfx)
		b_sh[i] = skel.find_bone("DEF-shin" + sfx)
		rest_ua[i] = skel.get_bone_global_rest(b_ua[i]).basis.orthonormalized()
		rest_fa[i] = skel.get_bone_global_rest(b_fa[i]).basis.orthonormalized()
	len_ua = skel.get_bone_global_rest(b_ua[0]).origin.distance_to(skel.get_bone_global_rest(b_fa[0]).origin)
	len_fa = skel.get_bone_global_rest(b_fa[0]).origin.distance_to(skel.get_bone_global_rest(b_hd[0]).origin)
	hips = _frame("DEF-hips", Vector3(0, 0.93, 0), Vector3(0.8, 1.0, 0.82))
	chest = _frame("DEF-spine.003", Vector3(0, 0.99, 0.01), Vector3(0.84, 0.94, 0.88))
	head = _frame("DEF-head", Vector3(0, 1.735, -0.025), Vector3(0.8, 0.82, 0.92))
	back_node = joint(chest, Vector3(0, 0.3, 0.14))
	var fr := _frame("DEF-head", Vector3(0, 1.734, -0.03))
	var fh: Node3D = HEAD.instantiate()
	fr.add_child(fh)
	fh.rotation.y = PI      # 头的模型朝 +Z，人物朝 -Z
	face_mi = fh.find_children("*", "MeshInstance3D", true, false)[0]
	face_mi.set_surface_override_material(0, face_material())
	face_mi.set_instance_shader_parameter("skin", skin_c)
	weapon_node = _attach("DEF-hand.R", Transform3D(Basis(Vector3.UP, PI), Vector3(-0.035, 0.085, 0.0)))
	off_node = _attach("DEF-hand.L", Transform3D(Basis.IDENTITY, Vector3(0.035, 0.085, 0.0)))
	shield_node = _attach("DEF-forearm.L", Transform3D(Basis(Vector3(1, 0, 0), Vector3(0, 0, 1), Vector3(0, -1, 0)), Vector3(-0.07, 0.14, 0.0)))


func build(p_color: Color, p_kind: String, p_weapon: String, gname := "", p_mounted := false, horse_col := Color("#6b4a2b"), p_look := "") -> void:
	color = p_color
	kind = p_kind
	mounted = p_mounted
	_building = true
	var lk := p_look.split(":")
	look = look_for(lk[0], lk[1]) if lk.size() >= 2 else look_for("han", "sanguo")
	var elite := kind == "general" or kind == "player"
	var plain: bool = not gear.is_empty()
	if plain:
		look.merge(gear, true)
	if elite and not plain:      # 将领总是披甲的
		if look.chest == "none":
			look["chest"] = "scale"
		if look.sh == "none":
			look["sh"] = "ball"
		if look.shin == "skin":
			look["shin"] = "leather"
	shield_kind = str(look.shield)
	var skin_c := Color(str(look.skin))
	var beard := 0.0
	if kind == "general":
		beard = [0.0, 0.1, 0.14, 0.0][absi(hash(gname)) % 4]
	if gname == "关羽":
		skin_c = Color("#b8553c")
		beard = 0.34
	elif gname == "张飞":
		skin_c = Color("#9a6a48")
		beard = 0.16
	var skin := mat(skin_c)
	var hair := mat(Color(str(look.get("hair", "#1c1a1a"))))
	var iron := mat(Color(str(look.metal)), 0.7)
	var steel := mat(Color("#cfd3da"), 0.85)
	var gold := mat(Color("#d9b04a"), 0.85)
	var leather := mat(Color("#4a3322"))
	var white := mat(Color("#ece4d2"))
	var cloth := mat(color.darkened(0.5))
	var limb := mat(color.darkened(0.12))
	var plate := mat(color.lightened(0.25), 0.3) if kind != "bandit" else mat(Color("#6a5a48"))
	var trim := gold if elite else iron
	if gear.has("tint"):      # 这件甲自己的成色
		plate = mat(Color(str(gear.tint)), 0.55)
	var sk := str(look.skirt)
	if look.chest == "lamellar" and kind != "bandit":      # 札甲：漆色甲片，不反光
		if not gear.has("tint"):
			plate = mat(color.lightened(0.12))
		guard_m = plate
	# 身上四块颜色：皮肤、上衣、裤、靴
	var by_c := {"iron": Color(str(look.metal)), "bronze": Color(str(look.metal)), "leather": Color("#4a3322"), "skin": skin_c, "cloth": color.darkened(0.5)}
	var tunic_c := color.darkened(0.1)
	var pants_c := color.darkened(0.55)
	var boots_c: Color = by_c[str(look.shin)]
	var civ := kind == "civilian"
	if civ:      # 百姓：布衣，颜色各异
		tunic_c = color
		pants_c = color.darkened(0.45)
		boots_c = Color("#4a3322")
	elif kind == "bandit":
		tunic_c = Color("#6f5a42").lerp(color, 0.25)
		pants_c = Color("#3a3028")
		boots_c = Color("#4a3322")
	else:
		if sk == "robe" or sk == "dhoti":
			pants_c = Color("#ece4d2")
		elif (sk == "kilt" or sk == "sarong") and look.shin == "skin":
			pants_c = skin_c
		if look.chest == "none" and look.arm == "skin" and not elite:
			tunic_c = skin_c      # 赤膊
		elif look.chest == "lamellar":
			tunic_c = color.darkened(0.38)      # 甲下的战袍压暗，衬出甲片
	_setup_body(skin_c, tunic_c, pants_c, boots_c)

	# 腰带与下裳：裙甲 / 长袍 / 短裙 / 纱笼
	part(hips, box(Vector3(0.46, 0.08, 0.29)), leather, Vector3(0, 0.06, 0))
	if civ:      # 长衫下摆
		part(hips, box(Vector3(0.44, 0.42, 0.28)), mat(color.darkened(0.08)), Vector3(0, -0.18, 0))
	elif kind == "bandit":
		part(hips, box(Vector3(0.44, 0.2, 0.27)), cloth, Vector3(0, -0.07, 0))
	else:
		var ln: float = {"plates": 0.3, "long": 0.44, "robe": 0.56, "kilt": 0.26, "dhoti": 0.3, "sarong": 0.36}[sk]
		var fm: Material = plate
		var bm: Material = cloth
		var fw := 0.2
		if sk == "robe" or sk == "dhoti" or sk == "kilt":
			fm = white
			bm = white
			fw = 0.42
		elif sk == "sarong":
			fm = cloth
			fw = 0.42
		elif sk == "long":
			bm = plate
			fw = 0.3
		if sk == "plates" or sk == "long":      # 裙甲：前后左右四片甲片缀成的下裳
			part(hips, armor("skirt"), plate, Vector3(0, 0.03, 0), Vector3.ZERO, Vector3(1, ln, 1))
		else:
			part(hips, box(Vector3(fw, ln, 0.03)), fm, Vector3(0, 0.02 - ln / 2, -0.15), Vector3(-0.12, 0, 0))
			part(hips, box(Vector3(fw + 0.02, ln - 0.02, 0.03)), bm, Vector3(0, 0.02 - ln / 2, 0.15), Vector3(0.12, 0, 0))
			part(hips, box(Vector3(0.03, ln - 0.02, 0.2)), fm, Vector3(-0.24, 0.02 - ln / 2, 0), Vector3(0, 0, -0.14))
			part(hips, box(Vector3(0.03, ln - 0.02, 0.2)), fm, Vector3(0.24, 0.02 - ln / 2, 0), Vector3(0, 0, 0.14))
		if sk == "kilt":      # 皮条裙上压一道本色
			part(hips, box(Vector3(0.44, 0.07, 0.3)), limb, Vector3(0, -0.03, 0))

	if civ:
		pass
	elif kind == "bandit":
		part(chest, box(Vector3(0.09, 0.6, 0.02)), leather, Vector3(0, 0.28, -0.136), Vector3(0, 0, 0.62))                 # 斜挎皮带
	else:
		var scale_m := mat(Color(str(look.metal)).lightened(0.25), 0.6)
		var shell := Vector3(0.25, 0.28, 0.205)      # 裹住上身的弧形甲壳
		match str(look.chest):
			"mirror":
				part(chest, ball(1.0), plate, Vector3(0, 0.31, 0.0), Vector3.ZERO, shell)
				for y in [0.16, 0.24]:
					part(chest, cyl(1.0, 1.0, 0.012, 14), mat(color.lightened(0.05), 0.3), Vector3(0, y, 0), Vector3.ZERO, Vector3(0.232, 1, 0.172))
				part(chest, cyl(0.075, 0.075, 0.03, 12), steel, Vector3(0, 0.36, -0.165), Vector3(PI / 2, 0, 0))   # 护心镜
			"mirror2":
				part(chest, ball(1.0), plate, Vector3(0, 0.31, 0.0), Vector3.ZERO, shell)
				for sx in [-1.0, 1.0]:
					part(chest, cyl(0.065, 0.065, 0.03, 12), steel, Vector3(sx * 0.09, 0.38, -0.155), Vector3(PI / 2, sx * 0.25, 0))
				part(chest, cyl(1.0, 1.0, 0.05, 14), trim, Vector3(0, 0.12, 0), Vector3.ZERO, Vector3(0.225, 1, 0.165))
			"leather":
				part(chest, ball(1.0), mat(color.lerp(Color("#5a3a22"), 0.55)), Vector3(0, 0.31, 0.0), Vector3.ZERO, shell)
				for y in [0.2, 0.32, 0.44]:
					part(chest, cyl(1.0, 1.0, 0.012, 14), leather, Vector3(0, y, 0), Vector3.ZERO, Vector3(0.235 - absf(y - 0.31) * 0.2, 1, 0.175 - absf(y - 0.31) * 0.15))
			"lamellar":      # 札甲：一排排甲片压着缀成，漆成本军的颜色
				part(chest, armor("cuirass"), plate, Vector3.ZERO)
				part(chest, armor("cuirass_trim"), gold if elite else leather, Vector3.ZERO)
			"scale":         # 铁札甲：本色
				part(chest, armor("cuirass"), scale_m, Vector3.ZERO)
				part(chest, armor("cuirass_trim"), trim, Vector3.ZERO)
			"bands":
				for y in [0.15, 0.26, 0.37, 0.47]:
					part(chest, cyl(1.0, 1.0, 0.095, 14), steel, Vector3(0, y, 0), Vector3.ZERO, Vector3(0.24 - absf(y - 0.3) * 0.15, 1, 0.18 - absf(y - 0.3) * 0.12))
			"cuirass":
				part(chest, ball(1.0), iron, Vector3(0, 0.31, 0.0), Vector3.ZERO, shell)
				for sx in [-1.0, 1.0]:
					part(chest, ball(0.075), iron, Vector3(sx * 0.095, 0.39, -0.15), Vector3.ZERO, Vector3(1, 0.85, 0.4))
			_:      # 不披甲：斜挎一条布带
				part(chest, box(Vector3(0.09, 0.6, 0.02)), white, Vector3(0, 0.28, -0.15), Vector3(0, 0, 0.62))
		match str(look.sh):
			"ball":      # 披膊
				var pm: Material = trim if (elite or look.chest != "lamellar") else plate
				part(chest, armor("pauldron_r"), pm, Vector3.ZERO)
				part(chest, armor("pauldron_l"), pm, Vector3.ZERO)
			"big":
				for sx in [-1.0, 1.0]:
					part(chest, ball(0.13), trim, Vector3(sx * 0.29, 0.5, 0), Vector3.ZERO, Vector3(1.05, 0.62, 1.15))
					part(chest, box(Vector3(0.05, 0.16, 0.2)), plate, Vector3(sx * 0.34, 0.38, 0))
			"sode":
				for sx in [-1.0, 1.0]:
					part(chest, box(Vector3(0.05, 0.3, 0.26)), plate, Vector3(sx * 0.33, 0.38, 0))
					for y in [0.3, 0.4]:
						part(chest, box(Vector3(0.055, 0.02, 0.265)), trim, Vector3(sx * 0.33, y, 0))
			"bands":
				for sx in [-1.0, 1.0]:
					for k in 2:
						part(chest, box(Vector3(0.17, 0.035, 0.3)), steel, Vector3(sx * 0.27, 0.53 - k * 0.05, 0), Vector3(0, 0, -sx * 0.25))
	# 臂鞲、胫甲：铁的才做出甲片来（皮的、布的只是颜色）。只给将领和你做——每件要多挂一根骨头上的节点，几百个兵都挂帧率掉一半
	if elite:
		if look.arm == "iron":
			for i in 2:
				part(_attach("DEF-forearm" + (".R" if i == 0 else ".L"), Transform3D.IDENTITY), armor("bracer"), iron, Vector3.ZERO)
		if look.shin == "iron":
			for i in 2:
				part(_attach("DEF-shin" + (".R" if i == 0 else ".L"), Transform3D.IDENTITY), armor("greave"), iron, Vector3.ZERO)
	if elite:
		var cape_c := Color("#b01818") if kind == "player" else color.darkened(0.35)
		cape_mi = part(back_node, box(Vector3(0.54, 0.95, 0.03)), mat(cape_c), Vector3(0, -0.22, 0.04), Vector3(-0.12, 0, 0))

	# 长相：各人一张脸；胡须浓淡、发色随人
	var fkey := face_key if face_key != "" else gname
	var bw := 0.0
	var fr2 := RandomNumberGenerator.new()
	fr2.seed = hash(fkey) if fkey != "" else randi()
	if kind == "general":
		bw = [0.0, 0.55, 1.0, 0.25][absi(hash(gname)) % 4]
	elif kind == "bandit":
		bw = fr2.randf_range(0.3, 1.0)
	elif kind != "player":
		bw = maxf(0.0, fr2.randf_range(-0.5, 0.6))
	if beard > 0.0:
		bw = 1.0
	set_face(face if not face.is_empty() else random_face(fr2.randi()))
	face_mi.set_instance_shader_parameter("hairc", Color(str(look.get("hair", "#1c1a1a"))))
	face_mi.set_instance_shader_parameter("beard", bw)
	if beard > 0.2:      # 长髯
		part(head, capsule(0.05, beard + 0.1), hair, Vector3(0, -0.2 - beard / 2, -0.1), Vector3(0.15, 0, 0), Vector3(1.3, 1, 0.7))
	match kind:
		"civilian":
			_headgear("none", iron, gold, mat(Color("#c22a2a")), hair)
		"bandit":
			part(head, ball(0.132), hair, Vector3(0, 0.03, 0.02), Vector3.ZERO, Vector3(1, 1, 1))
			part(head, ball(0.05), hair, Vector3(0, 0.17, 0.02))
			part(head, cyl(0.134, 0.134, 0.04, 12), mat(Color("#8a2a1e")), Vector3(0, 0.065, 0))
		"soldier":
			_headgear(str(look.helm), iron, gold, mat(Color("#c22a2a")), hair)
		_:
			_headgear(str(look.helm_g), (mat(Color(str(gear.helm_tint)), 0.8) if gear.has("helm_tint") else steel) if kind == "player" else iron, gold, mat(Color("#ffd24a") if kind == "player" else Color("#d22a2a")), hair)
	# 细小部件不投影，省渲染开销
	for n in [head, hips]:
		for c in n.get_children():
			if c is MeshInstance3D:
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	set_weapon(p_weapon)
	if mounted:
		_build_horse(horse_col)
		rig.position.y = RIDE_Y
	_building = false
	bake()
	ap.play("Sitting_Idle" if mounted else "Idle")
	cur_clip = "Sitting_Idle" if mounted else "Idle"
	ap.advance(randf() * 2.0)


# 头上戴的：hm 盔的材质，plume 缨的材质
func _headgear(id: String, hm: Material, gold: Material, plume: Material, hair: Material) -> void:
	var white := mat(Color("#ece4d2"))
	var fur := mat(Color("#8a6a48"))
	var brown := mat(Color("#5a4028"))
	var mail := mat(Color("#2e3036"), 0.5)
	var wrap: bool = look.get("wrap", false)
	match id:
		"none":     # 不戴盔：束发
			part(head, ball(0.05), hair, Vector3(0, 0.125, 0.05), Vector3.ZERO, Vector3(1, 0.85, 1))
			part(head, cyl(0.03, 0.035, 0.02, 10), plume, Vector3(0, 0.09, 0.05))
		"han":      # 铁胄：圆顶、盔檐，甲片缀的顿项垂到肩
			part(head, armor("helm"), hm, Vector3.ZERO)
			part(head, armor("helm_guard"), guard_m if guard_m != null else hm, Vector3.ZERO)
			part(head, armor("helm_trim"), hm, Vector3.ZERO)
			part(head, ball(0.03), plume, Vector3(0, 0.235, 0.01))
		"bun":      # 发髻、皮弁
			part(head, ball(0.134), hair, Vector3(0, 0.035, 0.02))
			part(head, ball(0.14), brown, Vector3(0, 0.07, 0.02), Vector3.ZERO, Vector3(1, 0.62, 1.02))
			part(head, ball(0.045), hair, Vector3(0, 0.185, 0.03))
			part(head, box(Vector3(0.05, 0.02, 0.12)), plume, Vector3(0, 0.175, 0.03))
		"li":       # 范阳笠
			part(head, ball(0.14), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.8, 1.05))
			part(head, cyl(0.06, 0.27, 0.08, 14), mat(Color("#3a3028")), Vector3(0, 0.12, 0))
			part(head, ball(0.035), plume, Vector3(0, 0.19, 0))
			part(head, box(Vector3(0.24, 0.14, 0.03)), hm, Vector3(0, -0.04, 0.125))
		"fur":      # 毡帽皮檐
			part(head, ball(0.146), brown, Vector3(0, 0.07, 0.01), Vector3.ZERO, Vector3(1, 0.9, 1.05))
			part(head, cyl(0.165, 0.165, 0.07, 12), fur, Vector3(0, 0.045, 0))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.15, 0.1)), fur, Vector3(sx * 0.14, -0.05, 0.02))
		"felt":     # 尖顶毡帽
			part(head, cyl(0.0, 0.148, 0.3, 10), white, Vector3(0, 0.2, 0.01))
			part(head, cyl(0.155, 0.155, 0.035, 12), plume, Vector3(0, 0.05, 0))
			part(head, ball(0.132), hair, Vector3(0, 0.0, 0.03))
		"turban":   # 缠头
			part(head, ball(0.158), white, Vector3(0, 0.085, 0.01), Vector3.ZERO, Vector3(1.05, 0.62, 1.1))
			part(head, ball(0.105), white, Vector3(0, 0.15, 0.0), Vector3.ZERO, Vector3(1, 0.6, 1))
			part(head, ball(0.022), plume, Vector3(0, 0.1, -0.165))
			if wrap:
				part(head, box(Vector3(0.26, 0.2, 0.03)), white, Vector3(0, -0.06, 0.125))
		"band":     # 束发抹额
			part(head, ball(0.134), hair, Vector3(0, 0.035, 0.02))
			part(head, ball(0.05), hair, Vector3(0, 0.02, 0.15))
			part(head, cyl(0.136, 0.136, 0.04, 12), plume, Vector3(0, 0.065, 0))
		"corinth":  # 青铜盔，纵向马鬃冠
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.92, 1.05))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.14, 0.1)), hm, Vector3(sx * 0.13, -0.035, -0.02))
			part(head, box(Vector3(0.02, 0.1, 0.02)), hm, Vector3(0, 0.0, -0.142))
			part(head, box(Vector3(0.04, 0.12, 0.34)), plume, Vector3(0, 0.21, 0.04))
		"gallic":   # 罗马盔：护颊、护颈
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.88, 1.05))
			part(head, box(Vector3(0.25, 0.025, 0.04)), hm, Vector3(0, 0.075, -0.135))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.14, 0.1)), hm, Vector3(sx * 0.13, -0.035, -0.02))
			part(head, box(Vector3(0.3, 0.03, 0.13)), hm, Vector3(0, -0.04, 0.17), Vector3(0.35, 0, 0))
		"cone":     # 尖顶铁盔，垂锁子护颈
			part(head, ball(0.146), hm, Vector3(0, 0.035, 0.01), Vector3.ZERO, Vector3(1, 0.75, 1.05))
			part(head, cyl(0.02, 0.146, 0.2, 12), hm, Vector3(0, 0.15, 0.01))
			part(head, box(Vector3(0.27, 0.18, 0.03)), mail, Vector3(0, -0.06, 0.125))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.15, 0.12)), mail, Vector3(sx * 0.135, -0.05, 0.05))
			if wrap:
				part(head, cyl(0.165, 0.165, 0.06, 12), white, Vector3(0, 0.05, 0.005))
			part(head, ball(0.025), plume, Vector3(0, 0.26, 0.01))
		"wild":     # 披发，唇上两撇
			part(head, ball(0.138), hair, Vector3(0, 0.04, 0.025), Vector3.ZERO, Vector3(1, 1.02, 1.05))
			part(head, box(Vector3(0.24, 0.2, 0.05)), hair, Vector3(0, -0.08, 0.12))
			part(head, box(Vector3(0.1, 0.02, 0.03)), hair, Vector3(0, -0.045, -0.122))
			part(head, cyl(0.136, 0.136, 0.025, 12), plume, Vector3(0, 0.07, 0))
		"nasal":    # 护鼻尖盔，垂锁子护颈
			part(head, ball(0.146), hm, Vector3(0, 0.035, 0.01), Vector3.ZERO, Vector3(1, 0.78, 1.05))
			part(head, cyl(0.03, 0.146, 0.16, 12), hm, Vector3(0, 0.14, 0.01))
			part(head, box(Vector3(0.022, 0.12, 0.02)), hm, Vector3(0, 0.0, -0.142))
			part(head, box(Vector3(0.27, 0.18, 0.03)), mail, Vector3(0, -0.06, 0.125))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.15, 0.12)), mail, Vector3(sx * 0.135, -0.05, 0.05))
		"bashlyk":  # 软帽，垂护颊
			part(head, ball(0.15), white, Vector3(0, 0.06, 0.02), Vector3.ZERO, Vector3(1, 0.95, 1.05))
			part(head, ball(0.06), white, Vector3(0, 0.18, -0.04))
			part(head, box(Vector3(0.26, 0.18, 0.03)), white, Vector3(0, -0.06, 0.125))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.16, 0.1)), white, Vector3(sx * 0.135, -0.05, 0.02))
		"mizura":   # 美豆良
			part(head, ball(0.134), hair, Vector3(0, 0.035, 0.02))
			for sx in [-1.0, 1.0]:
				part(head, ball(0.045), hair, Vector3(sx * 0.14, -0.05, 0.0), Vector3.ZERO, Vector3(0.8, 1.3, 0.8))
			part(head, cyl(0.136, 0.136, 0.03, 12), plume, Vector3(0, 0.07, 0))
		"kabuto", "kabuto_g":      # 星兜与𩊱
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.85, 1.05))
			part(head, box(Vector3(0.2, 0.015, 0.07)), hm, Vector3(0, 0.07, -0.15))
			part(head, box(Vector3(0.36, 0.11, 0.05)), mail, Vector3(0, -0.02, 0.16), Vector3(0.5, 0, 0))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.05, 0.11, 0.22)), mail, Vector3(sx * 0.18, -0.02, 0.04), Vector3(0, 0, sx * 0.5))
			if id == "kabuto_g":
				for sx in [-1.0, 1.0]:
					part(head, box(Vector3(0.022, 0.22, 0.012)), gold, Vector3(sx * 0.07, 0.22, -0.13), Vector3(0, 0, -sx * 0.38))
				part(head, ball(0.03), plume, Vector3(0, 0.2, 0.0))
		"pheasant": # 青铜胄，双鹖尾
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.9, 1.05))
			part(head, cyl(0.15, 0.15, 0.03, 12), gold, Vector3(0, 0.04, 0))
			part(head, box(Vector3(0.26, 0.16, 0.03)), hm, Vector3(0, -0.04, 0.13))
			for sx in [-1.0, 1.0]:
				part(head, cyl(0.004, 0.014, 0.4, 5), mat(Color("#6a4a2a")), Vector3(sx * 0.09, 0.34, 0.05), Vector3(-0.2, 0, -sx * 0.3))
			part(head, ball(0.03), plume, Vector3(0, 0.19, 0.01))
		"fur_g":    # 铁盔皮檐，垂马尾
			part(head, ball(0.146), hm, Vector3(0, 0.04, 0.01), Vector3.ZERO, Vector3(1, 0.78, 1.05))
			part(head, cyl(0.02, 0.146, 0.18, 12), hm, Vector3(0, 0.15, 0.01))
			part(head, cyl(0.168, 0.168, 0.065, 12), fur, Vector3(0, 0.045, 0))
			part(head, cyl(0.03, 0.006, 0.24, 6), plume, Vector3(0, 0.3, 0.04), Vector3(-0.5, 0, 0))
			part(head, box(Vector3(0.26, 0.16, 0.03)), fur, Vector3(0, -0.05, 0.13))
		"cone_g":   # 鎏金尖盔
			part(head, ball(0.146), hm, Vector3(0, 0.035, 0.01), Vector3.ZERO, Vector3(1, 0.75, 1.05))
			part(head, cyl(0.02, 0.146, 0.22, 12), hm, Vector3(0, 0.16, 0.01))
			part(head, cyl(0.152, 0.152, 0.035, 12), gold, Vector3(0, 0.045, 0.005))
			part(head, box(Vector3(0.27, 0.18, 0.03)), mail, Vector3(0, -0.06, 0.125))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.15, 0.12)), mail, Vector3(sx * 0.135, -0.05, 0.05))
			if wrap:
				part(head, cyl(0.168, 0.168, 0.06, 12), white, Vector3(0, 0.09, 0.005))
			part(head, cyl(0.008, 0.014, 0.1), gold, Vector3(0, 0.31, 0.01))
			part(head, ball(0.05), plume, Vector3(0, 0.38, 0.03), Vector3.ZERO, Vector3(0.7, 1.5, 1.2))
		"turban_g": # 大缠头，金箍，额前翎
			part(head, ball(0.165), white, Vector3(0, 0.09, 0.01), Vector3.ZERO, Vector3(1.05, 0.66, 1.1))
			part(head, ball(0.11), white, Vector3(0, 0.17, 0.0), Vector3.ZERO, Vector3(1, 0.6, 1))
			part(head, cyl(0.168, 0.168, 0.03, 12), gold, Vector3(0, 0.055, 0.005))
			part(head, ball(0.03), gold, Vector3(0, 0.12, -0.17))
			part(head, ball(0.04), plume, Vector3(0, 0.25, -0.12), Vector3.ZERO, Vector3(0.6, 1.8, 0.8))
		"crown":    # 层叠金冠
			part(head, ball(0.134), hair, Vector3(0, 0.03, 0.02))
			part(head, cyl(0.1, 0.15, 0.1, 12), gold, Vector3(0, 0.11, 0.0))
			part(head, cyl(0.055, 0.1, 0.1, 12), gold, Vector3(0, 0.21, 0.0))
			part(head, cyl(0.0, 0.055, 0.16, 8), gold, Vector3(0, 0.34, 0.0))
			part(head, ball(0.022), plume, Vector3(0, 0.11, -0.14))
		"crest_t":  # 横冠
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.9, 1.05))
			part(head, cyl(0.15, 0.15, 0.03, 12), gold, Vector3(0, 0.04, 0))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.03, 0.14, 0.1)), hm, Vector3(sx * 0.13, -0.035, -0.02))
			part(head, box(Vector3(0.3, 0.03, 0.13)), hm, Vector3(0, -0.04, 0.17), Vector3(0.35, 0, 0))
			part(head, box(Vector3(0.4, 0.14, 0.045)), plume, Vector3(0, 0.23, 0.01))
		"korymbos": # 萨珊：盔顶大球，飘带
			part(head, ball(0.146), hm, Vector3(0, 0.035, 0.01), Vector3.ZERO, Vector3(1, 0.78, 1.05))
			part(head, cyl(0.152, 0.152, 0.05, 12), gold, Vector3(0, 0.05, 0.005))
			for k in 4:
				part(head, cyl(0.0, 0.03, 0.07, 4), gold, Vector3(cos(k * PI / 2) * 0.13, 0.11, sin(k * PI / 2) * 0.13))
			part(head, ball(0.085), plume, Vector3(0, 0.25, 0.0))
			part(head, box(Vector3(0.27, 0.18, 0.03)), mail, Vector3(0, -0.06, 0.125))
			for sx in [-1.0, 1.0]:
				part(head, box(Vector3(0.04, 0.3, 0.012)), white, Vector3(sx * 0.07, -0.1, 0.16), Vector3(0.3, 0, sx * 0.2))
		"bronze_g": # 青铜盔，小冠
			part(head, ball(0.146), hm, Vector3(0, 0.05, 0.01), Vector3.ZERO, Vector3(1, 0.9, 1.05))
			part(head, cyl(0.15, 0.15, 0.03, 12), gold, Vector3(0, 0.04, 0))
			part(head, box(Vector3(0.26, 0.16, 0.03)), hm, Vector3(0, -0.04, 0.13))
			part(head, box(Vector3(0.03, 0.1, 0.2)), plume, Vector3(0, 0.2, 0.02))
		_:          # han_g、wing：中原将盔
			part(head, armor("helm_g"), hm, Vector3.ZERO)
			part(head, armor("helm_g_guard"), guard_m if guard_m != null else hm, Vector3.ZERO)      # 护颈连护颊
			part(head, armor("helm_g_trim"), gold, Vector3.ZERO)      # 鎏金盔檐、额饰、盔脊、盔尖
			part(head, armor("plume"), plume, Vector3.ZERO)
			if id == "wing":      # 凤翅
				for sx in [-1.0, 1.0]:
					part(head, box(Vector3(0.02, 0.1, 0.16)), gold, Vector3(sx * 0.155, 0.09, 0.03), Vector3(0.5, 0, -sx * 0.3))
	if look.get("feather", false):      # 鸟羽冠
		part(head, cyl(0.004, 0.012, 0.3, 5), mat(Color("#f2f2f2")), Vector3(0.06, 0.3, 0.02), Vector3(-0.15, 0, -0.2))
		part(head, cyl(0.004, 0.012, 0.3, 5), mat(Color("#f2f2f2")), Vector3(-0.06, 0.3, 0.02), Vector3(-0.15, 0, 0.2))


# 只有马、没有骑手（玩家下马后留在原地的战马）
func build_horse_only(team_col: Color, col: Color) -> void:
	color = team_col
	dead = true      # 没有骑手，不必做人的动作
	_build_horse(col)
	bake()


# 兵种等级的外观：盔缨由白到红到金，高级的加护肩、披风和金盔箍
func set_rank(lv: int) -> void:
	if lv <= 0 or head == null:
		return
	var gold := mat(Color("#d9b04a"), 0.85)
	var plume := mat([Color.WHITE, Color("#f2f2f2"), Color("#e23a2a"), Color("#e23a2a"), Color("#ffd24a"), Color("#ffd24a")][clampi(lv, 0, 5)])
	var added: Array = []
	added.append(part(head, cyl(0.01, 0.018, 0.1 + 0.02 * lv, 6), mat(Color("#3a3c44"), 0.7), Vector3(0, 0.2, 0.01)))
	added.append(part(head, ball(0.04 + 0.006 * lv), plume, Vector3(0, 0.27 + 0.02 * lv, 0.03), Vector3.ZERO, Vector3(0.7, 1.4, 1.2)))
	if lv >= 3:
		for sx in [-1.0, 1.0]:
			added.append(part(chest, ball(0.135), mat(Color("#cfd3da"), 0.85), Vector3(sx * 0.29, 0.51, 0), Vector3.ZERO, Vector3(1.05, 0.62, 1.15)))
	if lv >= 4:
		added.append(part(chest, box(Vector3(0.46, 0.05, 0.28)), gold, Vector3(0, 0.1, 0)))
		added.append(part(back_node, box(Vector3(0.46, 0.7, 0.03)), mat(color.darkened(0.4)), Vector3(0, -0.12, 0.04), Vector3(-0.12, 0, 0)))
	if lv >= 5:
		added.append(part(head, cyl(0.152, 0.152, 0.03, 12), gold, Vector3(0, 0.04, 0)))
		for sx in [-1.0, 1.0]:
			added.append(part(chest, ball(0.14), gold, Vector3(sx * 0.29, 0.52, 0), Vector3.ZERO, Vector3(1.05, 0.5, 1.15)))
	for mi in added:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bake()


# 把一块棱角分明的低模磨圆：位置相同的顶点合用一条法线（各面法线按面积加权平均）
static func _smooth(src: Mesh) -> ArrayMesh:
	var acc := {}
	var surfs: Array = []
	for si in src.get_surface_count():
		var arr: Array = src.surface_get_arrays(si)
		surfs.append(arr)
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var n_tri := (idx.size() if not idx.is_empty() else vs.size()) / 3
		for t in n_tri:
			var a: Vector3 = vs[idx[t * 3] if not idx.is_empty() else t * 3]
			var b: Vector3 = vs[idx[t * 3 + 1] if not idx.is_empty() else t * 3 + 1]
			var c: Vector3 = vs[idx[t * 3 + 2] if not idx.is_empty() else t * 3 + 2]
			var fn := (c - a).cross(b - a)
			for p in [a, b, c]:
				var k: Vector3i = Vector3i((p * 500.0).round())
				acc[k] = acc.get(k, Vector3.ZERO) + fn
	var out := ArrayMesh.new()
	for si in surfs.size():
		var arr2: Array = surfs[si]
		var vs2: PackedVector3Array = arr2[Mesh.ARRAY_VERTEX]
		var old: PackedVector3Array = arr2[Mesh.ARRAY_NORMAL]
		var ns := PackedVector3Array()
		ns.resize(vs2.size())
		for i in vs2.size():
			var n: Vector3 = acc.get(Vector3i((vs2[i] * 500.0).round()), Vector3.ZERO)
			if n.length() < 0.000001:
				ns[i] = old[i]
			else:
				n = n.normalized()
				ns[i] = n if n.dot(old[i]) >= 0.0 else -n      # 朝向跟着原法线
		arr2[Mesh.ARRAY_NORMAL] = ns
		arr2[Mesh.ARRAY_TANGENT] = null
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr2)
		out.surface_set_material(si, src.surface_get_material(si))
	return out


# 战马：头朝 -Z，骑手跨坐其上
func _build_horse(col: Color) -> void:
	horse = joint(self, Vector3.ZERO)
	var h: Node3D = HORSE.instantiate()
	horse.add_child(h)
	h.transform = Transform3D(Basis(Vector3.UP, PI).scaled(Vector3.ONE * HS), Vector3(0, 0, 0.12))
	horse_skel = h.find_children("*", "Skeleton3D", true, false)[0]
	horse_ap = h.find_children("*", "AnimationPlayer", true, false)[0]
	horse_ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for an in ["Armature|Idle", "Armature|Walk", "Armature|Run"]:
		horse_ap.get_animation(an).loop_mode = Animation.LOOP_LINEAR
	var hm: MeshInstance3D = h.find_children("*", "MeshInstance3D", true, false)[0]
	if _horse_mesh == null:
		_horse_mesh = _smooth(hm.mesh)
	hm.mesh = _horse_mesh
	hm.set_surface_override_material(0, mat(col))
	hm.set_surface_override_material(1, mat(col.darkened(0.65)))
	horse_body = horse_skel.find_bone("Body")
	horse_rest_y = horse_skel.get_bone_global_rest(horse_body).origin.y
	# 鞍与鞍鞯（鞍鞯用本方颜色，便于分辨敌我）
	saddle = joint(horse, Vector3(0, -0.16, 0))
	var leather := mat(Color("#4a3322"))
	var cloth := mat(color.darkened(0.15))
	var small: Array = []
	# 高桥鞍、搭在背上两侧垂下的鞯、兜住胸和臀的攀胸与鞧带、攀胸上的红缨（tools/blender/make_armor.py 生成）
	small.append(part(saddle, armor("tack_saddle"), leather, Vector3.ZERO))
	part(saddle, armor("tack_cloth"), cloth, Vector3.ZERO)
	small.append(part(saddle, armor("tack_straps"), leather, Vector3.ZERO))
	small.append(part(saddle, armor("tack_tassels"), mat(Color("#c22a2a")), Vector3.ZERO))
	for sx in [-1.0, 1.0]:
		small.append(part(saddle, box(Vector3(0.02, 0.5, 0.03)), leather, Vector3(sx * 0.33, 1.05, -0.02)))      # 镫带
		small.append(part(saddle, armor("stirrup"), mat(Color("#3a3c44"), 0.7), Vector3(sx * 0.34, 0.79, -0.02)))      # 马镫
	for mi in small:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	horse_ap.play("Armature|Idle")
	horse_clip = "Armature|Idle"
	horse_ap.advance(randf() * 3.0)


func set_weapon(w: String) -> void:
	weapon = w
	for n in [weapon_node, off_node, shield_node]:
		for c in n.get_children():
			c.queue_free()
	for c in back_node.get_children():
		if c.has_meta("quiver"):
			c.queue_free()
	var steel := mat(Color("#d6dae0"), 0.85)
	var wood := mat(Color("#6b4a2b"))
	var dark := mat(Color("#2b2b30"), 0.6)
	var red := mat(Color("#c22a2a"))
	var gold := mat(Color("#d9b04a"), 0.85)
	has_shield = w == "dao" and shield_kind != "none" and shield_ok
	two_handed = w == "spear" or w == "glaive" or w == "ji"
	var wn := weapon_node
	match w:
		"dao", "saber":
			# 环首刀：直身单刃、刀尖斜收，缠绳的柄，柄首一个环
			part(wn, armor("dao_blade"), steel, Vector3.ZERO)
			part(wn, armor("dao_grip"), wood, Vector3.ZERO)
			part(wn, armor("dao_guard"), dark, Vector3.ZERO)
			part(wn, armor("dao_ring"), gold, Vector3.ZERO)
		"spear":
			part(wn, cyl(0.02, 0.02, 2.7), wood, Vector3(0, 0, -0.75), Vector3(PI / 2, 0, 0))
			part(wn, armor("spear_head"), steel, Vector3.ZERO)      # 菱形截面的矛头带銎
			part(wn, armor("tassel"), red, Vector3.ZERO)            # 红缨
		"glaive":
			part(wn, cyl(0.024, 0.024, 2.3), wood, Vector3(0, 0, -0.55), Vector3(PI / 2, 0, 0))
			part(wn, armor("glaive_blade"), steel, Vector3.ZERO)      # 宽刃、刀头上翘
			part(wn, cyl(0.04, 0.04, 0.05, 8), gold, Vector3(0, 0, -1.67), Vector3(PI / 2, 0, 0))
			part(wn, ball(0.05), red, Vector3(0, -0.06, -1.72))
			part(wn, cyl(0.0, 0.03, 0.14), dark, Vector3(0, 0, 0.67), Vector3(PI / 2, 0, 0))
		"ji":
			part(wn, cyl(0.024, 0.024, 2.5), wood, Vector3(0, 0, -0.6), Vector3(PI / 2, 0, 0))
			part(wn, armor("spear_head"), steel, Vector3(0, 0, 0.2))
			part(wn, armor("ji_crescent"), steel, Vector3.ZERO)                # 月牙刃
			part(wn, box(Vector3(0.014, 0.13, 0.04)), steel, Vector3(0, 0.08, -1.6))
			part(wn, box(Vector3(0.014, 0.13, 0.04)), steel, Vector3(0, 0.08, -1.9))
			part(wn, ball(0.05), red, Vector3(0, -0.05, -1.55))
		"bow":
			# 弓在左手：沿局部 Z 轴，前举时自然竖直
			var on := off_node
			part(on, armor("bow"), wood, Vector3.ZERO)      # 两臂往弦那边弯，梢头略反曲
			part(on, cyl(0.004, 0.004, 1.2, 4), mat(Color("#e8e2d0")), Vector3(0, -0.145, 0), Vector3(PI / 2, 0, 0))
			var q := part(back_node, cyl(0.06, 0.05, 0.5), mat(Color("#4a3322")), Vector3(0.1, 0.05, 0.05), Vector3(0, 0, -0.45))
			q.set_meta("quiver", true)
			var f := part(back_node, cyl(0.055, 0.03, 0.1), mat(Color("#e8e2d0")), Vector3(0.22, 0.31, 0.05), Vector3(0, 0, -0.45))
			f.set_meta("quiver", true)
	if has_shield:
		var face := mat(color.darkened(0.25))
		match shield_kind:
			"rect":      # 罗马方盾
				part(shield_node, box(Vector3(0.04, 0.86, 0.52)), face, Vector3.ZERO)
				part(shield_node, box(Vector3(0.02, 0.9, 0.56)), gold, Vector3(0.012, 0, 0))
				part(shield_node, ball(0.075), steel, Vector3(-0.03, 0, 0), Vector3.ZERO, Vector3(0.6, 1, 1))
			"long":      # 长木盾
				part(shield_node, box(Vector3(0.04, 0.8, 0.34)), wood, Vector3.ZERO)
				part(shield_node, box(Vector3(0.045, 0.14, 0.345)), face, Vector3(0, 0.12, 0))
				part(shield_node, box(Vector3(0.045, 0.14, 0.345)), face, Vector3(0, -0.2, 0))
			"big":       # 希腊大圆盾
				part(shield_node, cyl(0.43, 0.43, 0.04, 16), mat(Color("#b08a4a"), 0.7), Vector3(0.008, 0, 0), Vector3(0, 0, PI / 2))
				part(shield_node, cyl(0.36, 0.36, 0.045, 16), face, Vector3.ZERO, Vector3(0, 0, PI / 2))
				part(shield_node, ball(0.11), mat(Color("#b08a4a"), 0.7), Vector3(-0.02, 0, 0), Vector3.ZERO, Vector3(0.4, 1, 1))
			"oval":      # 椭圆长盾
				part(shield_node, cyl(0.33, 0.33, 0.04, 14), face, Vector3.ZERO, Vector3(0, 0, PI / 2), Vector3(1.4, 1, 0.82))
				part(shield_node, cyl(0.34, 0.34, 0.02, 14), dark, Vector3(0.01, 0, 0), Vector3(0, 0, PI / 2), Vector3(1.4, 1, 0.82))
				part(shield_node, ball(0.07), steel, Vector3(-0.03, 0, 0), Vector3.ZERO, Vector3(0.6, 1, 1))
			_:           # 圆盾：盾面微鼓、漆一道环纹，包铁边，正中盾脐
				part(shield_node, armor("shield_face"), face, Vector3.ZERO)
				part(shield_node, armor("shield_rim"), dark, Vector3.ZERO)
				part(shield_node, armor("shield_boss"), steel, Vector3.ZERO)
	wclass = "bow" if w == "bow" else ("2h" if two_handed else "1h")
	unarmed = w == "none"
	cur = GUARD[wclass].duplicate()
	if not _building:
		bake()


# ───────────── 动作 ─────────────

func _key_mix(a: Array, b: Array, t: float) -> Array:
	return [a[0].lerp(b[0], t), a[1].lerp(b[1], t).normalized(), lerpf(a[2], b[2], t), lerpf(a[3], b[3], t)]


func die() -> void:
	if dead:
		return
	dead = true
	rig.rotation.y = PI
	if not mounted:
		if death_hold > 0.0:      # 先放一段中招的动捕，放完再倒
			ap.speed_scale = 1.0
			ap.play("Hit_Chest", 0.05)
		else:
			ap.speed_scale = 1.25
			ap.play("Death01", 0.12)


# 挨了一记重的：全身放一段受击的动捕（头上 / 胸口）
func hit_react(head_hit: bool) -> void:
	if dead or mounted or roll_t > 0.0 or unarmed:
		return
	react_t = 0.4 if head_hit else 0.32
	cur_clip = "Hit_Head" if head_hit else "Hit_Chest"
	ap.speed_scale = 1.0
	ap.play(cur_clip, 0.04)
	ap.seek(0.0)


func roll() -> void:
	if dead or mounted:
		return
	roll_t = 0.55
	cur_clip = "Roll"
	ap.speed_scale = 2.4
	ap.play("Roll", 0.06)
	ap.seek(0.15)


# anim: 招式名（"" 表示未出招）；frac: 出招进度 0..1；hit_frac: 命中时刻
func animate(delta: float, speed: float, anim: String, frac: float, hit_frac: float, blocking: bool) -> void:
	if ap == null:      # 只有马、没有骑手
		if horse_ap != null:
			horse_ap.advance(delta)
		return
	if flash_v > 0.0:
		flash_v = maxf(0.0, flash_v - delta * 5.0)
		body_mi.set_instance_shader_parameter("flash", flash_v)
		face_mi.set_instance_shader_parameter("fflash", flash_v)
	if dead:
		if not mounted:
			if death_hold > 0.0:
				death_hold -= delta
				if death_hold <= 0.0:
					ap.speed_scale = 1.25
					ap.play("Death01", 0.15)
			ap.advance(delta)
		return
	flinch = maxf(0.0, flinch - delta * 4.0)
	recoil = maxf(0.0, recoil - delta * 2.6)
	roll_t -= delta
	react_t -= delta
	var moving := speed > 0.3
	if roll_t <= 0.0 and react_t <= 0.0:
		var clip := "Idle"
		var rate := 1.0
		if mounted:
			clip = "Sitting_Idle"
		elif speed > 5.3:
			clip = "Sprint"
			rate = speed / 6.6
		elif speed > 2.4:
			clip = "Jog_Fwd"
			rate = speed / 3.7
		elif moving:
			clip = "Walk"
			rate = speed / 1.5
		if clip != cur_clip:
			cur_clip = clip
			ap.play(clip, 0.2)
		ap.speed_scale = clampf(rate, 0.75, 1.5)
	ap.advance(delta)

	if mounted:
		var hclip := "Armature|Idle"
		var hrate := 1.0
		if speed > 3.6:
			hclip = "Armature|Run"
			hrate = clampf(speed / 7.5, 0.7, 1.5)
		elif moving:
			hclip = "Armature|Walk"
			hrate = clampf(speed / 1.6, 0.8, 2.2)
		if hclip != horse_clip:
			horse_clip = hclip
			horse_ap.play(hclip, 0.25)
		horse_ap.speed_scale = hrate
		horse_ap.advance(delta)
		var bob := (horse_skel.get_bone_global_pose(horse_body).origin.y - horse_rest_y) * HS
		saddle.position.y = bob - 0.16
		rig.position.y = RIDE_Y + bob
		# 两腿分开跨坐马背，小腿垂下踩镫
		for i in 2:
			var sgn := 1.0 if i == 0 else -1.0
			skel.set_bone_pose_rotation(b_th[i], skel.get_bone_pose_rotation(b_th[i]) * Quaternion(Vector3(0, 0, 1), sgn * 0.45) * Quaternion(Vector3(1, 0, 0), 0.6))
			skel.set_bone_pose_rotation(b_sh[i], skel.get_bone_pose_rotation(b_sh[i]) * Quaternion(Vector3(1, 0, 0), -0.3))
	if roll_t > 0.0 or react_t > 0.0 or unarmed:
		return      # 翻滚时、受击时、空手时全身交给动捕

	var guard: Array = GUARD[wclass]
	var table: Dictionary = ANIMS[wclass]
	var attacking := anim != "" and table.has(anim)
	var spin_k := 0.0
	var draw := 0.0
	if attacking:
		var ks: Array = table[anim]
		var t1 := hit_frac * 0.75
		var t2 := hit_frac + (1.0 - hit_frac) * 0.22
		if wclass == "bow":
			draw = 1.0
			if frac < hit_frac * 0.3:
				cur = _key_mix(guard, ks[0], frac / (hit_frac * 0.3))
			elif frac < hit_frac:
				var u := (frac - hit_frac * 0.3) / (hit_frac * 0.7)
				cur = _key_mix(ks[0], ks[1], u * 2.0) if u < 0.5 else _key_mix(ks[1], ks[2], u * 2.0 - 1.0)
			else:
				cur = _key_mix(ks[1], guard, smoothstep(hit_frac + 0.1, 1.0, frac))
				draw = 1.0 - smoothstep(hit_frac + 0.1, 1.0, frac)
		elif frac < t1:
			cur = _key_mix(guard, ks[0], ease(frac / t1, 0.5))
		elif frac < t2:
			var u2 := (frac - t1) / (t2 - t1)
			cur = _key_mix(ks[0], ks[1], u2 * 2.0) if u2 < 0.5 else _key_mix(ks[1], ks[2], u2 * 2.0 - 1.0)
		else:
			cur = _key_mix(ks[2], guard, smoothstep(t2, 1.0, frac))
		if anim == "spin":
			spin_k = smoothstep(t1, minf(1.0, t2 + 0.25), frac)
	else:
		var tgt: Array = guard
		if blocking and not has_shield:
			tgt = BLOCK[wclass]
		elif recoil > 0.35 and table.has("slash_r"):      # 兵器被挡住弹回：手被震得扬起来，过一下才收回架势
			tgt = table["slash_r"][0]
		cur = _key_mix(cur, tgt, minf(1.0, delta * 14.0))
	rig.rotation.y = PI + (TAU * spin_k if spin_k < 1.0 else 0.0)
	sh_block = lerpf(sh_block, 1.0 if blocking else 0.0, minf(1.0, delta * 14.0))
	_apply_upper(cur, draw)


# 把关键姿势落到骨头上：腰扭转与前倾叠加在动捕之上，双臂做两节反向运动学
func _apply_upper(k: Array, draw: float) -> void:
	# 挨打：迎面来的后仰、背后来的前扑，身子往来袭的另一侧拧
	var tw: float = float(k[2]) - flinch * hit_side * 0.45
	var ln: float = float(k[3]) - flinch * 0.36 * hit_front - recoil * 0.12
	for b in [b_sp2, b_sp3]:
		skel.set_bone_pose_rotation(b, skel.get_bone_pose_rotation(b) * Quaternion(Vector3.UP, tw * 0.5) * Quaternion(Vector3.RIGHT, ln * 0.5))
	skel.set_bone_pose_rotation(b_neck, skel.get_bone_pose_rotation(b_neck) * Quaternion(Vector3.UP, -tw * 0.75) * Quaternion(Vector3.RIGHT, -ln * 0.5))
	var cg := skel.get_bone_global_pose(b_sp3)
	# 姿势只跟着胸口的位置走，朝向按“身体正前方 + 这一招的腰扭转与前倾”算：不受动捕里躯干晃动的影响
	var cb := Basis(Vector3.UP, tw) * Basis(Vector3.RIGHT, ln)
	var bow := wclass == "bow"
	var pb := Basis.IDENTITY if bow else cb      # 弓的姿势按身体正前方算，不跟着腰转
	var h: Vector3 = k[0]
	var dd: Vector3 = k[1]
	var t_r := cg.origin + pb * Vector3(-h.x, h.y, h.z)
	var d := (pb * Vector3(-dd.x, dd.y, dd.z)).normalized()
	if bow and draw <= 0.0:
		t_r = cg.origin + cb * Vector3(-h.x, h.y, h.z)
	_arm_ik(0, t_r, cb * Vector3(-0.7, -0.6, -0.35))
	_hand(0, d)
	if bow:
		var lt := Vector3(0.06, 0.1, 0.56).lerp(Vector3(0.2, -0.28, 0.2), 1.0 - draw)
		_arm_ik(1, cg.origin + lt, Vector3(0.6, -0.7, -0.2))
		_hand(1, Vector3(0, 1, 0).lerp(Vector3(0.3, 0.5, 0.8), 1.0 - draw).normalized())
	elif has_shield:
		var st := Vector3(0.14, -0.14, 0.3).lerp(Vector3(0.04, 0.1, 0.42), sh_block)
		_arm_ik(1, cg.origin + cb * st, cb * Vector3(0.75, -0.65, -0.1), cb * Vector3(0.35, 0.0, 1.0).lerp(Vector3(0.1, 0.0, 1.0), sh_block))
	elif two_handed:
		_arm_ik(1, t_r + d * 0.46, cb * Vector3(0.7, -0.7, -0.1))
		_hand(1, d)


func _arm_ik(i: int, target: Vector3, pole: Vector3, face := Vector3.ZERO) -> void:
	var ua: int = b_ua[i]
	var fa: int = b_fa[i]
	var pg := skel.get_bone_global_pose(skel.get_bone_parent(ua))
	var s: Vector3 = pg * skel.get_bone_pose_position(ua)
	var to := target - s
	var dist := clampf(to.length(), 0.1, len_ua + len_fa - 0.004)
	var dir := to.normalized()
	var ca := clampf((len_ua * len_ua + dist * dist - len_fa * len_fa) / (2.0 * len_ua * dist), -1.0, 1.0)
	var pp := pole - dir * pole.dot(dir)
	pp = pp.normalized() if pp.length() > 0.01 else Vector3.DOWN
	var e := s + dir * (len_ua * ca) + pp * (len_ua * sqrt(1.0 - ca * ca))
	var t := s + dir * dist
	var r1: Basis = rest_ua[i]
	var b1 := Basis(Quaternion(r1.y, (e - s).normalized())) * r1
	skel.set_bone_pose_rotation(ua, (pg.basis.orthonormalized().inverse() * b1).get_rotation_quaternion())
	var y2 := (t - e).normalized()
	var b2: Basis
	if face != Vector3.ZERO:      # 持盾的前臂：外侧朝向 face
		var x := face - y2 * face.dot(y2)
		x = -x.normalized()
		b2 = Basis(x, y2, x.cross(y2))
	else:
		var r2: Basis = rest_fa[i]
		b2 = Basis(Quaternion(r2.y, y2)) * r2
	skel.set_bone_pose_rotation(fa, (b1.inverse() * b2).get_rotation_quaternion())


# 握拳的手：兵器沿手的局部 Z（虎口方向）伸出，指节朝前臂延伸的方向
func _hand(i: int, d: Vector3) -> void:
	var fg := skel.get_bone_global_pose(b_fa[i]).basis.orthonormalized()
	var f := fg.y - d * fg.y.dot(d)
	if f.length() < 0.25:
		f = fg.x - d * fg.x.dot(d)
	f = f.normalized()
	var hb := Basis(f.cross(d), f, d)
	skel.set_bone_pose_rotation(b_hd[i], (fg.inverse() * hb).get_rotation_quaternion())


func cape_off() -> void:
	if cape_mi != null:
		cape_mi.queue_free()
		cape_mi = null


func flash() -> void:
	flinch = 1.0
	flash_v = 1.0
	if body_mi != null:
		body_mi.set_instance_shader_parameter("flash", 1.0)


# 影子分级：0 全投；1 只投身体、头和马（盔甲兵器的影子远了看不出）；2 不投。影子那一遍要把人再画一次，人多时是渲染的大头。
var shadow_lv := 0
func set_shadow_lod(lv: int) -> void:
	shadow_lv = lv
	for mi in find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta("sh"):
			mi.set_meta("sh", mi.cast_shadow)
		var base: int = mi.get_meta("sh")
		if base == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var on := lv == 0 or (lv == 1 and (mi == face_mi or mi.get_parent() is Skeleton3D))
		mi.cast_shadow = (base if on else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) as GeometryInstance3D.ShadowCastingSetting


# ───────────── 合并零件 ─────────────
# 一个兵身上有二三十个小零件，各是一个网格节点：人一动，每个都要更新位置、各自做一次视野裁剪。
# 挂在同一处、同样远近消失、同样投不投影的零件并成一个网格（同材质的并成一个面组），节点少一大半，外观不变。
# 合并好的网格按「零件清单」缓存，同样装束的兵共用一份。
static var _baked := {}
var _building := false

func bake() -> void:
	_bake_node(self)


func _bake_node(n: Node) -> void:
	var groups := {}
	for c in n.get_children():
		if c is MeshInstance3D:
			if c.has_meta("p") and c != cape_mi and c.visible and c.get_child_count() == 0 and not c.is_queued_for_deletion() \
					and c.mesh != null and c.material_override != null:
				var sh: int = c.get_meta("sh") if c.has_meta("sh") else c.cast_shadow
				var gk := "%d_%d_%d" % [int(c.visibility_range_end), sh, 1 if c.has_meta("quiver") else 0]
				if not groups.has(gk):
					groups[gk] = []
				groups[gk].append(c)
		else:
			_bake_node(c)
	for gk in groups:
		var list: Array = groups[gk]
		if list.size() < 2:
			continue
		var key: String = gk
		for c in list:
			key += "|%d,%d,%s" % [c.mesh.get_instance_id(), c.material_override.get_instance_id(), str(c.transform)]
		if not _baked.has(key):
			_baked[key] = _merge(list)
		var mesh: ArrayMesh = _baked[key]
		if mesh == null:      # 有并不了的零件：这一组原样留着
			continue
		var first: MeshInstance3D = list[0]
		var sh0: int = first.get_meta("sh") if first.has_meta("sh") else first.cast_shadow
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.visibility_range_end = first.visibility_range_end
		mi.visibility_range_end_margin = first.visibility_range_end_margin
		mi.set_meta("sh", sh0)
		mi.cast_shadow = (sh0 if shadow_lv == 0 else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF) as GeometryInstance3D.ShadowCastingSetting
		if first.has_meta("quiver"):
			mi.set_meta("quiver", true)
		for c in list:
			n.remove_child(c)
			c.free()
		n.add_child(mi)


static func _merge(list: Array) -> ArrayMesh:
	var by_mat := {}      # 材质 → [顶点, 法线, 索引]
	var order: Array = []
	for c in list:
		var m: Mesh = c.mesh
		var arr: Array
		if m is PrimitiveMesh:
			arr = m.get_mesh_arrays()
		elif m is ArrayMesh and m.get_surface_count() == 1:
			arr = m.surface_get_arrays(0)
		else:
			return null
		if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null or arr[Mesh.ARRAY_NORMAL] == null:
			return null
		var xf: Transform3D = c.transform
		var det := xf.basis.determinant()
		if absf(det) < 1e-9:
			return null
		var nb := xf.basis.inverse().transposed()      # 法线要用逆转置，压扁拉长的零件明暗才对
		var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var mt: Material = c.material_override
		if not by_mat.has(mt):
			by_mat[mt] = [PackedVector3Array(), PackedVector3Array(), PackedInt32Array(), PackedColorArray()]
			order.append(mt)
		var dst: Array = by_mat[mt]
		var ov: PackedVector3Array = dst[0]
		var on: PackedVector3Array = dst[1]
		var oi: PackedInt32Array = dst[2]
		var oc: PackedColorArray = dst[3]
		var cs = arr[Mesh.ARRAY_COLOR]
		var base := ov.size()
		for i in vs.size():
			ov.append(xf * vs[i])
			on.append((nb * ns[i]).normalized())
			oc.append(cs[i] if cs != null else Color.WHITE)
		var cnt := idx.size() if not idx.is_empty() else vs.size()
		for t in range(0, cnt - 2, 3):
			var a := base + (idx[t] if not idx.is_empty() else t)
			var b := base + (idx[t + 1] if not idx.is_empty() else t + 1)
			var d := base + (idx[t + 2] if not idx.is_empty() else t + 2)
			oi.append(a)
			if det < 0.0:      # 镜像过的零件：三角形的绕向要反过来
				oi.append(d)
				oi.append(b)
			else:
				oi.append(b)
				oi.append(d)
		dst[0] = ov
		dst[1] = on
		dst[2] = oi
		dst[3] = oc
	var out := ArrayMesh.new()
	for mt in order:
		var a2: Array = []
		a2.resize(Mesh.ARRAY_MAX)
		a2[Mesh.ARRAY_VERTEX] = by_mat[mt][0]
		a2[Mesh.ARRAY_NORMAL] = by_mat[mt][1]
		a2[Mesh.ARRAY_INDEX] = by_mat[mt][2]
		a2[Mesh.ARRAY_COLOR] = by_mat[mt][3]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a2)
		out.surface_set_material(out.get_surface_count() - 1, mt)
	return out

