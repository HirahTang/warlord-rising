extends CharacterBody3D
# 战场上的一个作战单位：士兵、山贼、武将，或玩家本人。

const HumanoidScript = preload("res://scripts/Humanoid.gd")

# 招式：w 起手时间 s 总时长 d 伤害倍率 r 额外距离 arc 命中扇面(与正前方夹角的 cos 下限)
#       n 最多命中人数 kb 击退 brk 破防
const MOVES := {
	"slash_r": {"cn": "右斩", "w": 0.16, "s": 0.42, "d": 1.0, "r": 0.0, "arc": 0.2, "n": 3, "kb": 4.0},
	"slash_l": {"cn": "左斩", "w": 0.16, "s": 0.42, "d": 1.0, "r": 0.0, "arc": 0.2, "n": 3, "kb": 4.0},
	"chop": {"cn": "力劈", "w": 0.24, "s": 0.55, "d": 1.6, "r": 0.1, "arc": 0.75, "n": 1, "kb": 6.0},
	"upper": {"cn": "上撩", "w": 0.18, "s": 0.46, "d": 1.15, "r": 0.0, "arc": 0.5, "n": 2, "kb": 5.0},
	"thrust": {"cn": "突刺", "w": 0.18, "s": 0.45, "d": 1.25, "r": 0.6, "arc": 0.92, "n": 2, "kb": 5.0},
	"dash": {"cn": "冲刺", "w": 0.2, "s": 0.52, "d": 1.5, "r": 0.9, "arc": 0.88, "n": 3, "kb": 9.0, "brk": true},
	"sweep": {"cn": "横扫", "w": 0.3, "s": 0.7, "d": 0.95, "r": 0.3, "arc": -0.2, "n": 8, "kb": 9.0, "brk": true},
	"spin": {"cn": "回旋斩", "w": 0.3, "s": 0.8, "d": 1.5, "r": 0.2, "arc": -1.1, "n": 12, "kb": 8.0, "brk": true},
	"shoot": {"cn": "射箭", "w": 0.45, "s": 0.75, "d": 1.0, "shot": true},
	"power_shot": {"cn": "蓄力箭", "w": 0.9, "s": 1.2, "d": 2.4, "shot": true, "brk": true},
}
# 兵器：speed 为出招时间倍率（越大越慢），block 为格挡后承受的伤害比例
const WEAPONS := {
	"dao": {"name": "刀盾", "reach": 2.3, "dmg": 1.0, "speed": 1.0, "block": 0.1,
		"combo": ["slash_r", "slash_l", "chop"], "back": "upper", "heavy": "spin"},
	"saber": {"name": "环首刀", "reach": 2.3, "dmg": 1.0, "speed": 1.0, "block": 0.45,
		"combo": ["slash_r", "slash_l", "chop"], "back": "upper", "heavy": "spin"},
	"spear": {"name": "长枪", "reach": 3.3, "dmg": 0.95, "speed": 1.1, "block": 0.4,
		"combo": ["thrust", "thrust", "sweep"], "back": "chop", "heavy": "sweep"},
	"glaive": {"name": "大刀", "reach": 2.9, "dmg": 1.5, "speed": 1.5, "block": 0.4,
		"combo": ["slash_r", "slash_l", "chop"], "back": "upper", "heavy": "spin"},
	"ji": {"name": "长戟", "reach": 3.1, "dmg": 1.45, "speed": 1.4, "block": 0.4,
		"combo": ["thrust", "slash_r", "chop"], "back": "upper", "heavy": "spin"},
	"bow": {"name": "弓", "reach": 2.0, "dmg": 0.9, "speed": 1.0, "block": 0.8,
		"combo": ["shoot"], "back": "shoot", "heavy": "power_shot", "ranged": true},
}
const PLAYER_WEAPONS := ["dao", "spear", "glaive", "bow"]
const ARROW_SPEED := 42.0
const ARROW_G := 6.0

var battle
var team := 0
var kind := "soldier"
var is_player := false
var is_general := false
var gname := ""
var weapon := "dao"
var wp: Dictionary
var max_hp := 40.0
var hp := 40.0
var dmg := 9.0
var move_speed := 4.0
var reach := 2.3
var target = null
var dead := false
var blocking := false
var block_t := 0.0
var block_cd := 0.0
var prev_pos := Vector3.ZERO      # 上一步物理帧时站在哪（只给你自己的人物记，画面帧之间补位用）
var press := 0.0          # 这一带敌众我寡到什么地步：接战时按这个往后让
var guard_at := -1.0      # 看准了对手这一招：再过这么久举挡，正好架在落点上
var hitstop := 0.0        # 这一下结果了对手：兵器在他身上顿一顿再收
var cur_move := ""
var move: Dictionary = {}
var windup := 0.3
var swing := 0.6
var attack_t := -1.0
var hit_done := false
var finisher := false
var combo_i := 0
var combo_idle := 0.0
var cd := 0.0
var think := 0.0
var in_squad := false
var hold_pos := Vector3.ZERO
var fleeing := false
var formed := false       # 还在阵里：跟着本阵的阵线走，敌人近了才散开冲上去
var slot := Vector3.ZERO  # 在阵里的位置：x 横向，z 离阵头多深
var los_cd := 0.0            # 弓手：隔多久看一次箭路通不通
var los_block := false       # 眼下这个目标被墙、屋、树干挡着
var los_hold := 0.0          # 刚换了个射得着的目标：这段时间里不改回“最近的那个”
var kb := Vector3.ZERO
var model
var dodge_cd := 0.0
var invuln := 0.0
var death_t := 0.0
var face_yaw := 0.0
var last_mv := Vector3.ZERO
var sprinting := false
var hp_quad: MeshInstance3D = null
var label: Label3D = null
var mounted := false
var war := 50
var atk_mult := 1.0      # 手中兵器的品质加成
var armor_def := 0.0     # 铠甲减伤
var item_id := ""
var w_cut := 30.0         # 手中兵器的斩、刺伤害与速度（玩家用）
var w_prc := 30.0
var w_spd := 100.0
var arm := {}             # 玩家身上三处的护甲值
var shield_blk := 0.1
var ammo := 0             # 玩家带上阵的箭
var face_key := ""        # 长相的种子（亲兵用姓名）
var charge := false      # 骑兵带着速度出手：冲锋加成
var team_color := Color.WHITE
var horse_col := Color("#6b4a2b")
var foot_speed := 4.0
var horse_mult := 1.0
var body_shape: CapsuleShape3D
var rad := 0.36          # 身子的半径（和 body_shape 同步；挤人时每帧要读几千次，直接存着）
var zone := 0            # 攻城战：0 城外 1 城头 2 城内
var base_y := 0.0
var link_t := -1.0       # 正在攀云梯 / 走马道
var link_a := Vector3.ZERO
var link_b := Vector3.ZERO
var link_dur := 1.0
var link_zone := 0
var siege_role := randi() % 4     # 3 = 撞城门；城门破后 2、3 走城门，0、1 仍登云梯
const GX := 6.6          # 城门门洞净宽的一半（同 Battle.GATE_X）
var siege_x := randf_range(-GX + 0.5, GX - 0.5)
var flee_t := 0.0
var hoof_t := 0.0
var moat_side := 1       # 在护城河的哪一边：1 城外，-1 城墙根
var lod_id := randi() % 30
var far := false      # 离镜头远：不摆骨骼，由战场的远景人群统一画
var far_key := ""     # 远景里用哪一套装束（兵器一换就重算）
var sim_at := 0       # 上一次算是哪一帧（隔帧算的兵，远景按这个把位置往前推）
var shadow_lv := 0
var sim_k := 1
var off_cam := false
# 兵种专长（由 apply_troop 设置）
var troop_lv := 0
var roster_i := -1        # 在玩家亲兵名册里的序号
var block_p := 0.45
var block_mult := 1.0
var block_firm := false
var counter := false
var anti_cav := 1.0
var atk_time := 1.0
var shot_range := 0.0
var shot_cd := 1.0
var hit_brk := false
var charge_mult := 1.3
var stuck_t := 0.0
var horse_v := 0.0          # 马眼下的速度（沿马头方向；负 = 倒退）
var ride_in := Vector2.ZERO # 骑马时的操纵：x 转向（右为正），y 快慢（前为正）
var jump_y := 0.0           # 跃起的高度
var jump_v := 0.0
var jump_prev := false
var yard := false          # 人在瓮城里（过了外门、还没过内门）
var to_wall := false       # 守军后援：没事就上城头
var side_t := 0.0
var side_dir := Vector3.ZERO
var holding := false      # 玩家按住攻击键：兵器举在蓄势的位置，松开才劈下去
var hold_t := 0.0
var atk_prev := false
var block_age := 0.0      # 已经连续举挡了多久：刚举起的一瞬挡住 = 完美招架
var stagger_t := 0.0
var horse_hp := 0.0        # 胯下战马的生命：马倒了，人就落地步战
var bump_t := 0.0
var last_pick := ""


func setup(p_battle, p_team: int, color: Color, p_kind: String, p_name := "", p_war := 50, p_weapon := "dao", p_mounted := false, p_horse_col := Color("#6b4a2b")) -> void:
	battle = p_battle
	team = p_team
	kind = p_kind
	gname = p_name
	war = p_war
	mounted = p_mounted
	team_color = color
	horse_col = p_horse_col
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 4      # 兵与兵之间不走物理碰撞（挤成一团时太费），互相挡路由 Battle.crowd_block 算
	collision_mask = 3
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5 if mounted else 0.36
	cap.height = 1.8
	body_shape = cap
	rad = cap.radius
	cs.shape = cap
	cs.position.y = 0.9
	add_child(cs)
	model = HumanoidScript.new()
	add_child(model)
	if kind == "player":      # 你穿什么，战场上就是什么样子
		var sid: String = Game.shield_id()
		model.shield_ok = sid != ""
		shield_blk = float(Game.item(sid).get("blk", 0.4))
		model.gear = Game.player_gear()
		model.face = Game.player.get("face", [])
	model.face_key = face_key
	model.build(color, kind, p_weapon, gname, mounted, horse_col, str(battle.looks[team]) if battle != null else "")
	match kind:
		"soldier":
			max_hp = 70.0
			dmg = 8.0
			move_speed = randf_range(3.7, 4.3)
		"bandit":
			max_hp = 45.0
			dmg = 7.0
			move_speed = randf_range(3.5, 4.1)
		"general":
			is_general = true
			max_hp = 150.0 + war * 2.5
			dmg = 6.0 + war * 0.12
			move_speed = 4.6
			model.scale = Vector3.ONE * 1.18
		"player":
			is_player = true
			var w := int(Game.player.war)
			max_hp = 80.0 + w * 2.0 + Game.sk("iron") * 8.0
			dmg = (10.0 + w * 0.3) * (1.0 + Game.sk("strike") * 0.06)
			move_speed = 5.6 * (1.0 + Game.sk("athletics") * 0.03)
			var body: Dictionary = Game.item(str(Game.player.eq.armor))
			if not body.is_empty():
				max_hp += float(body.hp)
			arm = Game.armor_total()
			ammo = Game.arrows_total()
			armor_def = float(arm.body) / (float(arm.body) + 60.0)
			move_speed *= Game.enc_mult()
	foot_speed = move_speed
	if mounted:
		if is_player:
			horse_mult = float(Game.item(str(Game.player.eq.horse)).get("spd", 1.25)) * (1.0 + Game.sk("ride") * 0.03)
			move_speed *= horse_mult
		else:
			max_hp *= 1.35
			move_speed *= 1.3 if is_general else 1.5
	set_weapon(p_weapon, false)
	hp = max_hp
	if mounted:
		horse_hp = 150.0 if (is_player or is_general) else 100.0
	if is_player:
		hp = max_hp * clampf(int(Game.player.hp) / 100.0, 0.1, 1.0)
	if is_general:      # 自己头上不挂名字，免得挡视线
		label = Label3D.new()
		label.text = Lang.fix(gname)
		label.font = Game.font
		label.font_size = 56
		label.outline_size = 14
		label.pixel_size = 0.006
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.modulate = Color("#ffe08a") if is_player else Color.WHITE
		label.position.y = 3.3 if mounted else 2.75
		add_child(label)
	if false:      # 头顶不再挂血条：谁伤得重，看他挨了几下
		hp_quad = MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(1.3, 0.1)
		hp_quad.mesh = q
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color("#e03030")
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.billboard_keep_scale = true
		hp_quad.material_override = m
		hp_quad.position.y = 3.0 if mounted else 2.45
		add_child(hp_quad)


func set_weapon(w: String, rebuild := true) -> void:
	if attack_t >= 0.0:
		return
	weapon = w
	far_key = ""
	wp = WEAPONS[w]
	reach = float(wp.reach) + (0.3 if (is_general or is_player) else 0.0) + (0.3 if mounted else 0.0)
	combo_i = 0
	if rebuild:
		model.set_weapon(w)


# 玩家上马 / 下马：重建模型，换回相应的速度与身形
func set_mounted(on: bool) -> bool:
	if on == mounted or dead or attack_t >= 0.0 or link_t >= 0.0:
		return false
	mounted = on
	horse_v = 0.0
	model.queue_free()
	var old_gear: Dictionary = model.gear
	var old_ok: bool = model.shield_ok
	var old_face: Array = model.face
	model = HumanoidScript.new()
	add_child(model)
	model.gear = old_gear
	model.shield_ok = old_ok
	model.face = old_face
	model.face_key = face_key
	model.build(team_color, kind, weapon, gname, mounted, horse_col, str(battle.looks[team]) if battle != null else "")
	move_speed = foot_speed * (horse_mult if on else 1.0)
	body_shape.radius = 0.5 if on else 0.36
	rad = body_shape.radius
	if label != null:
		label.position.y = 3.3 if on else 2.75
	set_weapon(weapon, false)
	return true


# 亲兵按兵种等级得到的加成与专长。k: dao / spear / bow / cav
func apply_troop(k: String, lv: int, route := "a", cul := "") -> void:
	troop_lv = lv
	max_hp *= 1.0 + 0.08 * lv
	dmg *= 1.0 + 0.06 * lv
	var el: Array = DB.CULT_ELITE.get(cul, [])      # 各地的看家兵种：三级起另有加成
	if lv >= 3 and not el.is_empty() and str(el[0]) == k:
		max_hp *= float(el[2])
		dmg *= float(el[3])
		move_speed *= float(el[4])
	if route != "a" and lv >= 3:      # 另两条路线：前两级相同，三级起换一套专长
		if route == "b":
			_apply_alt(k, lv)
		else:
			_apply_c(k, lv)
		lv = 2
	match k:
		"dao":
			if lv >= 1:
				block_p = 0.6
			if lv >= 2:
				block_mult = 0.5
			counter = lv >= 3
			if lv >= 4:
				max_hp *= 1.2
			if lv >= 5:
				block_p = 0.75
				block_firm = true
		"spear":
			if lv >= 1:
				reach += 0.3
			if lv >= 2:
				anti_cav = 1.5
			if lv >= 3:
				atk_time = 0.85
			if lv >= 4:
				dmg *= 1.2
			hit_brk = lv >= 5
		"bow":
			if lv >= 1:
				shot_range += 4.0
			if lv >= 2:
				dmg *= 1.15
			if lv >= 3:
				shot_cd = 0.75
			if lv >= 4:
				shot_range += 4.0
			hit_brk = lv >= 5
		"cav":
			if lv >= 1:
				move_speed *= 1.08
			if lv >= 2:
				charge_mult = 1.5
			if lv >= 3:
				max_hp *= 1.2
			if lv >= 4:
				armor_def = 0.2
			if lv >= 5:
				charge_mult = 1.7
				move_speed *= 1.08
	hp = max_hp
	model.set_rank(troop_lv)


func _apply_c(k: String, lv: int) -> void:
	match k:
		"dao":
			dmg *= 1.15
			hit_brk = true
			if lv >= 4:
				max_hp *= 1.15
			if lv >= 5:
				dmg *= 1.2
		"spear":
			armor_def = maxf(armor_def, 0.15)
			if lv >= 4:
				anti_cav = 1.5
				max_hp *= 1.1
			if lv >= 5:
				armor_def = maxf(armor_def, 0.3)
		"bow":
			shot_cd = 0.8
			move_speed *= 1.08
			if lv >= 4:
				dmg *= 1.15
			if lv >= 5:
				shot_cd = 0.65
		"cav":
			armor_def = maxf(armor_def, 0.2)
			move_speed *= 0.95
			if lv >= 4:
				max_hp *= 1.25
			if lv >= 5:
				charge_mult = 1.7
				armor_def = maxf(armor_def, 0.3)


func _apply_alt(k: String, lv: int) -> void:
	match k:
		"dao":
			move_speed *= 1.1
			dmg *= 1.1
			if lv >= 4:
				dmg *= 1.25
				anti_cav = 1.3
			if lv >= 5:
				max_hp *= 1.15
				atk_time = 0.85
		"spear":
			move_speed *= 1.1
			if lv >= 4:
				reach += 0.3
				atk_time = 0.85
			if lv >= 5:
				max_hp *= 1.2
				dmg *= 1.15
		"bow":
			dmg *= 1.3
			shot_cd = 1.25
			if lv >= 4:
				shot_range += 6.0
			if lv >= 5:
				hit_brk = true
				dmg *= 1.15
		"cav":
			move_speed *= 1.1
			if lv >= 4:
				max_hp *= 1.1
				dmg *= 1.15
			if lv >= 5:
				move_speed *= 1.1
				charge_mult = 1.5


# 玩家换上行囊里的某件兵器
func set_item(id: String, rebuild := true) -> void:
	if attack_t >= 0.0:
		return
	var it: Dictionary = Game.item(id)
	item_id = id
	atk_mult = 1.0 + float(it.get("atk", 0.0))
	var ws: Dictionary = Game.wstats(id)
	w_cut = float(ws.cut)
	w_prc = float(ws.prc)
	w_spd = float(ws.spd)
	if str(it.get("w", "")) == "bow":
		w_prc *= 1.0 + Game.arrow_atk()
	set_weapon(str(it.get("w", "dao")), rebuild)


func is_ranged() -> bool:
	return wp.has("ranged")


func face(dir: Vector3) -> void:
	if dir.length_squared() > 0.0001:
		face_yaw = atan2(-dir.x, -dir.z)


func forward() -> Vector3:
	return Vector3(-sin(rotation.y), 0, -cos(rotation.y))


# 兵器、盾牌冲着哪边：步战就是身子的朝向；你骑在马上时是视角所指（人在鞍上能左右开弓，马头不必对着人）
func aim_dir() -> Vector3:
	if is_player and mounted and not Game.autopilot:
		return Vector3(-sin(battle.yaw), 0, -cos(battle.yaw))
	return forward()


func _physics_process(delta: float) -> void:
	if is_player:
		prev_pos = position
	if dead:
		death_t += delta
		var k := minf(1.0, death_t / 0.45)
		if mounted:
			model.rotation.z = PI / 2 * k      # 连人带马侧翻
			model.position.y = 0.3 * k
		elif death_t < 3.0:
			model.animate(delta, 0.0, "", 0.0, 0.0, false)      # 倒地的动作放完就不再算
		if death_t > 14.0:
			queue_free()
		return
	if (Engine.get_physics_frames() + lod_id) % 20 == 0:      # 影子分级：离得远的只投身体的影子，再远不投
		var sl := 0
		var sd2 := position.distance_squared_to(Sfx.listener)
		if not is_player:
			if battle.crowded:
				sl = 0 if sd2 < 20.0 else (1 if sd2 < 1225.0 else 2)      # 混战时八米内能挤一百多人，全投影的圈子得很小
			else:
				sl = 0 if sd2 < 900.0 else 1
		if sl != shadow_lv:
			shadow_lv = sl
			model.set_shadow_lod(sl)
	# 人特别多时，离你十米开外的兵隔一帧才算一次（一次算两帧的量）：想事、挤人、挪步都省一半；
	# 二十米开外又不在镜头里的，四帧算一次
	sim_k = 1
	off_cam = false
	if battle.sim_lod and not is_player and link_t < 0.0 and jump_y <= 0.0 and jump_v <= 0.0:
		var sd := position.distance_squared_to(Sfx.listener)
		if sd > 16.0:
			var to: Vector3 = position - battle.cam_pos
			var fw: Vector3 = battle.cam_fwd
			off_cam = to.dot(fw) < to.length() * 0.45
			if off_cam or sd > battle.near2:      # 镜头外的四米开外就隔帧算；镜头里的看细算的圈子多大
				sim_k = 4 if ((off_cam and sd > (64.0 if battle.huge else 400.0)) or far) else 2      # 远景里的兵看不出细处：也四帧一算
				if (Engine.get_physics_frames() + lod_id) % sim_k != 0:
					return
				delta *= sim_k
	sim_at = Engine.get_physics_frames()
	if link_t >= 0.0:
		link_t += delta
		var lk := minf(1.0, link_t / link_dur)
		position = link_a.lerp(link_b, lk)
		rotation.y = lerp_angle(rotation.y, face_yaw, minf(1.0, delta * 12.0))
		model.animate(delta, 3.5, "", 0.0, 0.0, false)
		if lk >= 1.0:
			link_t = -1.0
			base_y = link_b.y
			zone = link_zone
		return
	cd -= delta
	dodge_cd -= delta
	invuln -= delta
	block_t -= delta
	block_cd -= delta
	var desired := Vector3.ZERO
	if battle.over and not fleeing:
		blocking = false
	elif is_player and not Game.autopilot:
		desired = _player_input()
	else:
		desired = _ai(delta)
	stagger_t -= delta
	if guard_at >= 0.0:
		guard_at -= delta
		if guard_at < 0.0 and attack_t < 0.0 and stagger_t <= 0.0 and not dead:
			block_t = 0.55
			block_age = 0.5
	block_age = block_age + delta if blocking else 0.0
	if attack_t >= 0.0:
		if is_player and holding and not hit_done and attack_t + delta >= windup * 0.94:
			attack_t = windup * 0.94      # 蓄势不发
			hold_t += delta
			if hold_t > 1.8:
				holding = false
		elif hitstop > 0.0:
			hitstop -= delta
		else:
			attack_t += delta
		if not hit_done and attack_t >= windup:
			hit_done = true
			_do_hit()
		if attack_t >= swing:
			attack_t = -1.0
			combo_idle = 0.0
		elif not is_player or cur_move == "spin" or cur_move == "sweep":
			desired *= 0.25      # 出招时脚下放慢
	else:
		combo_idle += delta
		if combo_idle > 0.75:
			combo_i = 0
	# 城内被房屋挡住时，横向绕一下
	if zone == 2 and not (is_player and not Game.autopilot):
		if side_t > 0.0:
			side_t -= delta
			desired = side_dir * move_speed
		elif desired.length() > 1.0 and get_real_velocity().length() < 0.5:
			stuck_t += delta
			if stuck_t > 0.35:
				stuck_t = 0.0
				side_t = 0.8
				var want := -1.0 if position.x > 0.0 else 1.0     # 朝中央大街绕
				side_dir = Vector3(want, 0, 0) if absf(desired.z) > absf(desired.x) else Vector3(0, 0, 1.0 if randf() < 0.5 else -1.0)
		else:
			stuck_t = 0.0
	# 城外（门前、桥头、瓮城里）迎头顶住走不动：各往自己的右前方让一步，错开身位
	if battle.siege and zone == 0 and attack_t < 0.0 and not (is_player and not Game.autopilot):
		if side_t > 0.0:
			side_t -= delta
			desired = side_dir * move_speed
		elif desired.length() > 1.0 and get_real_velocity().length() < 0.5:
			stuck_t += delta
			if stuck_t > 0.5:
				stuck_t = 0.0
				side_t = 0.55
				var dn := desired.normalized()
				side_dir = (Vector3(-dn.z, 0, dn.x) * 0.8 + dn * 0.6).normalized()
		else:
			stuck_t = 0.0
	# 野战：被自己人的后背挡住、够不着敌人的，不在后头干站着——往外侧斜着绕，从两翼包上去
	elif battle.open_field and not battle.naval and not formed and not fleeing and attack_t < 0.0 and not mounted and not (is_player and not Game.autopilot):
		if side_t > 0.0:
			side_t -= delta
			desired = side_dir * move_speed
		elif desired.length() > 1.0 and get_real_velocity().length() < 0.6:
			stuck_t += delta
			if stuck_t > 0.45:
				stuck_t = 0.0
				side_t = randf_range(0.9, 1.5)
				var dn2 := desired.normalized()
				var out := 1.0 if get_instance_id() % 2 == 0 else -1.0
				if is_instance_valid(target) and absf(position.x - target.position.x) > 1.5:
					out = signf((position.x - target.position.x) * -dn2.z) if absf(dn2.z) > 0.3 else out
				side_dir = (Vector3(-dn2.z, 0, dn2.x) * out * 0.85 + dn2 * 0.5).normalized()
		else:
			stuck_t = 0.0
	# 被挤进门洞、其实要去别处（云梯、城外）的人：别顶着门洞的侧壁横走，先退出门洞再说
	if battle.siege and zone == 0 and not yard and position.z < -46.4 and position.z > -55.4 and desired.z > -1.0 \
			and absf(position.x) < GX + 0.3 and absf(desired.x) > 1.0 and not (is_player and not Game.autopilot):
		var out := Vector3(clampf(position.x, -GX + 0.7, GX - 0.7), 0, -45.0) - position
		out.y = 0
		desired = out.normalized() * desired.length()
	if mounted:
		desired = _horse_move(desired, delta)
	kb = kb.move_toward(Vector3.ZERO, delta * 32.0)
	velocity = desired + kb
	velocity.y = 0
	if jump_y <= 0.3:
		velocity = battle.crowd_block(self, velocity, delta)
	if sim_k > 1:
		velocity *= sim_k
		move_and_slide()
		velocity /= sim_k
	else:
		move_and_slide()
	if zone != 1:
		base_y = battle.ground_y(position.x, position.z)      # 脚下的地势
	if jump_y > 0.0 or jump_v > 0.0:      # 跃在半空：不被人挡，落地再算
		jump_v -= 15.0 * delta
		jump_y += jump_v * delta
		if jump_y <= 0.0:
			jump_y = 0.0
			jump_v = 0.0
		var air := jump_y > 0.3
		collision_layer = 0 if air else 4
		collision_mask = 2 if air else 3
	# 位置先在局部变量里改完再一次写回：每写一次都要把身上几十个部件的位置标记一遍
	var np := position
	np.y = base_y + jump_y
	if battle.siege:
		np.x = clampf(np.x, -88, 88)
		if np != position:
			position = np
		battle.constrain(self)
		np = position
	elif not fleeing:
		np.x = clampf(np.x, -battle.x_lim, battle.x_lim)
		np.z = clampf(np.z, battle.z_min, battle.z_max)
	if not battle.trees.is_empty() and zone == 0:      # 树干挡人；跳也跳不过去
		np = battle.tree_push(np, 0.75 if mounted else 0.35, 1.0 if get_instance_id() % 2 == 0 else -1.0)
	if np != position:
		position = np
	if not mounted and absf(angle_difference(rotation.y, face_yaw)) > 0.002:
		rotation.y = lerp_angle(rotation.y, face_yaw, minf(1.0, delta * 12.0))
	if mounted:
		bump_t -= delta
		if bump_t <= 0.0 and desired.length() > move_speed * 0.6 and not fleeing:
			bump_t = 0.15
			_trample(desired)
	if is_player and mounted and desired.length() > 2.0:
		hoof_t -= delta
		if hoof_t <= 0.0:
			hoof_t = 0.21
			Sfx.play("gallop", -8.0, 0.15)
	var anim := cur_move if attack_t >= 0.0 else ""
	# 离玩家远的人每三帧才摆一次姿势，人多时省不少开销
	var d2 := position.distance_squared_to(Sfx.listener)
	var lod := 1
	if not is_player:
		if battle.crowded:      # 人多：近处才逐帧摆，镜头背后的最稀
			lod = 1 if d2 < minf(81.0, battle.near2) else (2 if d2 < 324.0 else (3 if d2 < 1225.0 else 5))
			if d2 > 25.0:      # 不在镜头里的（背后、两侧）最稀：混战时你身边大半的人其实不在画面里
				var to: Vector3 = position - battle.cam_pos
				var fw: Vector3 = battle.cam_fwd
				if to.dot(fw) < to.length() * 0.45:
					lod = 6
		else:
			lod = 1 if d2 < 400.0 else (2 if d2 < 1600.0 else 3)
	if sim_k > 1:      # 隔帧算的兵：动作的间隔取整倍数，时间按实际隔了几帧补；看不见的每半秒才摆一次
		if off_cam:
			lod = 20
		lod = ((lod + sim_k - 1) / sim_k) * sim_k
	if far:
		pass
	elif lod == 1 or (Engine.get_physics_frames() + lod_id) % lod == 0:
		model.animate(delta / sim_k * lod, desired.length(), anim, attack_t / swing if attack_t >= 0.0 else 0.0, windup / swing, blocking)


# 马不是人：起步、收缰都要时间，跑得越快越转不过弯；想掉头得兜个圈子。
# 你骑马时：前后是催马、收缰（收到停住再按就是倒退），左右是拨转马头；兵器朝视角所指的方向挥，不必马头对着人。
func _horse_move(want: Vector3, delta: float) -> Vector3:
	var top := move_speed
	var tgt := 0.0
	var coast := false
	var turn := 0.0      # -1..1，正 = 往左拨
	var rv := get_real_velocity().length()
	if absf(horse_v) > rv + 2.5:      # 撞上人墙、城墙：速度没了
		horse_v = signf(horse_v) * (rv + 2.5)
	if stagger_t > 0.0 or (battle.over and not fleeing):
		tgt = 0.0
	elif is_player and not Game.autopilot:
		if sprinting:
			top *= 1.35
		turn = -ride_in.x
		if ride_in.y > 0.05:
			tgt = top * ride_in.y
		elif ride_in.y < -0.05:
			tgt = 0.0 if horse_v > 0.6 else top * 0.22 * ride_in.y      # 先收住，再倒退
		else:
			coast = true      # 松开缰绳：慢慢缓下来
	else:
		var sp := want.length()
		var wyaw := face_yaw
		if sp > 0.3:
			wyaw = atan2(-want.x, -want.z)
		var diff := wrapf(wyaw - rotation.y, -PI, PI)
		turn = clampf(diff * 3.0, -1.0, 1.0)
		tgt = sp * clampf(cos(diff), 0.3, 1.0)
		if sp > 0.3 and absf(diff) > 1.6:
			tgt = maxf(tgt, sp * 0.45)      # 要去的地方在身后：带着速度兜回去
	var frac := clampf(absf(horse_v) / maxf(top, 0.1), 0.0, 1.0)
	rotation.y += turn * lerpf(2.4, 1.05, frac) * delta      # 慢时灵活，全速时一秒只转得过六十度
	var speeding: bool = absf(horse_v) < 0.1 or (absf(tgt) > absf(horse_v) and signf(tgt) == signf(horse_v))
	horse_v = move_toward(horse_v, tgt, (1.8 if coast else (4.5 if speeding else 9.0)) * delta)
	face_yaw = rotation.y
	return forward() * horse_v


# 战马带着速度撞进人堆：撞得人踉跄后退；撞上端平的长枪，吃亏的是马
func _trample(mv: Vector3) -> void:
	var f := mv.normalized()
	var sp := mv.length()
	for e in battle.units[1 - team]:
		if e.dead or e.mounted or e.zone != zone:
			continue
		var to: Vector3 = e.position - position
		to.y = 0
		var d := to.length()
		if d > 1.7 or d < 0.01 or f.dot(to / d) < 0.35:
			continue
		var braced: bool = (e.weapon == "spear" or e.weapon == "ji") and e.stagger_t <= 0.0 and e.forward().dot(-f) > 0.4
		if braced:
			horse_hp -= 18.0 + sp * 3.0 * e.anti_cav
			Sfx.play_at("hit", position, -2.0)
			if horse_hp <= 0.0:
				_unhorse(e)
				return
		e.take_damage(4.0 + sp * 1.3, self, position, false, 10.0)
		if not e.dead:
			e.stagger(0.7)
		kb = -f * 4.0      # 撞上人，马也顿一下
		bump_t = 0.6
		return


# 马倒了：人摔下来，步战
func _unhorse(from) -> void:
	if not mounted or dead:
		return
	attack_t = -1.0
	holding = false
	horse_hp = 0.0
	var at := position
	var ry := rotation.y
	if not set_mounted(false):
		return
	battle.drop_horse(at, ry, horse_col, team)
	stagger(1.1)
	invuln = 0.5
	if is_player:
		battle.horse_prop = null
		battle._msg(Lang.t("你的战马倒下了！"))
	elif from == battle.player:
		battle._feed(Lang.t("战马被你击倒，骑手落地"), Color("#b8e6a0"))


# ───────────── AI ─────────────

func _ai(delta: float) -> Vector3:
	if fleeing:
		var d := Vector3(0, 0, 1.0 if team == 0 else -1.0)
		face(d)
		blocking = false
		flee_t += delta
		if absf(position.z) > battle.z_max + (5.0 if battle.naval else 16.0) or ((battle.siege or battle.palace) and flee_t > 3.0):   # 逃出战场：隐藏但仍算幸存
			if not battle.over:      # 仗还在打：这人逃出去了，不再算在场上
				battle.on_flee(self)
				return Vector3.ZERO
			visible = false
			set_physics_process(false)
		return d * move_speed * 1.35
	think -= delta
	if think <= 0.0:
		think = randf_range(0.35, 0.6)
		press = battle.press_at(self) if (battle.open_field and not is_general and not mounted and not in_squad) else 0.0
		if not (los_hold > 0.0 and target != null and is_instance_valid(target) and not target.dead):
			target = battle.nearest_enemy(self)
			los_cd = 0.0
			if target == null:
				think *= 2.0      # 眼下没有够得着的敌人：不必这么勤地重找
			elif position.distance_squared_to(target.position) > 1600.0:
				think *= 3.0      # 敌人还在四十米开外：更不必
	var has_t: bool = target != null and is_instance_valid(target) and not target.dead
	var td := INF
	if has_t:
		td = position.distance_to(target.position)
	blocking = block_t > 0.0 and attack_t < 0.0 and stagger_t <= 0.0
	if stagger_t > 0.0:
		return Vector3.ZERO
	if in_squad and is_instance_valid(battle.player) and not battle.player.dead and battle.player.zone == zone:
		var ord: int = battle.order_for(self)
		if ord == 1:
			var dp: Vector3 = battle.moat_route(position, battle.player.position) - position
			dp.y = 0
			if (battle.player.position - position).length() > 5.0 and td > (26.0 if is_ranged() else 5.0):
				face(dp)
				return dp.normalized() * move_speed * 1.2
		elif ord == 2:
			if not has_t or (not is_ranged() and target.position.distance_to(hold_pos) > 7.0):
				var dh := hold_pos - position
				if dh.length() > 1.0:
					face(dh)
					return dh.normalized() * move_speed
				return Vector3.ZERO
	if formed:
		if not battle.form_on[team]:
			formed = false
		else:
			# 列阵而进：弓手进了射程就地放箭，步卒十来米、骑兵三十米开外才散阵冲锋
			var eng := (27.0 + shot_range) if is_ranged() else (32.0 if mounted else 11.0)
			if battle.form_hit[team] and not is_ranged():      # 前头已经打起来了：后排一排接一排压上去，不站着看
				eng += (battle.clock - battle.form_hit_t) * 4.0
			if not has_t or td > eng:
				return _form_move()
			if not is_ranged():
				formed = false
				battle.form_broke(team)
	if has_t and battle.siege and target.zone != zone and not is_ranged():
		has_t = false
	if not has_t:
		return _siege_move() if battle.siege else Vector3.ZERO
	var to: Vector3 = target.position - position
	to.y = 0
	face(to)
	var mv_to := to      # 实际迈步的方向：隔着护城河时先奔桥
	if (battle.moat and zone == 0 and not is_ranged()) or (battle.siege and zone == 2):
		mv_to = battle.moat_route(position, target.position) - position
		mv_to.y = 0
	if is_ranged():
		var srange := (36.0 if zone == 1 else 27.0) + shot_range
		los_hold -= delta
		if td <= srange:
			# 放箭前先看箭路：被墙、屋、树干挡着就不白射——换个射得着的，没有就挪个位置
			los_cd -= delta
			if los_cd <= 0.0 and attack_t < 0.0:
				los_cd = randf_range(0.35, 0.55)
				los_block = battle.archer_los and battle.shot_blocked(self, target)
				if los_block:
					var alt = battle.clear_target(self, srange)
					if alt != null:
						target = alt
						los_block = false
						los_hold = 2.5
						face(target.position - position)
			if not los_block:
				if cd <= 0.0 and attack_t < 0.0:
					start_attack("shoot")
				return Vector3.ZERO
			if attack_t >= 0.0 or zone == 1:
				return Vector3.ZERO
			if battle.siege:
				return _siege_move() if target.zone != zone else mv_to.normalized() * move_speed
			# 野地里：斜着往前绕，让开挡路的树
			return mv_to.normalized().rotated(Vector3.UP, 0.95 if get_instance_id() % 2 == 0 else -0.95) * move_speed
		los_block = false
		return mv_to.normalized() * move_speed
	# 刀盾兵见对手起手，有几分机会举盾
	if td < 4.5 and block_cd <= 0.0 and attack_t < 0.0 and stagger_t <= 0.0 \
			and target.attack_t >= 0.0 and not target.hit_done:
		block_cd = 1.6
		model.block_kind = int({"chop": 1, "slash_r": 2, "sweep": 2, "slash_l": 3, "upper": 4, "thrust": 4, "dash": 4}.get(str(target.cur_move), 0))
		var bp := block_p if weapon == "dao" else block_p * 0.45      # 有盾的挡得勤，拿兵器招架的少些
		if is_general:
			bp = 0.3 + war * 0.004
		if randf() < bp:
			block_t = 0.8
			block_age = 0.5
	if td <= reach:
		if cd <= 0.0 and attack_t < 0.0 and not blocking:
			start_attack(["slash_r", "slash_l", "chop", "thrust"][randi() % 4] if weapon != "spear" else ("thrust" if randf() < 0.75 else "chop"))
		return -mv_to.normalized() * press if press > 0.0 else Vector3.ZERO
	return mv_to.normalized() * move_speed * (0.5 if blocking else 1.0)


# 跟着阵线走：阵线往前推多快就走多快，再补上自己离位置差的那一截
func _form_move() -> Vector3:
	var adv: Vector3 = battle.form_dir(team)
	var d: Vector3 = battle.slot_pos(self) - position
	d.y = 0
	var v := d * 1.6
	if battle.form_go[team]:
		v += adv * battle.MARCH
	var top := move_speed * 1.1
	if v.length() > top:
		v = v.normalized() * top
	face(adv if d.length() < 2.0 else v)
	if v.length() < 0.25:
		return Vector3.ZERO
	return v


# ───────────── 攻城：登城、破门、入巷 ─────────────

func place(pos: Vector3, z: int) -> void:
	position = pos
	base_y = pos.y
	zone = z
	reset_physics_interpolation()      # 是挪过去的，不是走过去的：别补出一段滑行


func start_link(a: Vector3, bb: Vector3, dur: float, z_after: int) -> void:
	link_a = a
	link_b = bb
	link_dur = dur
	link_zone = z_after
	link_t = 0.0
	attack_t = -1.0
	blocking = false
	var d := bb - a
	d.y = 0
	face(d)


func _goto(p: Vector3, sp := 1.0) -> Vector3:
	if (p - position).length() < 0.6:
		return Vector3.ZERO
	var d: Vector3 = battle.moat_route(position, p) - position
	d.y = 0
	if d.length() < 0.6:
		return Vector3.ZERO
	face(d)
	return d.normalized() * move_speed * sp


# 进城门：城外先奔门前（认桥），进了门洞就照直走
func _gate_in(sp := 1.0) -> Vector3:
	if position.z > -44.4:
		if absf(position.x) > GX + 2.5 and absf(position.x) < GX + 9.4 and position.z < -43.2:      # 贴在门阙墩台跟前：先让出墩台外沿，别顶着墩台横蹭
			return _goto_raw(Vector3(signf(position.x) * (GX + 1.9), 0, -43.6), sp)
		return _goto(Vector3(clampf(position.x, -GX + 0.7, GX - 0.7), 0, -45.2), sp)
	return _goto_raw(battle.gate_path(position, siege_x, true), sp)


func jump() -> void:
	jump_v = 6.4 if mounted else 5.6
	Sfx.play_at("step", position, -4.0)


func _goto_raw(p: Vector3, sp := 1.0) -> Vector3:      # 不绕路，直奔那一点
	var d := p - position
	d.y = 0
	if d.length() < 0.5:
		return Vector3.ZERO
	face(d)
	return d.normalized() * move_speed * sp


# 眼前没有够得着的敌人时，按所在区域推进
func _siege_move() -> Vector3:
	var bt = battle
	if zone == 1:
		# 守军：敌人进了城、城头已无敌，且城外没人了或城门已破——下城打巷战
		if team == 0 or (bt.enemy_in_zone(team, 2) and not bt.enemy_in_zone(team, 1) and (bt.breached() or not bt.enemy_in_zone(team, 0))):
			var st = bt.nearest_link(self, "stairs")
			if position.distance_to(st.a) < 1.2:
				start_link(st.a, st.b, float(st.t), 2)
				return Vector3.ZERO
			return _goto(st.a)
		return Vector3.ZERO
	if zone == 2:
		if team == 0:
			return _goto(Vector3(siege_x * 1.8, 0, bt.CITY_Z + 15.0))
		if bt.breached() and bt.enemy_in_zone(team, 0) and not bt.enemy_in_zone(team, 2) and not bt.enemy_in_zone(team, 1):
			return _goto_raw(bt.gate_path(position, siege_x, false))
		# 城门关着出不去：后援顺马道上城头，别在街上干站着
		if to_wall and not mounted and not bt.gate_open and bt.wall_men < 46 and bt.enemy_in_zone(team, 0) and not bt.enemy_in_zone(team, 2):
			var up = bt.nearest_link(self, "stairs", false, true)
			if position.distance_to(up.b) < 1.3:
				to_wall = false
				start_link(up.b, up.a, float(up.t), 1)
				return Vector3.ZERO
			return _goto(up.b)
		return Vector3.ZERO
	# 城外
	if team == 1 and bt.breached() and not bt.enemy_in_zone(team, 0):
		return _gate_in(1.15)
	if team == 0:
		# 两道门都破了：骑兵和一半步兵走城门；门洞里挤满了人，后面的步兵就改走云梯
		if bt.breached() and (mounted or (siege_role >= 2 and not (bt.jam[0] and not yard and position.z > -43.0))):
			return _gate_in(1.15)
		if (mounted or siege_role == 3) and not bt.breached():
			# 撞门的一队：外门破了就进瓮城撞内门
			var gp := Vector3(siege_x, 0, -45.7) if not bt.gate_open else Vector3(siege_x, 0, bt.YARD_Z + 1.3)
			if position.distance_to(gp) < 1.3:
				face(Vector3(0, 0, -1))
				if cd <= 0.0 and attack_t < 0.0:
					start_attack("")
				return Vector3.ZERO
			if bt.gate_open and (bt.jam[0] and not yard and not mounted and position.z > -43.0):
				pass      # 瓮城里已经挤满了：这一拨先去登城
			elif bt.gate_open:
				return _gate_in() if position.z > -46.0 or absf(position.x - siege_x) > 0.9 else _goto_raw(gp)
			else:
				return _goto(gp)
		if yard:      # 困在瓮城里的步兵：帮着撞内门
			return _goto_raw(Vector3(siege_x, 0, bt.YARD_Z + 1.3)) if not bt.gate2_open else _gate_in()
		if mounted:
			return Vector3.ZERO
		var ld = bt.ladder_for(self)
		if position.distance_to(ld.a) < 1.3:
			bt.raise_ladder(ld)
			start_link(ld.a, ld.b, float(ld.t), 1)
			return Vector3.ZERO
		return _goto(ld.a, 1.1)
	if not mounted:
		var back = bt.nearest_link(self, "ladder", true)
		if back != null:
			if position.distance_to(back.a) < 1.3:
				start_link(back.a, back.b, float(back.t), 1)
				return Vector3.ZERO
			return _goto(back.a)
	return Vector3.ZERO


# ───────────── 玩家 ─────────────

func _player_input() -> Vector3:
	var yaw: float = battle.yaw
	var f := Vector3(-sin(yaw), 0, -cos(yaw))
	var r := Vector3(cos(yaw), 0, -sin(yaw))
	var mv := Vector3.ZERO
	if Input.is_physical_key_pressed(KEY_W):
		mv += f
	if Input.is_physical_key_pressed(KEY_S):
		mv -= f
	if Input.is_physical_key_pressed(KEY_D):
		mv += r
	if Input.is_physical_key_pressed(KEY_A):
		mv -= r
	var js: Vector2 = Game.joy_stick(0)
	mv += r * js.x - f * js.y
	ride_in = Vector2(clampf(float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)) + js.x, -1.0, 1.0),
		clampf(float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S)) - js.y, -1.0, 1.0))
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	var want_block := (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT)) or Input.is_physical_key_pressed(KEY_K) \
		or Game.joy_trigger(JOY_AXIS_TRIGGER_LEFT) or Game.joy_btn([JOY_BUTTON_LEFT_SHOULDER])
	var want_attack := (captured and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)) or Input.is_physical_key_pressed(KEY_J) \
		or Game.joy_trigger(JOY_AXIS_TRIGGER_RIGHT) or Game.joy_btn([JOY_BUTTON_RIGHT_SHOULDER])
	if want_block and attack_t >= 0.0 and not hit_done:      # 蓄势时按格挡：收招（虚晃）
		attack_t = -1.0
		holding = false
		cd = 0.12
	blocking = want_block and attack_t < 0.0 and stagger_t <= 0.0
	if not want_attack:
		holding = false
	sprinting = Input.is_physical_key_pressed(KEY_SHIFT) or Game.joy_btn([JOY_BUTTON_LEFT_STICK])
	var want_jump := Input.is_physical_key_pressed(KEY_SPACE) or Game.joy_btn([JOY_BUTTON_A])
	if want_jump and not jump_prev and jump_y <= 0.0 and stagger_t <= 0.0:
		jump()
	jump_prev = want_jump
	var sp := move_speed
	if sprinting:
		sp *= 1.35
	if blocking:
		sp *= 0.45
	if mv.length() > 1.0:
		mv = mv.normalized()
	if mv.length() > 0.05:
		face(mv)
		last_mv = mv.normalized()
	if blocking or attack_t >= 0.0:
		face(f)
	if not blocking and attack_t < 0.0 and cd <= 0.0 and stagger_t <= 0.0:
		if want_attack and not atk_prev:
			start_attack(_pick_player_move(mv.dot(f), mv.dot(r)))
			holding = true
			hold_t = 0.0
	atk_prev = want_attack
	if battle.siege and mv.length() > 0.3 and attack_t < 0.0:
		battle.try_link(self, mv)
	return mv * sp


# 四个方向的出手：按下攻击键的那一瞬，视角（鼠标 / 右摇杆）正往哪边带，兵器就从哪边来——
# 往右带 = 自右向左斩，往左带 = 自左向右斩，往上带 = 当头劈下，往下带 = 突刺。
# 视角没动就看脚下：推着左右 = 横斩，后退 = 下劈，前进 = 突刺；都没有，就用上一招的方向。
func _pick_player_move(fz: float, rx: float) -> String:
	if is_ranged():
		return "shoot"
	var la: Vector2 = battle.look_acc
	var pick := ""
	if la.length() > 5.0:
		if absf(la.x) >= absf(la.y):
			pick = "slash_r" if la.x > 0.0 else "slash_l"
		else:
			pick = "chop" if la.y < 0.0 else "thrust"
	elif absf(rx) > 0.35 and absf(rx) >= absf(fz):
		pick = "slash_r" if rx > 0.0 else "slash_l"
	elif fz < -0.35:
		pick = "chop"
	elif fz > 0.35:
		pick = "thrust"
	if pick == "":
		pick = last_pick if last_pick != "" else ("thrust" if weapon == "spear" else "slash_r")
	last_pick = pick
	return pick


func start_attack(move_name: String) -> void:
	if dead or attack_t >= 0.0 or cd > 0.0:
		return
	finisher = false
	if move_name == "":
		var combo: Array = wp.combo
		if is_player:
			move_name = combo[combo_i % combo.size()]
			combo_i += 1
			finisher = combo.size() > 1 and combo_i % combo.size() == 0
		else:
			move_name = combo[randi() % combo.size()]
	if is_player and not Game.autopilot and MOVES[move_name].has("shot") and ammo <= 0:
		battle._msg(Lang.t("箭已用尽——换兵器吧"))
		cd = 0.4
		return
	cur_move = move_name
	move = MOVES[move_name]
	# AI 出招更慢，留给玩家反应的时间
	var tm: float = float(wp.speed) * (1.0 if is_player else (1.5 if is_general else 1.8)) * atk_time
	if is_player and item_id != "":
		tm = 100.0 / w_spd * atk_time      # 玩家的出手快慢看手里这件兵器
	if is_player:
		tm /= 1.0 + Game.sk("master") * 0.02
	windup = float(move.w) * tm
	swing = float(move.s) * tm
	attack_t = 0.0
	hit_done = false
	charge = mounted and not move.has("shot") and velocity.length() > move_speed * 0.7
	if not move.has("shot"):
		Sfx.play_at("swing_heavy" if move.has("brk") else "swing", position, 0.0 if is_player else -5.0)
	cd = swing + 0.06 if is_player else swing + randf_range(0.7, 1.5)
	if move.has("shot") and not is_player:
		cd = swing + randf_range(1.2, 2.2) * shot_cd
	if is_player and not Game.autopilot:
		rotation.y = atan2(sin(battle.yaw), cos(battle.yaw))
		face_yaw = rotation.y
	elif not is_player and not move.has("shot") and target != null and is_instance_valid(target):
		target.incoming(self, move_name, windup)


# 对手冲着我起手了：转过来对着他；看准了的，掐着他落刀的那一下把兵器架到来路上（劈来横架、左右来竖挡、刺来拨开）
func incoming(from, mv: String, t_hit: float) -> void:
	if dead or is_player or fleeing or mounted or is_ranged() or stagger_t > 0.0 or attack_t >= 0.0 or link_t >= 0.0:
		return
	if position.distance_squared_to(from.position) > 20.25 or (battle.siege and from.zone != zone):
		return
	target = from
	think = maxf(think, t_hit + 0.3)
	model.block_kind = int({"chop": 1, "slash_r": 2, "sweep": 2, "slash_l": 3, "upper": 4, "thrust": 4, "dash": 4}.get(mv, 0))
	if block_cd > 0.0:
		return
	block_cd = 1.6
	var bp := block_p if weapon == "dao" else block_p * 0.45
	if is_general:
		bp = 0.3 + war * 0.004
	if randf() < bp:
		guard_at = maxf(0.0, t_hit - 0.2)


func dodge() -> void:
	if dead or dodge_cd > 0.0:
		return
	var d := last_mv
	if d == Vector3.ZERO:
		d = -forward()
	kb = d * 17.0
	invuln = 0.35
	dodge_cd = 0.9
	face(d)
	model.roll()


func _do_hit() -> void:
	var power: float = dmg * float(wp.dmg) * float(move.d) * atk_mult
	if is_player:
		if item_id != "":      # 斩还是刺，各算各的伤害
			var stat := w_prc if ["thrust", "shoot", "power_shot"].has(cur_move) else w_cut
			power = dmg * stat / 30.0 * float(move.d)
		power *= 1.0 + minf(hold_t, 0.5) * 0.5      # 蓄势半秒，多两成五的力道
		hold_t = 0.0
		holding = false
	var brk: bool = move.has("brk") or hit_brk
	# 攻方在城门前出手：砍门
	if battle.siege and team == 0 and zone == 0 and absf(position.x) < GX + 1.9 and forward().z < -0.3:
		var gpw: float = power * (1.0 + Game.sk("engineer") * 0.1) if team == battle.pteam else power
		if not battle.gate_open and position.z < -43.0 and position.z > -47.5:
			battle.hit_gate(gpw)
		elif battle.gate_open and not battle.gate2_open and position.z < battle.YARD_Z + 3.5:
			battle.hit_gate(gpw, true)
	if move.has("shot"):
		_shoot(power, brk)
		return
	var fwd := aim_dir()
	var r: float = reach + float(move.r) + 0.4
	var kbf: float = float(move.kb)
	# 一击只中一人：先看盯着的那个，够不着再找兵器扫得到的最近一个
	var hit = null
	if not is_player and target != null and is_instance_valid(target) and not target.dead and position.distance_to(target.position) < r + 0.2:
		hit = target
	else:
		var best := INF
		for e in battle.units[1 - team]:
			if e.dead:
				continue
			var to: Vector3 = e.position - position
			var d := to.length()
			if d < r and d < best and (d < 0.9 or fwd.dot(to / d) > float(move.arc)):
				best = d
				hit = e
	if hit == null:
		return
	# 速度加成：迎着对手冲过去的一击更重，边退边打的轻
	var dir: Vector3 = hit.position - position
	dir.y = 0
	var rel: float = (velocity - hit.velocity).dot(dir.normalized()) if dir.length() > 0.01 else 0.0
	var sp_mult := clampf(1.0 + rel * 0.045, 0.75, 1.8)
	if charge and rel > 2.5:
		sp_mult *= charge_mult
		kbf *= 1.6
	if is_player and absf(sp_mult - 1.0) > 0.08:
		battle.hit_note = Lang.t("　速度 %+d%%") % roundi((sp_mult - 1.0) * 100.0)
	hit.take_damage(power * sp_mult * randf_range(0.9, 1.1) * (anti_cav if hit.mounted else 1.0), self, position, brk, kbf)


func _shoot(power: float, brk: bool) -> void:
	var origin := position + Vector3(0, 1.95 if mounted else 1.45, 0) + forward() * (0.9 if mounted else 0.5)
	var aim := origin + forward() * 40.0
	var tgt = target
	if is_player and not Game.autopilot:
		tgt = battle.player_aim()
		if tgt == null:      # 没有贴近准星的目标：箭朝准星所指飞去
			aim = battle.aim_point()
			var da := origin.distance_to(aim) / ARROW_SPEED
			aim.y += 0.5 * ARROW_G * da * da
	if tgt != null and is_instance_valid(tgt) and not tgt.dead:
		var d := origin.distance_to(tgt.position)
		var t := d / ARROW_SPEED
		aim = tgt.position + tgt.velocity * t * 0.6 + Vector3(0, 1.15 + 0.5 * ARROW_G * t * t, 0)
	var dir := (aim - origin).normalized()
	if not is_player:
		dir = dir.rotated(Vector3.UP, randf_range(-0.045, 0.045))
	if is_player:
		ammo = maxi(0, ammo - 1)
		power *= (1.0 + Game.sk("draw") * 0.08) / (1.0 + Game.sk("strike") * 0.06)
	battle.spawn_arrow(origin, dir * ARROW_SPEED, power, team, self, brk)
	Sfx.play_at("bow", position, 0.0 if is_player else -4.0)


func take_damage(amount: float, from, from_pos: Vector3, brk := false, kbf := 4.0) -> void:
	if dead or invuln > 0.0:
		return
	var to := from_pos - position
	to.y = 0
	var dir := to.normalized() if to.length() > 0.01 else Vector3.FORWARD
	var blocked := false
	var parried := false
	var melee: bool = from != null and is_instance_valid(from) and not from.is_ranged() and from.position.distance_to(position) < 4.5
	var fw0 := forward()
	model.hit_front = 1.0 if fw0.dot(dir) > -0.2 else -1.0      # 从哪边挨的：定受击时身子往哪儿倒
	model.hit_side = clampf((fw0.x * dir.z - fw0.z * dir.x) * 1.6, -1.0, 1.0)
	if blocking and aim_dir().dot(dir) > 0.2:
		if brk and not block_firm:
			block_t = 0.0
			blocking = false
			cd = maxf(cd, 0.7)      # 被破防，硬直
		else:
			blocked = true
			amount *= (shield_blk if (is_player and model.has_shield) else float(wp.block)) * block_mult
			if is_player:
				amount *= 1.0 - Game.sk("shield") * 0.08
			kbf *= 0.3
			if is_player and block_age < 0.28 and from != null and is_instance_valid(from) and not from.is_ranged() \
					and from.position.distance_to(position) < 5.0:
				amount = 0.0      # 完美招架：对手被震开，露出破绽
				parried = true
				from.stagger(0.9)
				cd = 0.0
			if counter:
				cd = 0.0      # 先登：挡住就还手
				block_t = 0.0
			if melee and not parried:
				if not from.is_player:      # 兵器被挡住弹回去：这一招到此为止，手被震得扬起
					from.attack_t = -1.0
					from.cd = maxf(from.cd, 0.55)
					from.model.recoil = 1.0
				if not is_player and not is_general:      # 挡住了就抢着还一手：一来一往
					cd = minf(cd, 0.3)
	if mounted and horse_hp > 0.0 and not blocked and randf() < 0.3:
		# 这一下落在马身上
		horse_hp -= amount
		Sfx.play_at("hit", position, 0.0 if (is_player or from == battle.player) else -4.0)
		battle.last_hit_t = battle.clock
		if horse_hp <= 0.0:
			_unhorse(from)
		elif from == battle.player:
			battle._feed(Lang.t("击中战马　%d") % roundi(amount), Color("#cfd6e0"))
		return
	if is_player and not arm.is_empty():
		# 打在哪儿算哪儿的甲：头一成五、腿两成五、其余在身上；没护住的头挨得更重
		var roll := randf()
		var av: float = float(arm.head) if roll < 0.15 else (float(arm.legs) if roll < 0.4 else float(arm.body))
		amount *= (1.0 - av / (av + 60.0)) * (1.25 if roll < 0.15 else 1.0)
	else:
		amount *= 1.0 - armor_def
		if not blocked:
			var roll2 := randf()
			if roll2 < 0.12:
				amount *= 1.6
				if from == battle.player:
					battle.hit_note = Lang.t("　头部！") + battle.hit_note
			elif roll2 < 0.35:
				amount *= 0.85
	var heavy: bool = not blocked and amount > max_hp * 0.3      # 一记重的：全身晃一下
	hp -= amount
	if hp > 0.0 and heavy and not is_player:
		model.hit_react(amount > max_hp * 0.5)
	Sfx.play_at("clang" if blocked else "hit", position, 2.0 if (is_player or from == battle.player) else -3.0)
	battle.last_hit_t = battle.clock
	battle.fx_hit(self, from, amount, blocked, parried)
	kb -= dir * kbf * (0.5 if (is_general or is_player) else 1.0)
	if not is_player and not is_general and not blocked and attack_t >= 0.0 and not hit_done:
		attack_t = -1.0            # 小兵挨打会被打断出招
		cd = maxf(cd, 0.4)
	model.flash()
	if hp_quad != null:
		hp_quad.scale.x = clampf(hp / max_hp, 0.02, 1.0)
	if hp <= 0.0:
		dead = true
		if far:      # 远景里的兵倒下：换回真人来演倒地
			far = false
			model.visible = true
		blocking = false
		collision_layer = 0
		collision_mask = 0
		if label != null:
			label.visible = false
		if hp_quad != null:
			hp_quad.visible = false
		Sfx.play_at("die", position, -2.0)
		if melee and not mounted and not is_player and to.length() > 0.01:      # 被近身击杀：转过来对着那一刀，中招僵一下再倒
			face(to)
			kb *= 0.3
			model.death_hold = 0.3
			# 怎么挨的就怎么倒：被刺中的先僵在枪尖上，被横斩的身子让那一刀带得拧过去，被当头劈中的立时就倒
			var how := str(from.cur_move)
			if how == "thrust" or how == "dash":
				model.death_hold = 0.45
				if not from.is_player:
					from.hitstop = 0.3
			elif how == "slash_r" or how == "sweep":
				face_yaw += 0.9
				model.death_hold = 0.16
				if not from.is_player:
					from.hitstop = 0.1
			elif how == "slash_l":
				face_yaw -= 0.9
				model.death_hold = 0.16
				if not from.is_player:
					from.hitstop = 0.1
			elif how == "chop":
				model.death_hold = 0.1
				if not from.is_player:
					from.hitstop = 0.14
			rotation.y = face_yaw
		model.die()
		if not is_player:      # 倒下的人只留身体的影子
			shadow_lv = 1
			model.set_shadow_lod(1)
		battle.on_death(self, from)


# 被震开 / 打出硬直：一时出不了招，也举不起挡
func stagger(t: float) -> void:
	if dead:
		return
	stagger_t = maxf(stagger_t, t)
	attack_t = -1.0
	holding = false
	blocking = false
	block_t = 0.0
	cd = maxf(cd, t)
	model.flinch = 1.0
