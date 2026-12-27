extends Node3D
# 3D 战场：按兵力比例生成两军，玩家以第三人称亲自上阵。
# 队伍 0 = 攻方（+Z 一侧），队伍 1 = 守方（-Z 一侧，攻城战时背靠城墙）。

const FighterScript = preload("res://scripts/Fighter.gd")
const HumanoidScript = preload("res://scripts/Humanoid.gd")
const CrowdScript = preload("res://scripts/Crowd.gd")
static var FIELD_TOTAL := 640      # 场上两军合计至多这么多人；各方上场多少，按投入的总兵力分
const PALACE_CAP := 40        # 殿内每一方一次至多上这么多人
const FIELD_MIN := 100         # 兵再少的一方，场上也至少站这么多（人不够就全上）

var b: Dictionary
var world: Node3D
var units := [[], []]
var initial := [0, 0]
var troops := [0, 0]
var had_gens := [false, false]
var gens_alive := [0, 0]
var names := ["", ""]
var colors := [Color.WHITE, Color.WHITE]
var scale_troops := 1.0
var pool := [0, 0]            # 还没上场的人：场上有人倒下就补上来
var field_cap := [0, 0]
var next_roster := 0
var ridx: Array = []            # 能上阵的随军在名册里的位置
var look_acc := Vector2.ZERO    # 视角最近往哪边带（决定出手方向）
var hit_note := ""            # 这一击附带的说明（速度加成、打在头上）
var spectating := false       # 你倒下了，战斗还在继续
var spec = null
var dir_arrow: Polygon2D
var sun: DirectionalLight3D
var cam_pos := Vector3.ZERO      # 镜头的位置和朝向，每个物理帧记一次，给士兵判断自己在不在画面里
var cam_fwd := Vector3.FORWARD
var huge := false             # 五百人以上：镜头外的兵算得更稀
var sim_lod := false          # 人特别多：远处的兵隔帧才算
var crowded := false          # 场上人多：远处的人动作更新得更稀，物理帧也放慢些
var z_min := -68.0
var player = null
var pteam := 0
var cam: Camera3D
var cam_target := Vector3.ZERO
var yaw := 0.0
var pitch := 0.32
var cam_dist := 4.8
var shake := 0.0
var fx_pool: Array = []
var fx_i := 0
var feed: Array = []          # 战况播报：[文字, 颜色, 剩余秒数]
var feed_lbl: RichTextLabel
var cross: Label
var over := false
var winner := -1
var numeric := false
var retreated := false
var kills := 0
var gen_kills := 0
var player_down := false
var orders := {"inf": 0, "arc": 0, "cav": 0}      # 各兵种的号令：0 冲锋 1 跟随 2 坚守
var order_sel := "all"      # 眼下号令对谁下
const ORDER_SELS := ["all", "inf", "arc", "cav"]
var squad_n := 0
var check_t := 0.0
var end_t := -1.0
var msg_t := 0.0
var result := {}
var arrows: Array = []
var weapon_lbl: Label
var wslots: Array = []          # 玩家带上阵的兵器（行囊里的主手、副手）
var loot: Array = []            # 本场缴获的物品
var gens_down: Array = []       # 被玩家亲手击破的敌将
var squad_res := {}             # 上阵的亲兵：名册序号 -> {alive, kills}
const MARCH := 3.0              # 列阵行进的步速
var form_on := [false, false]   # 这一方还列着阵
var form_go := [false, false]   # 阵线眼下在往前推
var form_z := [0.0, 0.0]        # 阵头在哪条线上
var form_x := [0.0, 0.0]        # 阵头中点横向挪到了哪（转向后斜着推进）
var form_yaw := [0.0, 0.0]      # 整阵转过的角度：阵面始终朝着敌军大队
var form_aim := [0.0, 0.0]
var form_sq := [1.0, 1.0]       # 阵的进深：接敌后后排往前压紧
var form_t := 0.0
var form_hit := [false, false]  # 已经有人散阵冲上去了
var form_hit_t := 0.0
var can_rout := false           # 野战：撑不住的兵会各自溃逃
var fled := [0, 0]              # 逃出战场的人（活着，不再回来）
# 攻城战：城墙高度、云梯位置。区域 zone：0 城外 1 城头 2 城内
const WALL_Y := 10.0
const LADDER_X := [-64.0, -43.0, -23.0, 23.0, 43.0, 64.0]
const GATE_X := 6.6        # 城门、内门门洞净宽的一半
const YARD_X := 15.0       # 瓮城内净宽的一半
const CITY_X := 80.0       # 城内半宽
const JAM_N := 36          # 门洞与瓮城里挤到多少自己人算堵住
const YARD_Z := -70.0      # 瓮城后墙，内门在这里
const CITY_Z := -146.0     # 城内最深处（府衙背后）
const CITY_DEEP := 45.0    # 街坊这一段的进深（从门内横街到府前广场）
const GATE_HP := 700.0
var siege := false
var palace := false
# 地势：若干土丘 + 缓坡起伏；城墙附近抹平
var hills: Array = []           # [x, z, 半径, 高]
var relief := 0.0
var ph := [0.0, 0.0, 0.0]
# 护城河：只能从桥上过
const MOAT_Z0 := -43.6
const MOAT_Z1 := -39.6
var moat := false
var bridges: Array = []         # [x 起, x 止]
var last_stand := false      # 守方只剩这一座城：背水一战，死战不退
var x_lim := 68.0
var z_max := 68.0
var trees: Array = []        # 战场上的树：[x, z, 大小, 是否圆冠, 树根处地面高]；树干挡人、挡箭，树冠不挡
var tree_grid := {}          # Vector2i(格) -> [树的下标]，一格 8 米
var shots := 0               # 放出去的箭 / 钉在墙、屋、树干上的箭（测试用）
var shots_wasted := 0
var archer_los := true       # 弓手放箭前看箭路（测试里可关掉作对照）
var team_cul: Array = ["", ""]      # 两军各是哪里的兵（看家兵种的加成）
var team_branch: Array = [0, 0]     # 两军的寻常士卒走哪条进阶路线（各家不同）
var naval := false           # 水上相遇：两队船头相抵、船舷相连，在甲板上接舷厮杀；没有马
var terrain := "plain"       # 野战的地形：sea / mountain / hill / forest / coast / plain（跟着大地图上相遇的地方走）
var open_field := false      # 野战：场地大得多，两军隔着一段路列阵
var gap := 30.0              # 两军开战时各离中线多远
var bio := {}
var looks := ["", ""]         # 两军的装束（文化:年代）
var crowd = null              # 远景人群（Crowd.gd）；人少的仗没有
var arch := {}                # 城郭样式
var links: Array = []           # 云梯与马道：{kind, a, b, t, za, zb, up}
var gate_hp := GATE_HP
var gate_open := false
var gate_node: Node3D
# 城内的布局按地方和年代生成（_plan_city）：
var plan := "fang"            # fang 里坊 / lv 闾里 / jie 街巷 / insula 方格街区 / maze 土城迷巷 / village 散村 / camp 毡帐营地
var rows: Array = []          # 每排院落：{z0 靠城门一侧, z1 靠府衙一侧, cells [[xa, xb]…], lanes [巷子中线 x…，0 = 中央大街]}
var bands: Array = []         # 横街，从城门往里数：[z 上界, z 下界, 中线 z]
var nooks: Array = []         # 巷子里能伏兵的地方
var ave := 8.2                # 中央大街半宽
var ward_walls := true
var gate2_hp := GATE_HP * 0.8      # 瓮城的内门
var gate2_open := false
var gate2_node: Node3D
var jam := [false, false]          # 门洞、瓮城里是不是挤满了自己人
var wall_men := 0                  # 城头上的守军
var crowd_t := 0.0
var clock := 0.0
var last_hit_t := 0.0
var obj_lbl: Label
var horse_prop: Node3D = null   # 玩家下马后留在原地的战马
var horse_zone := 0
var defense := "sortie"         # 玩家守城时的选择：sortie 出城迎击 / wall 城头迎击
var warn_t := 0.0
const HORSE_COATS := ["#6b4a2b", "#5a3a22", "#7a5a3c", "#3a2a20", "#8a6a48", "#4a4038"]

var bars := [null, null]
var bar_lbls := [null, null]
var hp_bar: ProgressBar
var hp_lbl: Label
var kills_lbl: Label
var order_lbl: Label
var msg_lbl: Label
var result_panel: Control
var pause_panel: Control
var hud: Control


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if Game.pending_battle == null:
		Game.pending_battle = Game.debug_battle()
	b = Game.pending_battle
	pteam = int(b.player_side)
	world = Node3D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	names = [Game.fname(b.att_f), Game.fname(b.def_f)]
	colors = [Game.fcolor(b.att_f), Game.fcolor(b.def_f)]
	if b.has("foe"):
		names[0] = str(b.foe)
	if b.type == "bandit":
		names[1] = Lang.t("官军") if b.def_f != "" else Lang.t("义勇")
		colors[0] = Color("#4a3a2a")
		if b.def_f == "":
			colors[1] = Color("#8a8a8a")
	troops = [int(b.att_troops), int(b.def_troops)]
	siege = b.type == "siege"
	open_field = b.type != "siege" and b.type != "palace" and b.type != "arena"
	if open_field:
		x_lim = 130.0
		z_min = -150.0
		z_max = 150.0
		gap = 46.0 if b.type == "bandit" else 72.0
		terrain = str(b.get("terrain", "plain"))
		if terrain == "sea":
			naval = true
			x_lim = DECK_X - 0.6
			z_min = -DECK_Z + 0.6
			z_max = DECK_Z - 0.6
			gap = 26.0
	palace = b.type == "palace"
	add_to_group("battle")
	last_stand = (siege or palace) and Game.faction_cities(str(b.def_f)).size() <= 1
	Sfx.music("battle")
	Sfx.play("horn")
	if siege and pteam == 1:
		defense = str(b.get("defense", "sortie"))
	looks = [Game.look_of(str(b.att_f), str(b.from) if str(b.from) != "" else str(b.to)), Game.look_of(str(b.def_f), str(b.to))]
	bio = _biome()
	arch = _arch()
	var tfs: Array = [str(b.att_f), str(b.def_f)]
	for tm in 2:
		team_cul[tm] = Game.faction_culture(tfs[tm], str(b.to) if (tm == 1 or str(b.from) == "") else str(b.from)) if Game.factions.has(tfs[tm]) else ""
		team_branch[tm] = hash(tfs[tm]) % 2
	for k in ["wall", "house", "roof"]:
		if arch.has(k):
			var ac := Color(str(arch[k]))
			if ac.get_luminance() > 0.6:      # 浅色石墙在雪地、大漠的强光下会一片惨白，压暗些
				ac = ac.darkened(0.22)
			bio[k] = "#" + ac.to_html(false)
	if str(bio.name).begins_with("西凉大漠") and (Game.cities.has(str(b.to)) or b.has("lon")):
		var blon := float(b.lon) if b.has("lon") else float(Game.cities[b.to].lon)
		var blat := float(b.lat) if b.has("lat") else float(Game.cities[b.to].lat)
		if blon < 97.0:
			bio["name"] = str(bio.name).replace("西凉大漠", "大漠戈壁")
		elif blat >= 41.0:
			bio["name"] = str(bio.name).replace("西凉大漠", "漠北戈壁")
	if naval:
		bio.merge({"fog": "#b9d2e0", "fogd": 0.0028, "sky": "#3f78b0", "snow": false}, true)
	elif terrain == "mountain":
		bio["rocks"] = int(bio.rocks) * 3 + 40
		bio["trees"] = int(int(bio.trees) * 0.6)
		bio["mh"] = float(bio.mh) * 1.5
	elif terrain == "forest":
		bio["trees"] = int(bio.trees) * 2 + 120
		bio["fogd"] = float(bio.fogd) * 1.5
	elif terrain == "coast":
		bio["water"] = false
	_build_env()
	_fx_setup()
	_spawn_all()
	if crowded and not palace:      # 人多：远处的步兵成批画
		crowd = CrowdScript.new()
		crowd.battle = self
		world.add_child(crowd)
	if palace:      # 外城一战的伤带进宫城，不重新回满
		var carry: Dictionary = b.get("gen_hp", {})
		for team in 2:
			for u in units[team]:
				if u.is_general and carry.has(u.gname):
					u.hp = u.max_hp * clampf(float(carry[u.gname]), 0.15, 1.0)
		if is_instance_valid(player) and b.has("player_hp"):
			player.hp = player.max_hp * clampf(float(b.player_hp), 0.1, 1.0)
	if siege:
		_garrison()
	_build_hud()
	yaw = 0.0 if pteam == 0 else PI
	cam_target = player.position
	_update_cam(1.0)
	if not Game.autopilot and DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ───────────── 场景 ─────────────

func _mesh(mesh: Mesh, col: Color, pos: Vector3, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = HumanoidScript.mat(col)
	mi.position = pos
	(parent if parent != null else world).add_child(mi)
	return mi


# 按城池所在的地域与时令决定战场风貌
func _biome() -> Dictionary:
	var d := {"name": "中原", "g0": "#5d7a3a", "g1": "#8c9450", "t0": "#2f5a2c", "t1": "#4f7a34", "trees": 140,
		"round": false, "fog": "#c9d6dc", "fogd": 0.0035, "sky": "#4f7fb8", "rocks": 30, "mount": "#5f7458",
		"mh": 1.0, "wall": "#8d8576", "house": "#b9a98a", "roof": "#4a443c", "water": false, "snow": false}
	var ci = Game.cities.get(str(b.to), null)
	if ci == null and not b.has("lon"):
		return d
	# 野战看相遇的地方，攻城看那座城
	var lon := float(b.lon) if b.has("lon") else float(ci.lon)
	var lat := float(b.lat) if b.has("lat") else float(ci.lat)
	# 葱岭以西、天竺、雪域：另有风貌
	var west := ""
	if lon < 97.0:
		if lat < 22.0 and lon > 72.8:
			west = "jungle"
		elif lat < 27.3 and lon > 73.5:
			west = "plain"
		elif (lat < 33.5 and lon >= 78.0) or (lon > 70.0 and lon < 78.0 and lat > 33.0 and lat < 35.5):
			west = "plateau"
		elif lon < 30.0 and lat >= 43.0:
			west = "forest"
		elif lon < 50.0 and lat >= 36.5:
			west = "steppe"
		elif lon < 90.0 or lat > 33.5:
			west = "desert"
	if west == "plateau":
		d.merge({"name": "雪域高原", "g0": "#7f8658", "g1": "#a39f72", "t0": "#3a5234", "t1": "#55683f", "trees": 30,
			"fog": "#d6dee6", "fogd": 0.0045, "sky": "#4c7cc0", "rocks": 90, "mount": "#cfd6dc", "mh": 2.3,
			"wall": "#b9a88c", "house": "#d8cdb8", "roof": "#6a3a2c"}, true)
	elif west == "jungle":
		d.merge({"name": "岭南丛林", "g0": "#2f6a30", "g1": "#5f8f3a", "t0": "#1f5a26", "t1": "#3f8a34", "trees": 300,
			"round": true, "fog": "#bcd8c8", "fogd": 0.007, "sky": "#4f8ab0", "mount": "#3f6a48",
			"wall": "#8a6a58", "house": "#a88a68", "roof": "#6a4a34", "water": true}, true)
		d.name = "天竺丛林"
	elif west == "plain":
		d.merge({"name": "江南水乡", "g0": "#5a8236", "g1": "#93a04a", "t0": "#2f6a30", "t1": "#5f9440", "trees": 150,
			"round": true, "fog": "#dcdcc8", "fogd": 0.005, "sky": "#5a8fc0", "mount": "#5f7458",
			"wall": "#a8785c", "house": "#d8c8a8", "roof": "#7a4a34", "water": true}, true)
		d.name = "恒河平原"
	elif west == "steppe":
		d.merge({"name": "北地草原", "g0": "#7d8848", "g1": "#a8a562", "t0": "#243f2c", "t1": "#35553a", "trees": 70,
			"fog": "#d3dadd", "fogd": 0.004, "sky": "#5a82b4", "rocks": 45, "mount": "#6f7a6a",
			"wall": "#a89a84", "house": "#cfc4ae", "roof": "#8a4a34"}, true)
		d.name = "地中海岸" if lon < 30.0 else "西陲高地"
	elif west == "forest":
		d.merge({"name": "欧陆林野", "g0": "#4f7438", "g1": "#7f9448", "t0": "#234f2a", "t1": "#3f7234", "trees": 210,
			"fog": "#c6d4d8", "fogd": 0.0045, "rocks": 40, "mount": "#566e5a"}, true)
	elif west == "desert" or (lon < 108.0 and lat > 33.5):
		d.merge({"name": "西凉大漠", "g0": "#9c8250", "g1": "#bda66e", "t0": "#6a7a3a", "t1": "#8a8a4a", "trees": 22,
			"fog": "#e3d6b4", "fogd": 0.0055, "sky": "#7f9ab8", "rocks": 80, "mount": "#a89064", "mh": 1.2,
			"wall": "#b89a68", "house": "#c2a878", "roof": "#7a6240"}, true)
	elif lat >= 38.5:
		d.merge({"name": "北地草原", "g0": "#7d8848", "g1": "#a8a562", "t0": "#243f2c", "t1": "#35553a", "trees": 70,
			"fog": "#d3dadd", "fogd": 0.004, "sky": "#5a82b4", "rocks": 45, "mount": "#6f7a6a"}, true)
	elif lon < 106.5:
		d.merge({"name": "巴蜀山地", "g0": "#3f6a34", "g1": "#6f8a45", "t0": "#234f2a", "t1": "#3f7234", "trees": 230,
			"fog": "#b8cfc8", "fogd": 0.006, "sky": "#5f86a8", "rocks": 60, "mount": "#3f5f45", "mh": 1.9,
			"wall": "#7f7c72", "house": "#a89878", "roof": "#3a3f3c"}, true)
	elif lat < 26.0:
		d.merge({"name": "岭南丛林", "g0": "#2f6a30", "g1": "#5f8f3a", "t0": "#1f5a26", "t1": "#3f8a34", "trees": 300,
			"round": true, "fog": "#bcd8c8", "fogd": 0.007, "sky": "#4f8ab0", "mount": "#3f6a48",
			"wall": "#80786a", "house": "#9a8a68", "roof": "#5a4a34", "water": true}, true)
	elif lat < 31.6:
		d.merge({"name": "江南水乡", "g0": "#4a7f3a", "g1": "#7fa04a", "t0": "#2f6a30", "t1": "#5f9440", "trees": 200,
			"round": true, "fog": "#cfe0e0", "fogd": 0.0055, "sky": "#5a8fc0", "mount": "#4f7458",
			"wall": "#7c8088", "house": "#e8e4d8", "roof": "#33383e", "water": true}, true)
	if [12, 1, 2].has(Game.month) and lat > 33.0:
		d.merge({"name": str(d.name) + " · 雪", "g0": "#8b98a3", "g1": "#aeb9c2", "fog": "#cfd7de", "fogd": 0.0065,
			"sky": "#9fb2c4", "mount": "#c9d2d8", "snow": true}, true)
	return d


# 天空：上深下浅的底色，日头和日晕，几片不动的云
func _sky_shader() -> Shader:
	var sh := Shader.new()
	sh.code = """shader_type sky;
uniform vec3 top : source_color;
uniform vec3 horizon : source_color;
uniform vec3 ground : source_color;
uniform sampler2D clouds : repeat_enable, filter_linear_mipmap;
uniform float cover = 0.5;
void sky() {
	vec3 d = EYEDIR;
	vec3 col = mix(horizon, top, pow(clamp(d.y, 0.0, 1.0), 0.5));
	if (d.y < 0.0) {
		col = mix(horizon, ground, clamp(-d.y * 5.0, 0.0, 1.0));
	}
	float sd = LIGHT0_ENABLED ? max(dot(d, LIGHT0_DIRECTION), 0.0) : 0.0;
	if (d.y > 0.01) {
		vec2 uv = d.xz / (d.y + 0.18) * 0.11;
		float n = texture(clouds, uv).r * 0.65 + texture(clouds, uv * 2.7 + vec2(0.37, 0.11)).r * 0.35;
		float c = smoothstep(cover, cover + 0.22, n) * smoothstep(0.01, 0.16, d.y);
		float shade = smoothstep(cover + 0.1, cover + 0.4, n);
		vec3 cc = mix(vec3(1.0), horizon * 0.8, shade * 0.6) * (0.85 + 0.5 * pow(sd, 3.0));
		col = mix(col, cc, c * 0.9);
		col += LIGHT0_COLOR * pow(sd, 900.0) * 6.0 * (1.0 - c);
	}
	col += LIGHT0_COLOR * pow(sd, 10.0) * 0.22;
	COLOR = col;
}
"""
	return sh


# ───── 战场上的烟尘血雪：都是几张预先备好的小粒子轮着用 ─────

var soft_tex: GradientTexture2D = null
var dust_pool: Array = []
var dust_i := 0
var dust_t := 0.0
var dust_col := Color.WHITE
var mist_pool: Array = []
var mist_i := 0
var stain_pool: Array = []
var stain_i := 0
var snow_fx: CPUParticles3D = null

func _soft() -> GradientTexture2D:
	if soft_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.45, Color(1, 1, 1, 0.55))
		soft_tex = GradientTexture2D.new()
		soft_tex.gradient = g
		soft_tex.fill = GradientTexture2D.FILL_RADIAL
		soft_tex.fill_from = Vector2(0.5, 0.5)
		soft_tex.fill_to = Vector2(0.5, 0.0)
		soft_tex.width = 64
		soft_tex.height = 64
	return soft_tex


# 一团软边的烟：越飘越大、越淡
func _puff(n: int, life: float, size: float, up: float, lit: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = n
	p.lifetime = life
	p.explosiveness = 0.85
	p.direction = Vector3.UP
	p.spread = 75.0
	p.initial_velocity_min = up * 0.4
	p.initial_velocity_max = up
	p.gravity = Vector3(0, 0.25, 0)
	p.damping_min = 1.2
	p.damping_max = 2.2
	p.scale_amount_min = size * 0.6
	p.scale_amount_max = size
	var cv := Curve.new()
	cv.add_point(Vector2(0.0, 0.35))
	cv.add_point(Vector2(1.0, 1.0))
	p.scale_amount_curve = cv
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 0.0))
	g.set_color(1, Color(1, 1, 1, 0.0))
	g.add_point(0.15, Color(1, 1, 1, 1.0))
	p.color_ramp = g
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX if lit else BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft()
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	q.material = m
	p.mesh = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(p)
	return p


func _fx_setup() -> void:
	var desert: bool = str(bio.name).contains("漠")
	dust_col = Color("#f2f4f6") if bool(bio.snow) else Color(str(bio.g0)).lerp(Color("#cdb890") if desert else Color("#b3a384"), 0.75)
	dust_col.a = 0.3 if desert else 0.2
	if bool(bio.snow) and not palace:      # 雪天：镜头四周一直飘着雪
		snow_fx = CPUParticles3D.new()
		snow_fx.amount = 500
		snow_fx.lifetime = 5.0
		snow_fx.preprocess = 5.0
		snow_fx.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		snow_fx.emission_box_extents = Vector3(22, 1, 22)
		snow_fx.direction = Vector3(0.25, -1, 0.1)
		snow_fx.spread = 12.0
		snow_fx.initial_velocity_min = 2.2
		snow_fx.initial_velocity_max = 3.6
		snow_fx.gravity = Vector3.ZERO
		snow_fx.scale_amount_min = 0.05
		snow_fx.scale_amount_max = 0.11
		var q := QuadMesh.new()
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_texture = _soft()
		m.albedo_color = Color(1, 1, 1, 0.85)
		m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		m.billboard_keep_scale = true
		q.material = m
		snow_fx.mesh = q
		snow_fx.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		snow_fx.local_coords = false
		world.add_child(snow_fx)


# 每隔一小会儿，给镜头附近跑着的人马脚下扬几团尘（骑兵的大些）
func _fx_tick(delta: float) -> void:
	if snow_fx != null:
		snow_fx.position = cam.global_position + Vector3(0, 9, 0) - cam.global_transform.basis.z * 8.0
	if palace or naval:
		return
	dust_t -= delta
	if dust_t > 0.0:
		return
	dust_t = 0.07
	_fx_tread()
	for k in 3:
		var us: Array = units[k % 2]
		if us.is_empty():
			continue
		var u = us[randi() % us.size()]
		if not is_instance_valid(u) or u.dead:
			continue
		var sp: float = Vector2(u.velocity.x, u.velocity.z).length()
		if sp < (3.0 if u.mounted else 2.2) or u.position.distance_squared_to(cam_pos) > 80.0 * 80.0:
			continue
		if dust_pool.size() < 28:
			dust_pool.append(_puff(5, 1.6, 1.0, 1.1, true))
		var p: CPUParticles3D = dust_pool[dust_i % dust_pool.size()]
		dust_i += 1
		var big := 1.9 if u.mounted else 1.0
		p.position = u.position + Vector3(0, 0.15, 0) - Vector3(u.velocity.x, 0, u.velocity.z).normalized() * 0.4
		p.scale_amount_min = 0.7 * big
		p.scale_amount_max = 1.3 * big
		p.color = dust_col
		p.restart()


# 人马踩过的地方留下深色的蹄迹脚印：一处处叠起来，大队走过就是一条踩烂的路（雪地上是压实的青灰色）
const TREAD_N := 12000
var tread_mm: MultiMesh = null
var tread_i := 0
var tread_col := Color.BLACK
func _fx_tread() -> void:
	if tread_mm == null:
		var q := QuadMesh.new()
		q.size = Vector2(1, 1)
		q.orientation = PlaneMesh.FACE_Y
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_texture = _soft()
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.roughness = 1.0
		m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		m.render_priority = -1
		q.material = m
		tread_mm = MultiMesh.new()
		tread_mm.transform_format = MultiMesh.TRANSFORM_3D
		tread_mm.use_colors = true
		tread_mm.mesh = q
		tread_mm.instance_count = TREAD_N
		tread_mm.visible_instance_count = 0
		tread_mm.custom_aabb = AABB(Vector3(-260, -20, -260), Vector3(520, 60, 520))
		var mi := MultiMeshInstance3D.new()
		mi.multimesh = tread_mm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(mi)
		tread_col = Color(0.62, 0.68, 0.78, 0.3) if bool(bio.snow) else Color(str(bio.g0)).lerp(Color("#4a3a26"), 0.6).darkened(0.35)
		if not bool(bio.snow):
			tread_col.a = 0.42
	for k in 8:
		var us: Array = units[k % 2]
		if us.is_empty():
			continue
		var u = us[randi() % us.size()]
		if not is_instance_valid(u) or u.dead or u.zone != 0 or u.link_t >= 0.0:
			continue
		if Vector2(u.velocity.x, u.velocity.z).length_squared() < 1.0:
			continue
		var x: float = u.position.x + randf_range(-0.25, 0.25)
		var z: float = u.position.z + randf_range(-0.25, 0.25)
		var y := ground_y(x, z)
		if absf(u.position.y - y) > 0.6:      # 人不在地面上（桥上、台上）
			continue
		var gf: Array = ground_face(x, z)
		var nrm: Vector3 = gf[1]
		var bx := nrm.cross(Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))).normalized()
		var r := randf_range(1.9, 2.6) if u.mounted else randf_range(1.3, 1.9)
		tread_mm.set_instance_transform(tread_i % TREAD_N, Transform3D(Basis(bx * r * randf_range(0.7, 1.0), nrm, bx.cross(nrm) * r * 1.3), gf[0] + nrm * 0.03))
		tread_mm.set_instance_color(tread_i % TREAD_N, tread_col)
		tread_i += 1
	tread_mm.visible_instance_count = mini(tread_i, TREAD_N)


# 见血：一团血雾
func _fx_mist(at: Vector3) -> void:
	if mist_pool.size() < 10:
		mist_pool.append(_puff(5, 0.55, 0.55, 1.6, false))
	var p: CPUParticles3D = mist_pool[mist_i % mist_pool.size()]
	mist_i += 1
	p.position = at
	p.color = Color(0.45, 0.03, 0.03, 0.55)
	p.restart()


# 倒下的地方留一摊血（至多留几十摊，多了旧的挪去新处）
func _fx_stain(at: Vector3) -> void:
	if palace or naval or at.distance_squared_to(cam_pos) > 70.0 * 70.0:
		return
	var d: Decal
	if stain_pool.size() < 48:
		d = Decal.new()
		d.texture_albedo = _soft()
		d.modulate = Color(0.32, 0.02, 0.02, 1.0)
		d.albedo_mix = 0.85
		d.upper_fade = 0.2
		d.lower_fade = 0.2
		d.cull_mask = 1
		world.add_child(d)
		stain_pool.append(d)
	else:
		d = stain_pool[stain_i % stain_pool.size()]
	stain_i += 1
	var r := randf_range(1.1, 2.0)
	d.size = Vector3(r, 1.2, r * randf_range(0.7, 1.2))
	d.position = Vector3(at.x, ground_y(at.x, at.z), at.z)
	d.rotation.y = randf() * TAU


func _build_env() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	var fogc := Color(str(bio.fog))
	var warm := Color("#ffe2b8")      # 日头偏西的暖光
	var sm := ShaderMaterial.new()      # 天：上深下浅，有日晕，有几片云
	sm.shader = _sky_shader()
	sm.set_shader_parameter("top", Color(str(bio.sky)).darkened(0.12))
	sm.set_shader_parameter("horizon", fogc.lerp(warm, 0.25))
	sm.set_shader_parameter("ground", Color(str(bio.g0)).darkened(0.2))
	sm.set_shader_parameter("cover", 0.42 if bool(bio.snow) else 0.52)
	var cn := FastNoiseLite.new()
	cn.seed = hash(str(b.to))
	cn.frequency = 0.008
	cn.fractal_octaves = 5
	var ct := NoiseTexture2D.new()
	ct.noise = cn
	ct.seamless = true
	sm.set_shader_parameter("clouds", ct)
	sky.sky_material = sm
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.7      # 背光的一面暗下去，人和地才有体积
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_white = 5.0
	env.fog_enabled = true
	env.fog_light_color = fogc.lerp(warm, 0.2)
	env.fog_density = float(bio.fogd) * 0.55
	env.fog_sky_affect = 0.35
	env.fog_sun_scatter = 0.2      # 朝着日头看，远处泛一片金
	env.fog_aerial_perspective = 0.35
	env.fog_height = 6.0      # 低处的雾气浓些：洼地、河谷发白
	env.fog_height_density = 0.004
	env.volumetric_fog_enabled = true      # 光柱与尘霭
	env.volumetric_fog_density = 0.0022
	env.volumetric_fog_sky_affect = 0.15
	env.volumetric_fog_albedo = fogc
	env.volumetric_fog_anisotropy = 0.65
	env.volumetric_fog_length = 140.0
	env.volumetric_fog_ambient_inject = 0.4
	env.ssao_enabled = true
	env.ssao_radius = 1.6
	env.ssao_intensity = 2.4
	env.ssao_power = 1.8
	env.glow_enabled = true
	env.glow_intensity = 0.55
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.1
	env.adjustment_enabled = true
	env.adjustment_contrast = 1.1
	env.adjustment_saturation = 1.04
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-36, 110, 0)      # 日头低些、从侧面照：影子斜拖在地上，甲胄有明暗
	sun.light_energy = 1.7
	sun.light_color = Color("#ffe6c2")
	sun.light_volumetric_fog_energy = 1.0
	if bool(bio.snow):      # 雪地反光强：日头收一收，不然白成一片
		sun.light_energy = 1.25
		env.ambient_light_energy = 0.55
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.0
	sun.shadow_normal_bias = 1.2
	add_child(sun)
	cam = Camera3D.new()
	cam.fov = 68
	cam.far = 900
	var ca := CameraAttributesPractical.new()      # 远景略虚，近处的人更跳得出来
	ca.dof_blur_far_enabled = true
	ca.dof_blur_far_distance = 110.0
	ca.dof_blur_far_transition = 220.0
	ca.dof_blur_amount = 0.05
	cam.attributes = ca
	add_child(cam)
	cam.make_current()

	if palace:
		_build_palace()
		return
	if naval:
		_build_sea()
		return
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(900, 900)
	ground.mesh = pm
	ground.position.y = -0.08      # 远处的平地；近处由起伏的地形网格盖住
	var gm := StandardMaterial3D.new()
	var noise := FastNoiseLite.new()
	noise.frequency = 0.02
	var nt := NoiseTexture2D.new()
	nt.noise = noise
	nt.seamless = true
	var grad := Gradient.new()
	grad.set_color(0, Color(str(bio.g0)))
	grad.set_color(1, Color(str(bio.g1)))
	nt.color_ramp = grad
	gm.albedo_texture = nt
	gm.uv1_scale = Vector3(30, 30, 1)
	gm.roughness = 1.0
	var bn := FastNoiseLite.new()      # 地面的坑洼：一张细碎的法线图，斜光下才看得出土地的质感
	bn.frequency = 0.06
	bn.fractal_octaves = 4
	var bt := NoiseTexture2D.new()
	bt.noise = bn
	bt.seamless = true
	bt.as_normal_map = true
	bt.bump_strength = 5.0
	gm.normal_enabled = true
	gm.normal_texture = bt
	gm.normal_scale = 0.55
	ground.material_override = gm
	world.add_child(ground)

	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(b.to))
	_make_terrain(rng, gm)
	var snow: bool = bio.snow
	_grass(rng, snow)
	# 远山
	var mcol := Color(str(bio.mount))
	for i in 26:
		var a := TAU * i / 26.0 + rng.randf() * 0.2
		var r := rng.randf_range(260, 380)
		var h := rng.randf_range(50, 130) * float(bio.mh)
		# 山脚不许伸进战场和城里：高山往外推，再不够就收窄山脚
		if terrain == "coast" and cos(a) < -0.25:      # 水那一侧没有山
			continue
		var clear := 205.0 if open_field else 160.0
		r = maxf(r, clear + h * 0.9)
		_mesh(HumanoidScript.cyl(0.0, minf(h * 1.4, r - clear), h), mcol.lerp(Color("#8a9aa0"), rng.randf() * 0.5), Vector3(cos(a) * r, h / 2 - 2, sin(a) * r)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # 远山不投影，否则高山会把整片战场罩进阴影
	# 树：北方尖顶松，南方圆冠阔叶
	var trunk := HumanoidScript.cyl(0.18, 0.25, 2.4)
	var n_tree := int(bio.trees) + (80 if b.type == "bandit" else 0)
	var t_ext := 250.0 if open_field else 170.0
	if terrain == "forest":      # 密林：树都长在战场上，不往远处撒
		t_ext = 150.0
	if open_field:
		n_tree = int(n_tree * 2.2)
	for i in n_tree:
		var p := Vector3(rng.randf_range(-t_ext, t_ext), 0, rng.randf_range(-t_ext, t_ext))
		var inner := 26.0 if b.type == "bandit" else 64.0
		if terrain == "forest":      # 林子里打：树一直长到阵前，只留两军列阵的那两块空地
			if absf(p.x) < 30.0 and absf(absf(p.z) - gap - 12.0) < 20.0:
				continue
			if rng.randf() < 0.45 and absf(p.x) < inner and absf(p.z) < gap + 45.0:
				continue
		elif absf(p.x) < inner and absf(p.z) < (gap + 45.0):
			continue
		if terrain == "coast" and p.x < -84.0:
			continue
		if siege and p.z < -40 and absf(p.x) < 135:
			continue
		p.y = ground_y(p.x, p.z)
		var sc := rng.randf_range(0.8, 1.6)
		if absf(p.x) < x_lim + 12.0 and p.z > z_min - 24.0 and p.z < z_max + 24.0:
			var gk := Vector2i(floori(p.x / 8.0), floori(p.z / 8.0))
			if not tree_grid.has(gk):
				tree_grid[gk] = []
			tree_grid[gk].append(trees.size())
			trees.append([p.x, p.z, sc, bool(bio.round), p.y])
		_mesh(trunk, Color("#5a4028"), p + Vector3(0, 1.2 * sc, 0)).scale = Vector3.ONE * sc
		var tc := Color(str(bio.t0)).lerp(Color(str(bio.t1)), rng.randf())
		if snow:
			tc = tc.lerp(Color.WHITE, 0.55)
		var crown: MeshInstance3D
		if bio.round:
			crown = _mesh(HumanoidScript.ball(1.9), tc, p + Vector3(0, 3.6 * sc, 0))
			crown.scale = Vector3(sc, sc * 0.85, sc)
		else:
			crown = _mesh(HumanoidScript.cyl(0.0, 1.7, 3.4), tc, p + Vector3(0, 3.6 * sc, 0))
			crown.scale = Vector3.ONE * sc
			_mesh(HumanoidScript.cyl(0.0, 1.25, 2.8), tc.lightened(0.06), p + Vector3(0, 5.2 * sc, 0)).scale = Vector3.ONE * sc      # 松树多一层塔尖
	# 石块
	var r_ext := 140.0 if open_field else 80.0
	for i in int(bio.rocks) * (2 if open_field else 1):
		var p2 := Vector3(rng.randf_range(-r_ext, r_ext), 0.2, rng.randf_range(-r_ext, r_ext))
		if siege and p2.z < -36:
			continue
		if terrain == "coast" and p2.x < -92.0:
			continue
		p2.y += ground_y(p2.x, p2.z)
		var rock := _mesh(HumanoidScript.ball(0.6), Color("#77736a") if not snow else Color("#b8bcc0"), p2)
		rock.scale = Vector3(rng.randf_range(0.6, 1.8), rng.randf_range(0.4, 0.9), rng.randf_range(0.6, 1.8))
	# 水塘
	if bio.water:
		for i in 7:
			var wp := Vector3((rng.randf_range(150, 230) if open_field else rng.randf_range(72, 150)) * (1.0 if i % 2 == 0 else -1.0), 0.04, rng.randf_range(-30, 120))
			var pond := _mesh(HumanoidScript.cyl(1.0, 1.0, 0.04, 20), Color("#4f86b8"), wp)
			pond.scale = Vector3(rng.randf_range(8, 18), 1, rng.randf_range(6, 12))
	if terrain == "coast":      # 水边：西侧是一片浅滩，再外头是水
		var sea := _mesh(HumanoidScript.box(Vector3(360.0, 0.1, 900.0)), Color("#2f6f93"), Vector3(-276.0, -0.75, 0.0))
		sea.material_override.roughness = 0.15
		sea.material_override.metallic = 0.3
		sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in 5:      # 泊在岸边的船
			var bz := -120.0 + i * 60.0 + rng.randf_range(-12.0, 12.0)
			_ship(Vector3(-142.0 - rng.randf_range(0.0, 26.0), -0.75, bz), 7.0, 26.0, Color("#b9ab8c"), rng.randf_range(-0.5, 0.5))
	if siege:
		_build_wall()
		_build_city(rng)
		for i in 7:   # 攻方营帐
			var tp := Vector3(-36 + i * 12, 1.6, 84 + (i % 2) * 5)
			tp.y += ground_y(tp.x, tp.z)
			_mesh(HumanoidScript.cyl(0.0, 2.6, 3.2), Color("#d9cfb4"), tp)
	var az := (gap + 22.0) if (open_field or siege) else 44.0
	_banner(Vector3(-16, 0, az), colors[0])
	_banner(Vector3(16, 0, az), colors[0])
	if not palace:
		var sp := Vector3(0, 0, az + 6.0)
		sp.y = ground_y(sp.x, sp.z)
		_standard(sp, str(b.att_f), 9.0)      # 攻方本阵帅旗
	if not siege:
		_banner(Vector3(-16, 0, -az + 4.0), colors[1])
		_banner(Vector3(16, 0, -az + 4.0), colors[1])


# 草丛：一次绘制的大批小草簇，贴着地势
func _grass(rng: RandomNumberGenerator, snow: bool) -> void:
	var desert: bool = str(bio.name).contains("漠")
	var n := 2500 if (desert or snow) else 12000
	if open_field:
		n = int(n * 2.2)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = _tuft(rng)
	mm.instance_count = n
	var c0 := Color(str(bio.g0)).darkened(0.12)
	var c1 := Color(str(bio.g1)).lightened(0.04)
	if snow:
		c0 = Color("#a8a890")
		c1 = Color("#d8d8c8")
	var k := 0
	var tries := 0
	while k < n and tries < n * 4:
		tries += 1
		var x := rng.randf_range(-150.0, 150.0) if open_field else rng.randf_range(-110.0, 110.0)
		var z := rng.randf_range(-165.0, 165.0) if open_field else rng.randf_range(-60.0, 125.0)
		if siege and z < -38.0:
			continue
		if terrain == "coast" and x < -90.0:
			continue
		var sc := rng.randf_range(0.5, 1.1)
		var b := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf_range(-0.25, 0.25))
		mm.set_instance_transform(k, Transform3D(b.scaled(Vector3(sc, sc * rng.randf_range(0.7, 1.4), sc)), Vector3(x, ground_y(x, z) + 0.12 * sc, z)))
		mm.set_instance_color(k, c0.lerp(c1, rng.randf()))
		k += 1
	mm.visible_instance_count = k
	var mi := MultiMeshInstance3D.new()
	mi.multimesh = mm
	var gm := StandardMaterial3D.new()
	gm.vertex_color_use_as_albedo = true
	gm.roughness = 1.0
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = gm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)


# 一簇草：几片细长的叶子朝四面歪着，根深梢浅
func _tuft(rng: RandomNumberGenerator) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(a), 0, sin(a))
		var side := Vector3(-out.z, 0, out.x) * 0.028
		var root := out * rng.randf_range(0.0, 0.05)
		var tip := root + out * rng.randf_range(0.06, 0.2) + Vector3(0, rng.randf_range(0.28, 0.5), 0)
		st.set_normal(Vector3.UP)      # 法线一律朝上：草和地一个受光，不会一片片发黑
		st.set_color(Color(0.55, 0.55, 0.55))
		st.add_vertex(root - side - Vector3(0, 0.1, 0))
		st.set_color(Color(0.55, 0.55, 0.55))
		st.add_vertex(root + side - Vector3(0, 0.1, 0))
		st.set_color(Color(1.15, 1.15, 1.0))
		st.add_vertex(tip)
	return st.commit()


# 生成地势并铺一张跟着起伏的地面网格
func _make_terrain(rng: RandomNumberGenerator, gm: StandardMaterial3D) -> void:
	var spec: Array = {"西凉大漠": [0.9, 4, 2.0, 4.0], "大漠戈壁": [0.9, 4, 2.0, 4.0], "漠北戈壁": [0.7, 3, 2.0, 4.0], "北地草原": [0.5, 3, 2.0, 4.0], "巴蜀山地": [0.8, 5, 4.0, 8.0],
		"岭南丛林": [0.6, 4, 3.0, 5.0], "江南水乡": [0.3, 2, 2.0, 3.0], "雪域高原": [0.9, 5, 4.0, 8.0],
		"天竺丛林": [0.6, 4, 3.0, 5.0], "恒河平原": [0.3, 2, 2.0, 3.0], "西陲高地": [0.6, 3, 2.0, 5.0], "地中海岸": [0.6, 3, 2.0, 5.0], "欧陆林野": [0.5, 3, 2.0, 4.0]}.get(str(bio.name).split(" ")[0], [0.35, 2, 2.0, 3.0])
	var tk: float = {"mountain": 2.4, "hill": 1.5, "forest": 1.1, "coast": 0.6}.get(terrain, 1.0)      # 山里起伏大，水边平
	spec = [float(spec[0]) * tk, int(spec[1]) + (4 if terrain == "mountain" else (2 if terrain == "hill" else 0)), float(spec[2]) * tk, float(spec[3]) * tk]
	relief = float(spec[0])
	ph = [rng.randf() * TAU, rng.randf() * TAU, rng.randf() * TAU]
	for i in int(spec[1]):
		var side := -1.0 if i % 2 == 0 else 1.0
		hills.append([side * rng.randf_range(16.0, 62.0), rng.randf_range(-22.0, 60.0), rng.randf_range(18.0, 34.0), rng.randf_range(float(spec[2]), float(spec[3]))])
	if open_field:      # 大战场：多几道缓坡，散得开些
		for i in int(spec[1]) + 3:
			hills.append([rng.randf_range(-125.0, 125.0), rng.randf_range(-140.0, 140.0), rng.randf_range(24.0, 46.0), rng.randf_range(float(spec[2]), float(spec[3]) * 1.3)])
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := 4.0 if open_field else 3.0
	var x0 := -184.0 if open_field else -123.0
	var z0 := -184.0 if open_field else -63.0
	terr_grid = [step, x0, z0]
	for iz in (92 if open_field else 62):
		for ix in (92 if open_field else 82):
			var xa := x0 + ix * step
			var za := z0 + iz * step
			for o in [[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]]:
				var x: float = xa + o[0] * step
				var z: float = za + o[1] * step
				var y := ground_y(x, z)
				st.set_normal(Vector3(ground_y(x - 1.0, z) - ground_y(x + 1.0, z), 2.0, ground_y(x, z - 1.0) - ground_y(x, z + 1.0)).normalized())
				st.set_uv(Vector2(x, z) / 30.0)
				st.add_vertex(Vector3(x, y, z))
	var mi := MeshInstance3D.new()
	mi.mesh = st.commit()
	var m2: StandardMaterial3D = gm.duplicate()
	m2.uv1_scale = Vector3.ONE
	m2.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m2
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(mi)


# 地面网格在某处的那个三角面：[面上一点, 法线]。贴地的东西照这个摆，才不会埋进土里或悬着
var terr_grid: Array = []
func ground_face(x: float, z: float) -> Array:
	if terr_grid.is_empty():
		return [Vector3(x, ground_y(x, z), z), Vector3.UP]
	var st: float = terr_grid[0]
	var xa: float = floorf((x - float(terr_grid[1])) / st) * st + float(terr_grid[1])
	var za: float = floorf((z - float(terr_grid[2])) / st) * st + float(terr_grid[2])
	var a := Vector3(xa + st, ground_y(xa + st, za), za)
	var b := Vector3(xa, ground_y(xa, za + st), za + st)
	var c := Vector3(xa, ground_y(xa, za), za) if (x - xa) + (z - za) <= st else Vector3(xa + st, ground_y(xa + st, za + st), za + st)
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	return [Vector3(x, a.y - (n.x * (x - a.x) + n.z * (z - a.z)) / n.y, z), n]


# 某处的地面高度（宫殿、城内、城墙根都是平的）
func ground_y(x: float, z: float) -> float:
	if naval:      # 甲板是平的；出了船舷就是水
		return 0.0 if (absf(x) <= DECK_X and absf(z) <= DECK_Z) else -2.9
	if palace or relief == 0.0:
		return 0.0
	var y := relief * ((sin(x * 0.13 + ph[0]) * cos(z * 0.11 + ph[1]) + 1.0) * 0.5 + (sin(x * 0.31 + z * 0.27 + ph[2]) + 1.0) * 0.2)
	for hl in hills:
		var d2: float = ((x - hl[0]) * (x - hl[0]) + (z - hl[1]) * (z - hl[1])) / (hl[2] * hl[2])
		if d2 < 3.0:
			y += hl[3] * exp(-d2 * 2.2)
	if siege:
		y *= smoothstep(-36.0, -20.0, z)
	if open_field:
		y = y * (1.0 - smoothstep(150.0, 180.0, absf(x))) * (1.0 - smoothstep(160.0, 180.0, absf(z)))
		if terrain == "coast":      # 往西渐渐没进水里
			y = lerpf(y, -1.5, smoothstep(-84.0, -128.0, x))
		return y
	return y * (1.0 - smoothstep(92.0, 116.0, absf(x))) * (1.0 - smoothstep(92.0, 116.0, z))


# 一条船：船身、甲板、桅杆和帆。at 是船身中心（y = 甲板面），length 沿 Z
func _ship(at: Vector3, w: float, length: float, sail: Color, yaw := 0.0, mast_z := 0.0) -> void:
	var n := Node3D.new()
	n.position = at
	n.rotation.y = yaw
	world.add_child(n)
	_mesh(HumanoidScript.box(Vector3(w - 0.3, 3.2, length)), Color("#4a3524"), Vector3(0, -1.62, 0), n)
	_mesh(HumanoidScript.box(Vector3(w, 0.06, length)), Color("#7d6242"), Vector3(0, -0.03, 0), n)
	for k in int(length / 4.0):      # 甲板的板缝
		_mesh(HumanoidScript.box(Vector3(w, 0.012, 0.08)), Color("#4f3c28"), Vector3(0, 0.006, -length / 2.0 + 2.0 + k * 4.0), n).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mh := length * 0.34 + 4.0
	_mesh(HumanoidScript.cyl(0.2, 0.3, mh), Color("#3a2a1a"), Vector3(0, mh / 2.0, mast_z), n)
	_mesh(HumanoidScript.cyl(0.08, 0.08, w * 0.8), Color("#3a2a1a"), Vector3(0, mh - 0.6, mast_z), n).rotation.z = PI / 2
	_mesh(HumanoidScript.box(Vector3(w * 0.74, mh * 0.5, 0.08)), sail, Vector3(0, mh - 0.8 - mh * 0.25, mast_z + 0.15), n)


# 水战：两队各四条船，船舷用铁索连着、船头相抵，甲板连成一片；四周是水
const DECK_X := 30.0
const DECK_Z := 56.0

func _build_sea() -> void:
	var sea := _mesh(HumanoidScript.box(Vector3(1600.0, 0.1, 1600.0)), Color("#2b6a8f"), Vector3(0, -2.3, 0))
	sea.material_override.roughness = 0.12
	sea.material_override.metallic = 0.35
	sea.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(b.get("lon", 0.0)) + str(b.get("lat", 0.0)))
	var sw := DECK_X / 2.0
	for team in 2:
		var back := 1.0 if team == 0 else -1.0
		var sail: Color = Color("#d8cfb4").lerp(colors[team], 0.35)
		for i in 4:
			var cx := -DECK_X + sw / 2.0 + i * sw
			_ship(Vector3(cx, 0, back * DECK_Z / 2.0), sw, DECK_Z, sail, 0.0, back * 9.0)
			# 船尾的舵楼（在船舷外，不占甲板）
			_mesh(HumanoidScript.box(Vector3(sw - 2.0, 3.4, 6.0)), Color("#5a4028"), Vector3(cx, -0.4, back * (DECK_Z + 3.2)))
			_mesh(HumanoidScript.box(Vector3(sw - 1.0, 0.3, 7.0)), Color(str(bio.roof)), Vector3(cx, 1.45, back * (DECK_Z + 3.2)))
		for sx in [-1.0, 1.0]:      # 两舷的女墙
			_mesh(HumanoidScript.box(Vector3(0.3, 1.1, DECK_Z)), Color("#4a3524"), Vector3(sx * (DECK_X + 0.15), 0.55, back * DECK_Z / 2.0))
		_standard(Vector3(-5.0, 0, back * (DECK_Z - 2.5)), str(b.att_f) if team == 0 else str(b.def_f), 9.0)
	for i in 3:      # 船舷之间的铁索
		var gx := -DECK_X + sw * (i + 1)
		_mesh(HumanoidScript.box(Vector3(0.12, 0.05, DECK_Z * 2.0 - 4.0)), Color("#2a2a2a"), Vector3(gx, 0.03, 0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh(HumanoidScript.box(Vector3(DECK_X * 2.0, 0.05, 1.6)), Color("#6a5236"), Vector3(0, 0.03, 0)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF      # 船头相抵处的跳板
	# 远处：别的船，几座小岛
	for i in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(110.0, 260.0)
		_ship(Vector3(cos(a) * r, -0.9, sin(a) * r), 8.0, 30.0, Color("#d8cfb4").lerp(colors[i % 2], 0.35), rng.randf() * TAU)
	var mcol := Color(str(bio.mount))
	for i in 7:
		var a2 := rng.randf() * TAU
		var r2 := rng.randf_range(360.0, 520.0)
		var h := rng.randf_range(18.0, 46.0)
		_mesh(HumanoidScript.cyl(0.0, h * 2.4, h), mcol.lerp(Color("#8a9aa0"), 0.3), Vector3(cos(a2) * r2, h / 2.0 - 2.4, sin(a2) * r2)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


var flag_shader: Shader = null
var me_back := Vector3.ZERO      # 你的人物这一帧比物理位置靠后多少（两步之间的补位）
func _banner(pos: Vector3, col: Color) -> void:
	pos.y += ground_y(pos.x, pos.z)
	_mesh(HumanoidScript.cyl(0.05, 0.05, 7.0), Color("#3a2a1a"), pos + Vector3(0, 3.5, 0))
	# 旗面是一块细分的布，靠杆的一边不动，越往外飘得越开
	var pm := PlaneMesh.new()
	pm.size = Vector2(1.3, 2.6)
	pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = 8
	pm.subdivide_depth = 4
	var fl := _mesh(pm, col, pos + Vector3(0.7, 5.6, 0))
	if flag_shader == null:
		flag_shader = Shader.new()
		flag_shader.code = "shader_type spatial;\nrender_mode cull_disabled;\nuniform vec4 col : source_color;\nuniform float ph = 0.0;\nvarying float fold;\n" \
			+ "void vertex() {\n\tfloat k = UV.x;\n\tfloat w = sin(TIME * 3.2 + ph - UV.x * 5.5 + UV.y * 1.6);\n\tVERTEX.z += w * 0.2 * k;\n\tVERTEX.x -= k * k * 0.1 * (1.0 + w * 0.4);\n\tVERTEX.y -= k * 0.08 * (1.0 + sin(TIME * 2.1 + ph));\n\tfold = w * k;\n}\n" \
			+ "void fragment() {\n\tALBEDO = col.rgb * (0.88 + 0.14 * fold);\n\tROUGHNESS = 0.9;\n}\n"
	var sm := ShaderMaterial.new()
	sm.shader = flag_shader
	sm.set_shader_parameter("col", col)
	sm.set_shader_parameter("ph", pos.x * 0.7 + pos.z * 0.3)
	fl.material_override = sm


# 帅旗：高杆大旗，旗面是该势力的名号或徽记
func _standard(pos: Vector3, f: String, h := 11.0) -> void:
	var em: Dictionary = Game.emblem(f)
	if b.type == "bandit" and not Game.factions.has(f):
		return
	var bg: Color = em.bg
	var fg: Color = em.fg
	var fw := 3.0
	var fh := 4.2
	var tail := 0.9
	_mesh(HumanoidScript.cyl(0.09, 0.11, h), Color("#3a2a1a"), pos + Vector3(0, h / 2, 0))
	_mesh(HumanoidScript.ball(0.2), Color("#d9b04a"), pos + Vector3(0, h + 0.1, 0))
	# 整面旗（底色、镶边、徽记、名号、旗脚）画成一张图贴在一块细分的布上，随风一起飘
	var pm := PlaneMesh.new()
	pm.size = Vector2(fw, fh + tail)
	pm.orientation = PlaneMesh.FACE_Z
	pm.subdivide_width = 14
	pm.subdivide_depth = 10
	var fl := _mesh(pm, bg, pos + Vector3(fw / 2 + 0.1, h - (fh + tail) / 2 - 0.2, 0))
	if std_shader == null:
		std_shader = Shader.new()
		std_shader.code = "shader_type spatial;\nrender_mode cull_disabled;\nuniform sampler2D tex : source_color, filter_linear, repeat_disable;\nuniform float ph = 0.0;\nvarying float fold;\n" \
			+ "void vertex() {\n\tfloat k = UV.x;\n\tfloat w = sin(TIME * 2.6 + ph - UV.x * 5.0 + UV.y * 1.8);\n\tfloat w2 = sin(TIME * 4.3 + ph * 1.7 - UV.x * 9.0 - UV.y * 2.5);\n\tVERTEX.z += (w * 0.36 + w2 * 0.1) * k;\n\tVERTEX.x -= k * k * 0.22 * (1.0 + w * 0.4);\n\tVERTEX.y -= k * 0.16 * (1.0 + sin(TIME * 1.7 + ph));\n\tfold = (w + w2 * 0.4) * k;\n}\n" \
			+ "void fragment() {\n\tvec2 uv = UV;\n\tif (!FRONT_FACING) uv.x = 1.0 - uv.x;\n\tvec4 c = texture(tex, uv);\n\tif (c.a < 0.5) discard;\n\tALBEDO = c.rgb * (0.88 + 0.14 * fold);\n\tROUGHNESS = 0.9;\n}\n"
	var sm := ShaderMaterial.new()
	sm.shader = std_shader
	sm.set_shader_parameter("tex", _standard_tex(f, em, fw, fh, tail))
	sm.set_shader_parameter("ph", pos.x * 0.7 + pos.z * 0.3)
	fl.material_override = sm


var std_shader: Shader = null
var std_tex := {}


# 帅旗的旗面图：每个势力画一次
func _standard_tex(f: String, em: Dictionary, fw: float, fh: float, tail: float) -> Texture2D:
	if std_tex.has(f):
		return std_tex[f]
	var u := 128.0      # 每米多少像素
	var vp := SubViewport.new()
	vp.size = Vector2i(int(fw * u), int((fh + tail) * u))
	vp.transparent_bg = true
	vp.disable_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	var cv := FlagFace.new()
	cv.size = Vector2(vp.size)
	cv.bg = em.bg
	cv.fg = em.fg
	cv.text = Lang.fix(str(em.text))
	cv.shape = str(em.shape)
	cv.fw = fw
	cv.fh = fh
	cv.tail = tail
	cv.u = u
	vp.add_child(cv)
	add_child(vp)
	var t := vp.get_texture()
	std_tex[f] = t
	return t


class FlagFace extends Control:
	var bg: Color
	var fg: Color
	var text := ""
	var shape := ""
	var fw := 3.0
	var fh := 4.2
	var tail := 0.9
	var u := 128.0

	func _draw() -> void:
		var w := fw * u
		var hh := fh * u
		draw_rect(Rect2(0, 0, w, hh), bg)
		var edge := fg.lerp(bg, 0.25)
		draw_rect(Rect2(0, 0, w, 0.16 * u), edge)
		draw_rect(Rect2(0, hh - 0.16 * u, w, 0.16 * u), edge)
		for k in 3:      # 旗脚飘带
			draw_rect(Rect2((0.3 + k * 0.95) * u, hh - 1.0, 0.5 * u, tail * u), bg.darkened(0.15))
		var c := Vector2(w / 2, hh / 2 - 0.1 * u)
		match shape:
			"ring":
				draw_arc(c, 1.09 * u, 0.0, TAU, 64, fg, 0.18 * u, true)
			"disc":
				draw_circle(c, 1.0 * u, fg if text == "" else Color("#ffd24a"))
			"star":
				for k in 4:
					var d := Vector2.RIGHT.rotated(k * PI / 4) * 1.15 * u
					draw_line(c - d, c + d, fg, 0.3 * u, true)
				draw_circle(c, 0.45 * u, fg)
			"wheel":
				draw_arc(c, 1.0 * u, 0.0, TAU, 64, fg, 0.2 * u, true)
				for k in 6:
					var d := Vector2.RIGHT.rotated(k * PI / 6) * 1.0 * u
					draw_line(c - d, c + d, fg, 0.09 * u, true)
				draw_circle(c, 0.22 * u, fg)
		if text != "" and Game.font != null:
			var fs := int((2.4 if text.length() <= 1 else (1.32 if text.length() == 2 else 0.79)) * u)
			var asc: float = Game.font.get_ascent(fs)
			var dsc: float = Game.font.get_descent(fs)
			draw_string(Game.font, Vector2(0, c.y + (asc - dsc) / 2), text, HORIZONTAL_ALIGNMENT_CENTER, w, fs, fg)


# 城郭样式：跟着城池所在的文化区和年代走
func _arch() -> Dictionary:
	var cul: String = Game.culture_of(str(b.to))
	var era: String = Game.scenario
	var late := era == "suitang" or era == "wudai"
	var a := {"cul": cul, "merlon": "square", "tower": "pavilion", "homes": "gable", "hall": "chinese",
		"pillar": "#7a3524", "eave": "#4a443c", "dome": "#3a9a9a", "pal": {}}
	match cul:
		"han", "korea":
			if era == "zhanguo":      # 夯土城、茅茨土阶
				a.merge({"wall": "#b59a6a", "roof": "#7a6a44", "house": "#c2a878", "pillar": "#5a3a24", "eave": "#4a3a2a", "homes": "thatch"}, true)
		"wa":
			a.merge({"wall": "#8a6a48", "house": "#a88a62", "roof": "#7a6a44", "merlon": "spike", "pillar": "#5a3a24", "eave": "#5a4a34",
				"homes": "gable" if era == "wudai" else "thatch", "pal": {"pillar": "#6b4a2b", "wall": "#d8cdb4", "floor": "#7a6240"}}, true)
			if era == "wudai":
				a["roof"] = "#3a3a3c"
		"steppe":
			a.merge({"wall": "#8a7250", "merlon": "spike", "homes": "yurt", "hall": "yurt", "pillar": "#5a3a24", "eave": "#6a5a44",
				"house": "#e6dcc4", "roof": "#c8b890", "pal": {"pillar": "#6b4a2b", "wall": "#d8cdb4", "floor": "#7a6a4a"}}, true)
		"xiyu":
			a.merge({"wall": "#c2a070", "house": "#cdb080", "roof": "#b89a68", "tower": "block", "homes": "flat", "merlon": "step",
				"hall": "dome" if era == "wudai" else "fort", "pal": {"pillar": "#a8703a", "wall": "#c2a070", "floor": "#8a7250"}}, true)
		"tibet":
			a.merge({"wall": "#e6e0d2", "house": "#ece6d8", "roof": "#6a2a22", "tower": "block", "homes": "flat", "hall": "fort",
				"pal": {"pillar": "#9a2418", "wall": "#e6e0d2", "floor": "#6a4a3a"}}, true)
		"india":
			a.merge({"wall": "#b4654a", "house": "#d8c4a0", "roof": "#a85a3a", "tower": "block", "homes": "flat", "hall": "shikhara",
				"merlon": "round", "dome": "#d8c4a0", "pal": {"pillar": "#b4654a", "wall": "#a85a44", "floor": "#6a4a3a"}}, true)
		"sea":
			a.merge({"wall": "#8a5a44", "house": "#a88a62", "roof": "#8a7a4a", "tower": "pavilion", "homes": "stilt", "hall": "shikhara",
				"merlon": "spike", "pillar": "#5a3a24", "eave": "#6a5a34", "pal": {"pillar": "#6b4a2b", "wall": "#8a5a44", "floor": "#5a4030"}}, true)
		"persia":
			a.merge({"wall": "#c8a878", "house": "#d4bc90", "roof": "#c2a878", "tower": "block", "merlon": "step",
				"homes": "dome" if era == "wudai" else "flat", "hall": "dome" if late else "column",
				"pal": {"pillar": "#d8c8a0", "wall": "#3f8a8a" if late else "#c8a878", "floor": "#8a7a5c"}}, true)
		"arab":
			a.merge({"wall": "#d8c8a0", "house": "#e6dcc0", "roof": "#d0c0a0", "tower": "block", "merlon": "step",
				"homes": "dome" if era == "wudai" else "flat", "hall": "dome" if era == "wudai" else "fort", "dome": "#3f8f5a",
				"pal": {"pillar": "#e6dcc0", "wall": "#d8c8a0", "floor": "#8a7a5c"}}, true)
		"north":
			if late:      # 石基木堡、茅顶长屋
				a.merge({"wall": "#8f8a80", "house": "#a89a80", "roof": "#7a6a44", "tower": "block", "homes": "thatch", "hall": "longhouse",
					"pillar": "#5a3a24", "eave": "#5a4a34", "pal": {"pillar": "#6b4a2b", "wall": "#8a7a62", "floor": "#6a5a44"}}, true)
			else:         # 土垒木栅
				a.merge({"wall": "#7a6448", "house": "#9a8662", "roof": "#8a7a4a", "merlon": "spike", "homes": "thatch", "hall": "longhouse",
					"pillar": "#5a3a24", "eave": "#6a5a34", "pal": {"pillar": "#6b4a2b", "wall": "#8a7250", "floor": "#6a5a44"}}, true)
		"rome":
			a.merge({"wall": "#d8d0bc", "house": "#e0d4bc", "roof": "#b4553a", "tower": "block", "homes": "gable",
				"hall": "dome" if late else "column", "dome": "#b4553a" if late else "#d8d0bc",
				"pal": {"pillar": "#e6e0d0", "wall": "#cfc6b0", "floor": "#8a8478"}}, true)
	return a


func _build_wall() -> void:
	var stone := Color(str(bio.wall))
	var dark := Color(str(arch.eave))
	var pillar := Color(str(arch.pillar))
	var ge := GATE_X + 0.9      # 门洞边沿（墙身从这里起）
	var gi := GATE_X + 0.5      # 内门边沿
	# 城墙分左右两段，中间留出门洞
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(130.0 - ge, WALL_Y, 6)), stone, Vector3(sx * (130.0 + ge) / 2.0, WALL_Y / 2, -51))
	_mesh(HumanoidScript.box(Vector3(ge * 2.0, WALL_Y - 6.0, 6)), stone, Vector3(0, 6.0 + (WALL_Y - 6.0) / 2, -51))
	for i in 65:
		var mp := Vector3(-128 + i * 4.0, WALL_Y + 0.65, -48.4)
		_mesh(HumanoidScript.box(Vector3(2.0, 1.3, 0.8)), stone.lightened(0.08), mp)
		match str(arch.merlon):
			"step":      # 阶梯形雉堞
				_mesh(HumanoidScript.box(Vector3(1.0, 0.6, 0.8)), stone.lightened(0.08), mp + Vector3(0, 0.95, 0))
			"round":     # 圆顶雉堞
				_mesh(HumanoidScript.cyl(1.0, 1.0, 0.8, 12), stone.lightened(0.08), mp + Vector3(0, 0.65, 0)).rotation.x = PI / 2
			"spike":     # 木栅尖桩
				for dx in [-0.6, 0.6]:
					_mesh(HumanoidScript.cyl(0.0, 0.3, 1.4, 5), Color("#5a4028"), mp + Vector3(dx, 1.35, 0))
	_mesh(HumanoidScript.box(Vector3(260, 0.9, 0.5)), stone.darkened(0.1), Vector3(0, WALL_Y + 0.45, -53.75))   # 内侧女墙
	gate_node = Node3D.new()
	world.add_child(gate_node)
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(ge - 0.1, 6.0, 0.5)), Color("#3a2416"), Vector3(sx * ge / 2.0, 3.0, -48.2), gate_node)
		for k in 3:
			_mesh(HumanoidScript.box(Vector3(ge - 0.1, 0.25, 0.56)), Color("#2a2a2e"), Vector3(sx * ge / 2.0, 1.2 + k * 1.8, -48.2), gate_node)
	# 凹字形门阙：城门缩在两座突出的墩台之间，攻门的人三面受敌
	var pier := GATE_X + 5.4
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(5.0, WALL_Y + 2.6, 3.8)), stone.darkened(0.05), Vector3(sx * pier, (WALL_Y + 2.6) / 2, -46.3))
		_mesh(HumanoidScript.box(Vector3(5.6, 0.5, 4.4)), dark, Vector3(sx * pier, WALL_Y + 2.85, -46.3))
		for k in 3:
			_mesh(HumanoidScript.box(Vector3(1.0, 0.9, 0.6)), stone.lightened(0.08), Vector3(sx * pier + (k - 1) * 1.9, WALL_Y + 3.5, -44.6))
	# 瓮城：外门之内再围一圈墙，尽头才是内门
	var yh := 8.0
	var yd := -54.0 - (YARD_Z - 1.4)
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(1.4, yh, yd)), stone.darkened(0.04), Vector3(sx * (YARD_X + 0.7), yh / 2, -54.0 - yd / 2))
		_mesh(HumanoidScript.box(Vector3(1.9, 0.4, yd + 0.4)), dark, Vector3(sx * (YARD_X + 0.7), yh + 0.2, -54.0 - yd / 2))
		var bw := YARD_X + 1.4 - gi
		_mesh(HumanoidScript.box(Vector3(bw, yh, 1.4)), stone.darkened(0.04), Vector3(sx * (gi + bw / 2), yh / 2, YARD_Z - 0.7))
	_mesh(HumanoidScript.box(Vector3(gi * 2.0, yh - 5.6, 1.4)), stone.darkened(0.04), Vector3(0, 5.6 + (yh - 5.6) / 2, YARD_Z - 0.7))
	_mesh(HumanoidScript.box(Vector3(YARD_X * 2 + 3.2, 0.4, 1.9)), dark, Vector3(0, yh + 0.2, YARD_Z - 0.7))
	gate2_node = Node3D.new()
	world.add_child(gate2_node)
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(gi - 0.1, 5.6, 0.45)), Color("#3a2416"), Vector3(sx * gi / 2.0, 2.8, YARD_Z - 0.7), gate2_node)
		for k in 3:
			_mesh(HumanoidScript.box(Vector3(gi - 0.1, 0.22, 0.5)), Color("#2a2a2e"), Vector3(sx * gi / 2.0, 1.1 + k * 1.7, YARD_Z - 0.7), gate2_node)
	# 城楼架在柱子上，不挡城头走道
	for x in [0.0, -60.0, 60.0, -120.0, 120.0]:
		var w := 30.0 if x == 0.0 else 11.0
		var blk: bool = str(arch.tower) == "block"
		for px in [-w / 2 + 0.6, w / 2 - 0.6]:
			for pz in [-48.6, -53.4]:
				_mesh(HumanoidScript.cyl(0.5, 0.55, 4.0, 10) if blk else HumanoidScript.cyl(0.3, 0.3, 4.0), stone.darkened(0.08) if blk else pillar, Vector3(x + px, WALL_Y + 2.0, pz))
		if blk:      # 石砌平顶敌楼，顶上再起一圈雉堞
			_mesh(HumanoidScript.box(Vector3(w + 2, 1.0, 8)), stone, Vector3(x, WALL_Y + 4.5, -51))
			var n_m := int((w + 2) / 2.4)
			for k in n_m:
				var cx: float = float(x) - (w + 2) / 2 + 1.0 + k * (w / maxf(1.0, n_m - 1.0))
				for cz in [-47.3, -54.7]:
					_mesh(HumanoidScript.box(Vector3(1.2, 1.0, 0.6)), stone.lightened(0.08), Vector3(cx, WALL_Y + 5.5, cz))
			if str(arch.hall) == "dome" and x == 0.0:
				var dm := _mesh(HumanoidScript.ball(1.0), Color(str(arch.dome)), Vector3(x, WALL_Y + 5.0, -51))
				dm.scale = Vector3(4.6, 3.6, 3.2)
		else:
			_mesh(HumanoidScript.box(Vector3(w + 4, 0.6, 11)), dark, Vector3(x, WALL_Y + 4.3, -51))
			_mesh(HumanoidScript.box(Vector3(w - 4, 2.4, 6)), pillar, Vector3(x, WALL_Y + 5.8, -51))
			_mesh(HumanoidScript.box(Vector3(w, 0.6, 9)), dark, Vector3(x, WALL_Y + 7.3, -51))
		if x == 0.0:      # 城门楼两侧：守方帅旗
			_standard(Vector3(-w / 2 - 2.5, WALL_Y, -50), str(b.def_f))
			_standard(Vector3(w / 2 + 2.5, WALL_Y, -50), str(b.def_f))
		else:
			_banner(Vector3(x + w / 2 + 1.5, WALL_Y, -50), colors[1])
	# 护城河：中等以上的城才有，大漠里没有。城门前是石桥，各云梯位有攻方搭的壕桥
	moat = int(Game.cities[b.to].size) >= 2 and not str(bio.name).contains("漠")
	if moat:
		var water := Color("#3f7fae") if not bio.snow else Color("#9fc4d8")
		var mz := (MOAT_Z0 + MOAT_Z1) / 2.0
		var mw := MOAT_Z1 - MOAT_Z0
		_mesh(HumanoidScript.box(Vector3(260, 0.06, mw)), water, Vector3(0, 0.02, mz)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for ez in [MOAT_Z0 - 0.2, MOAT_Z1 + 0.2]:
			_mesh(HumanoidScript.box(Vector3(260, 0.3, 0.4)), stone.darkened(0.15), Vector3(0, 0.1, ez))
		var bx := GATE_X + 0.7      # 石桥和城门一样宽
		bridges.append([-bx, bx])
		_mesh(HumanoidScript.box(Vector3(bx * 2.0, 0.3, mw + 1.4)), stone.lightened(0.05), Vector3(0, 0.12, mz))
		for sx in [-1.0, 1.0]:
			_mesh(HumanoidScript.box(Vector3(0.35, 0.8, mw + 1.4)), stone, Vector3(sx * bx, 0.55, mz))
		for x in LADDER_X:
			bridges.append([x - 1.6, x + 1.6])
			_mesh(HumanoidScript.box(Vector3(3.2, 0.16, mw + 1.0)), Color("#6b4a2b"), Vector3(x, 0.1, mz))
			for k in 5:
				_mesh(HumanoidScript.box(Vector3(3.3, 0.05, 0.12)), Color("#4a3322"), Vector3(x, 0.2, MOAT_Z0 - 0.2 + k * (mw + 0.4) / 4.0))
	# 云梯（攻方架起后才出现）与内侧马道
	for x in LADDER_X:
		links.append({"kind": "ladder", "a": Vector3(x, 0, -45.2), "b": Vector3(x, WALL_Y, -49.7), "t": 2.6, "za": 0, "zb": 1, "up": false})
		var top := Vector3(x, WALL_Y, -52.9)
		var bot := Vector3(x, 0, -58.5)
		links.append({"kind": "stairs", "a": top, "b": bot, "t": 1.8, "za": 1, "zb": 2, "up": true})
		var ramp := _mesh(HumanoidScript.box(Vector3(2.4, 0.3, top.distance_to(bot) + 1.0)), stone.darkened(0.12), (top + bot) / 2 + Vector3(0, -0.25, -0.3))
		ramp.look_at(bot + Vector3(0, -0.25, -0.3))
		_mesh(HumanoidScript.box(Vector3(2.4, WALL_Y * 0.5, 2.6)), stone.darkened(0.12), Vector3(x, WALL_Y * 0.25, -55.2))


# 国都的殿堂按城池规模分三等：小城是木构的府衙正堂，中城是王府，大城是重檐列柱的皇宫大殿
const HALLS := {
	1: {"name": "府衙", "w": 16.0, "back": -22.0, "front": 28.0, "h": 7.5, "rows": [9.5], "gap": 7.0,
		"pillar": "#6b4a2b", "wall": "#8a7a5c", "floor": "#6a5a44", "carpet": false, "dais": 0.3, "grand": false},
	2: {"name": "王府", "w": 21.0, "back": -30.0, "front": 36.0, "h": 10.5, "rows": [12.5], "gap": 8.0,
		"pillar": "#8a2a1e", "wall": "#8a3a2a", "floor": "#5a3a2a", "carpet": true, "dais": 0.6, "grand": false},
	3: {"name": "皇宫", "w": 30.0, "back": -40.0, "front": 48.0, "h": 14.0, "rows": [11.5, 22.0], "gap": 8.0,
		"pillar": "#9a2418", "wall": "#8a2a1e", "floor": "#4a2e22", "carpet": true, "dais": 1.0, "grand": true},
}
var hall := {}


func _build_palace() -> void:
	hall = HALLS[clampi(int(Game.cities[b.to].size), 1, 3)].duplicate()
	hall.merge(arch.get("pal", {}), true)
	hall["name"] = Game.hall_name(str(b.to))
	var w: float = hall.w
	var back: float = hall.back
	var front: float = hall.front
	var h: float = hall.h
	var grand: bool = hall.grand
	x_lim = w - 1.0
	z_min = back + 1.0
	z_max = front - 2.0
	var red := Color(str(hall.pillar))
	var wallc := Color(str(hall.wall))
	var gold := Color("#d9b04a")
	var stone := Color("#6f685c")
	var mid := (back + front) / 2.0
	var ln := front - back + 16.0
	var floor := _mesh(HumanoidScript.box(Vector3(w * 2 + 20, 0.2, ln + 20)), Color(str(hall.floor)), Vector3(0, -0.1, mid))
	floor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if hall.carpet:
		_mesh(HumanoidScript.box(Vector3(6 if grand else 4, 0.03, front - back)), Color("#a8321e"), Vector3(0, 0.02, mid)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if grand:
			for sx in [-1.0, 1.0]:
				_mesh(HumanoidScript.box(Vector3(0.3, 0.035, front - back)), gold, Vector3(sx * 3.2, 0.02, mid)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(1.2, h, ln)), wallc, Vector3(sx * (w + 1.0), h / 2, mid))
		_mesh(HumanoidScript.box(Vector3(1.4, 1.2, ln)), stone, Vector3(sx * (w + 0.9), 0.6, mid))
		for px in hall.rows:
			var z := back + 4.0
			while z < front - 2.0:
				var r := 0.6 if grand else (0.5 if hall.carpet else 0.38)
				_mesh(HumanoidScript.cyl(r * 0.92, r, h, 12), red, Vector3(sx * px, h / 2, z))
				_mesh(HumanoidScript.cyl(r * 1.4, r * 1.4, 0.5, 12), stone, Vector3(sx * px, 0.25, z))
				if hall.carpet:
					_mesh(HumanoidScript.cyl(r * 1.25, r, 0.5, 12), gold, Vector3(sx * px, h - 0.4, z))
				if grand:
					_mesh(HumanoidScript.cyl(r * 1.03, r * 1.03, 0.25, 12), gold, Vector3(sx * px, h * 0.5, z))
				_solid(Vector3(sx * px, 2.0, z), Vector3(r * 2.2, 4, r * 2.2))
				_mesh(HumanoidScript.box(Vector3(1.3, minf(3.2, h * 0.3), 0.05)), colors[1], Vector3(sx * (w + 0.3), h * 0.58, z + hall.gap / 2))     # 壁上挂旗
				z += float(hall.gap)
		var lz := back + 6.0
		while lz < front - 4.0:      # 灯
			var lx: float = sx * (w - 2.0)
			_mesh(HumanoidScript.cyl(0.07, 0.1, 2.4), Color("#3a2a1a"), Vector3(lx, 1.2, lz))
			_mesh(HumanoidScript.box(Vector3(0.5, 0.6, 0.5)), Color("#e8a83a"), Vector3(lx, 2.7, lz))
			lz += 13.0 if hall.carpet else 16.0
		if grand:      # 殿前两尊铜鼎
			var dz := front - 8.0
			_mesh(HumanoidScript.cyl(1.1, 0.8, 1.2, 10), Color("#6a5a34"), Vector3(sx * 5.5, 1.3, dz))
			for k in 3:
				var a := TAU * k / 3.0
				_mesh(HumanoidScript.cyl(0.12, 0.12, 0.8, 6), Color("#6a5a34"), Vector3(sx * 5.5 + cos(a) * 0.7, 0.4, dz + sin(a) * 0.7))
			_solid(Vector3(sx * 5.5, 1.0, dz), Vector3(2.2, 2, 2.2))
	var bz := back - 2.0
	while bz < front + 4.0:      # 横梁
		_mesh(HumanoidScript.box(Vector3(w * 2 + 3, 0.7, 0.7)), red.darkened(0.25), Vector3(0, h + 0.2, bz))
		if grand:
			_mesh(HumanoidScript.box(Vector3(w * 2 + 3, 0.25, 0.9)), gold.darkened(0.2), Vector3(0, h - 0.4, bz))
		bz += float(hall.gap)
	_mesh(HumanoidScript.box(Vector3(w * 2 + 3, h, 1.2)), wallc, Vector3(0, h / 2, back - 8.0))
	var door := 8.0 if grand else 6.0
	for sx in [-1.0, 1.0]:      # 殿门两侧
		_mesh(HumanoidScript.box(Vector3(w + 1.0 - door, h, 1.2)), wallc, Vector3(sx * (door + (w + 1.0 - door) / 2), h / 2, front + 4.0))
	_mesh(HumanoidScript.box(Vector3(door * 2, h * 0.3, 1.2)), wallc, Vector3(0, h * 0.85, front + 4.0))
	# 高台与座位：府衙是一张公案，王府、皇宫是宝座与屏风
	var dh: float = hall.dais
	var dzc := back - 3.5
	var dw := w * (1.2 if grand else 1.0)
	_mesh(HumanoidScript.box(Vector3(dw, dh, 9)), stone, Vector3(0, dh / 2, dzc))
	if grand:
		for k in 3:      # 丹陛
			_mesh(HumanoidScript.box(Vector3(dw * 0.6, dh * (0.75 - k * 0.25), 1.2)), stone.lightened(0.12), Vector3(0, dh * (0.75 - k * 0.25) / 2, dzc + 4.9 + k * 1.1))
	_solid(Vector3(0, 1.0, dzc), Vector3(dw, 2, 9))
	var seat := gold if hall.carpet else Color("#4a3322")
	var sc := 1.4 if grand else 1.0
	_mesh(HumanoidScript.box(Vector3(2.6 * sc, 0.7, 1.8)), seat, Vector3(0, dh + 0.35, dzc - 0.5))
	_mesh(HumanoidScript.box(Vector3(2.8 * sc, 2.6 * sc, 0.3)), seat, Vector3(0, dh + 1.3 * sc, dzc - 1.5))
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(0.3, 1.2, 1.8)), seat, Vector3(sx * 1.45 * sc, dh + 0.9, dzc - 0.5))
	if hall.carpet:
		var sw := 9.0 * sc
		_mesh(HumanoidScript.box(Vector3(sw, h * 0.55, 0.25)), Color("#2a2420"), Vector3(0, dh + h * 0.3, dzc - 3.2))
		_mesh(HumanoidScript.box(Vector3(sw - 0.6, h * 0.5, 0.1)), (gold.darkened(0.15) if grand else colors[1].darkened(0.2)), Vector3(0, dh + h * 0.3, dzc - 3.0))
		_mesh(HumanoidScript.cyl(1.4 * sc, 1.4 * sc, 0.06, 20), Color("#a8321e") if grand else gold, Vector3(0, dh + h * 0.33, dzc - 2.9), null).rotation.x = PI / 2
	else:
		_mesh(HumanoidScript.box(Vector3(3.6, 0.9, 1.2)), Color("#3a2a1a"), Vector3(0, dh + 0.45, dzc + 1.6))       # 公案
		_mesh(HumanoidScript.box(Vector3(5.0, 1.4, 0.1)), Color("#2a2420"), Vector3(0, h * 0.72, dzc - 4.2))         # 匾额
		_mesh(HumanoidScript.box(Vector3(4.6, 1.0, 0.12)), gold.darkened(0.3), Vector3(0, h * 0.72, dzc - 4.15))


func _solid(pos: Vector3, sz: Vector3) -> void:
	var sb := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bx := BoxShape3D.new()
	bx.size = sz
	cs.shape = bx
	sb.add_child(cs)
	sb.position = pos
	sb.collision_layer = 3      # 第 2 层：人跳在半空时只认墙，不认人
	world.add_child(sb)


# 城里怎么排：看是哪一方水土、哪个年代。中原先秦是大块的闾里，汉唐是方正的里坊，五代以后坊墙倒了、成了街巷；
# 西域、波斯、大食、天竺、吐蕃是挤挤挨挨的土城迷巷；罗马是方格街区；草原是散开的毡帐；倭、北地、南洋是疏落的村寨。
# 同一种排法，每座城的排数、宽窄、巷子位置也各不相同（按城名定，同一座城每次一样）。
func _plan_city(rng: RandomNumberGenerator) -> void:
	var cul := str(arch.cul)
	var era: String = Game.scenario
	var size := int(Game.cities[b.to].size) if Game.cities.has(str(b.to)) else 2
	plan = "fang"
	if str(arch.homes) == "yurt":
		plan = "camp"
	elif cul in ["xiyu", "persia", "arab", "india", "tibet"]:
		plan = "maze"
	elif cul in ["wa", "north", "sea"]:
		plan = "village"
	elif cul == "rome":
		plan = "insula"
	elif era == "wudai":
		plan = "jie"
	elif era == "zhanguo":
		plan = "lv"
	if str(b.get("plan", "")) != "":
		plan = str(b.plan)
	var depths: Array = [8.0, 5.7, 5.7]
	var streets: Array = [8.0, 2.6]
	var ncol := 4            # > 0：等宽几列（左右对称）；0：宽窄随意，左右各排各的
	var wr := [7.0, 12.0]    # 院落宽
	var lr := [3.0, 3.0]     # 巷子宽
	ave = 8.2
	ward_walls = false
	match plan:
		"fang":
			ward_walls = true
			if size <= 1:
				depths = [9.5, 9.5]
				streets = [7.0]
				ncol = 3
			elif rng.randf() < 0.5:
				depths = [7.0, 6.2, 6.2]
				streets = [7.0, 3.0]
		"lv":
			ward_walls = true
			depths = [11.0, 11.0]
			streets = [8.0]
			ncol = 3
			lr = [3.6, 3.6]
		"jie":
			depths = [5.0, 5.0, 5.0, 5.0]
			streets = [3.0, 4.4, 2.6] if rng.randf() < 0.5 else [4.4, 2.6, 3.0]
			ncol = 0
			wr = [7.0, 12.5]
			lr = [2.6, 3.4]
			ave = 7.4
		"insula":
			depths = [6.6, 6.6, 6.6]
			streets = [5.0, 5.0]
			ncol = 4 if size >= 2 else 3
			lr = [4.2, 4.2]
			ave = 9.0
		"maze":
			if rng.randf() < 0.5:
				depths = [6.5, 4.6, 5.2, 4.8]
				streets = [2.4, 4.0, 2.4]
			else:
				depths = [5.0, 7.5, 6.0]
				streets = [2.8, 4.6]
			ncol = 0
			wr = [5.0, 11.0]
			lr = [2.2, 2.8]
			ave = 7.0
		"village":
			depths = [6.0, 6.0, 6.0]
			streets = [5.5, 5.5]
			ncol = 0
			wr = [6.0, 9.0]
			lr = [4.0, 7.5]
			ave = 9.5
		"camp":
			depths = [5.6, 5.6, 5.6]
			streets = [6.4, 6.4]
			ncol = 0
			wr = [5.6, 5.6]
			lr = [6.0, 10.0]
			ave = 10.5
	ave += 4.0      # 中央大街加宽：两道门都宽了，街也得容得下
	# 城大了，屋舍不跟着放大：院落反而小一号，多排几列、多排几排，街巷就多出来了
	if plan != "camp":      # 毡帐一格一顶，大小不动
		wr = [maxf(4.0, float(wr[0]) * 0.65), maxf(5.0, float(wr[1]) * 0.65)]
	if ncol > 0:
		ncol = maxi(ncol, int((CITY_X - 4.4 - ave + float(lr[0])) / (5.5 + float(lr[0]))))
	rows.clear()
	bands.clear()
	nooks.clear()
	# 纵深加大了：院落略浅一些，照原来的排法一排排往里接着排，排满为止
	var d2: Array = []
	var s2: Array = []
	var acc := 0.0
	var k := 0
	while true:
		var d := float(depths[k % depths.size()]) * 0.8
		if acc + d > CITY_DEEP:
			break
		d2.append(d)
		acc += d
		var st := float(streets[k % streets.size()])
		if acc + st + float(depths[(k + 1) % depths.size()]) * 0.8 > CITY_DEEP:
			break
		s2.append(st)
		acc += st
		k += 1
	depths = d2
	streets = s2
	var z := YARD_Z - 6.0
	bands.append([-55.4, z, YARD_Z - 3.6])
	for ri in depths.size():
		var row := {"z0": z, "z1": z - float(depths[ri]), "cells": [], "lanes": [0.0]}
		var half: Array = []      # 等宽时先排一边，另一边照抄
		for sg in [1.0, -1.0]:
			var spans: Array = []
			if ncol > 0:
				if sg < 0.0:
					spans = half
				else:
					var w: float = (CITY_X - 4.4 - ave - (ncol - 1) * float(lr[0])) / ncol
					for ci in ncol:
						spans.append([ave + ci * (w + float(lr[0])), ave + ci * (w + float(lr[0])) + w])
					half = spans
			else:
				var x := ave + rng.randf_range(0.0, 1.2)
				while true:
					var w2 := rng.randf_range(float(wr[0]), float(wr[1]))
					if x + w2 > CITY_X - 3.0:
						w2 = CITY_X - 3.0 - x
						if w2 < float(wr[0]) * 0.8:
							break
					if plan == "maze" and spans.size() == 2 and ri == 1 and sg > 0.0:
						x += w2 + float(lr[0])      # 留一块空场：巷子里的小广场
						spans.append([])
						continue
					spans.append([x, x + w2])
					x += w2 + rng.randf_range(float(lr[0]), float(lr[1]))
					if x > CITY_X - 3.0 - float(wr[0]) * 0.8:
						break
			var prev := -1.0
			var last := ave
			for sp in spans:
				if sp.is_empty():
					continue
				row.cells.append([sp[0], sp[1]] if sg > 0.0 else [-sp[1], -sp[0]])
				if prev >= 0.0:
					row.lanes.append(sg * (prev + float(sp[0])) / 2.0)
				prev = float(sp[1])
				last = prev
			if last <= CITY_X - 2.5:
				row.lanes.append(sg * (last + CITY_X) / 2.0)      # 贴着城墙的环城巷
		rows.append(row)
		for lx in row.lanes:
			if lx != 0.0 and absf(lx) < CITY_X - 10.0:
				nooks.append(Vector3(lx, 0, (float(row.z0) + float(row.z1)) / 2.0))
		z = float(row.z1) - (float(streets[ri]) if ri < streets.size() else 0.0)
		if ri < streets.size():
			bands.append([float(row.z1), z, (float(row.z1) + z) / 2.0])
	bands.append([float(rows[-1].z1), CITY_Z, CITY_Z + 16.0])


# 城内：门内横街、中央大街、几条横街、府衙前广场；院落是一块块实心的障碍，中间是巷子
func _build_city(rng: RandomNumberGenerator) -> void:
	var wallc := Color(str(bio.wall))
	var housec := Color(str(bio.house))
	var roofc := Color(str(bio.roof))
	var clen := -54.0 - (CITY_Z - 3.0)      # 城内从城墙到后墙的进深
	var cmid := -54.0 - clen / 2.0
	var pave := _mesh(HumanoidScript.box(Vector3(CITY_X * 2.0 + 4.0, 0.06, clen)), Color("#8a8272") if not bio.snow else Color("#cfd4d8"), Vector3(0, 0.03, cmid))
	pave.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh(HumanoidScript.box(Vector3(CITY_X * 2.0 + 10.0, 7, 2)), wallc, Vector3(0, 3.5, CITY_Z - 2.0))
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(2, 7, clen)), wallc, Vector3(sx * (CITY_X + 2.0), 3.5, cmid))
	var fw := wallc.darkened(0.18)
	_plan_city(rng)
	var homes := str(arch.homes)
	var hk := -1
	for row in rows:
		var z0: float = row.z0
		var z1: float = row.z1
		var depth := absf(z1 - z0)
		var zc := (z0 + z1) / 2
		for sx in [1.0]:
			for cell in row.cells:      # 每座院落一个实心块；院落之间就是巷子
				hk += 1
				var wc: float = (cell[0] + cell[1]) / 2.0
				var ww: float = cell[1] - cell[0]
				_solid(Vector3(wc, 2.0, zc), Vector3(ww, 4, depth))
				if ward_walls or homes == "stilt":      # 坊墙；干栏底下是空的，围一圈篱笆才看得出过不去
					var wcol := fw if ward_walls else Color("#6b4a2b")
					var wh := 2.3 if ward_walls else 1.3
					for fz in [z0 - 0.2, z1 + 0.2]:
						_mesh(HumanoidScript.box(Vector3(ww, wh, 0.4 if ward_walls else 0.15)), wcol, Vector3(wc, wh / 2, fz))
					for fx in [cell[0] + 0.2, cell[1] - 0.2]:
						_mesh(HumanoidScript.box(Vector3(0.4 if ward_walls else 0.15, wh, depth)), wcol, Vector3(fx, wh / 2, zc))
					if ward_walls:
						_mesh(HumanoidScript.box(Vector3(ww + 0.3, 0.16, depth + 0.3)), roofc.darkened(0.1), Vector3(wc, 2.36, zc)).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var hw := ww - (1.0 if ward_walls else 0.3)
				var hh := rng.randf_range(3.0, 4.4)
				var c := Vector3(wc, 0, zc)
				var hc := housec.darkened(rng.randf() * 0.12)
				var hd := depth - (1.0 if ward_walls else 0.3)      # 屋身的进深
				var door_z := (depth / 2 - 0.02) * (1.0 if hk % 2 == 0 else -1.0)
				if homes == "yurt":          # 毡帐：营地里一格一顶
					for dz in ([0.0] if plan == "camp" else [-depth * 0.24, depth * 0.24]):
						var yr := (minf(ww, depth) * 0.5 - 0.1) if plan == "camp" else minf(hw, depth * 0.5) * 0.42
						_mesh(HumanoidScript.cyl(yr, yr, 2.2, 14), hc, c + Vector3(0, 1.1, dz))
						_mesh(HumanoidScript.cyl(0.5, yr * 1.06, 1.4, 14), roofc, c + Vector3(0, 2.9, dz))
						_mesh(HumanoidScript.cyl(yr * 1.02, yr * 1.02, 0.18, 14), colors[1].darkened(0.2), c + Vector3(0, 2.1, dz))
					continue
				if homes == "stilt":         # 干栏：架空的茅屋
					for px in [-hw * 0.4, hw * 0.4]:
						for pz in [-depth * 0.38, depth * 0.38]:
							_mesh(HumanoidScript.cyl(0.18, 0.18, 1.8, 6), Color("#4a3322"), c + Vector3(px, 0.9, pz))
					_mesh(HumanoidScript.box(Vector3(hw, hh * 0.7, hd)), hc, c + Vector3(0, 1.8 + hh * 0.35, 0))
					var sr := _mesh(HumanoidScript.cyl(0.0, 1.0, 1.0, 4), roofc, c + Vector3(0, 1.8 + hh * 0.7 + 1.4, 0))
					sr.rotation.y = PI / 4
					sr.scale = Vector3(hw * 0.85, 2.8, depth * 0.85)
					continue
				_mesh(HumanoidScript.box(Vector3(hw, hh, hd)), hc, c + Vector3(0, hh / 2, 0))
				if homes == "flat" or homes == "dome":      # 平顶土屋，或其上起穹顶
					_mesh(HumanoidScript.box(Vector3(hw + 0.2, 0.35, hd + 0.2)), roofc, c + Vector3(0, hh + 0.17, 0))
					if homes == "dome" and hk % 2 == 0:
						var dm := _mesh(HumanoidScript.ball(1.0), Color(str(arch.dome)) if hk == 0 else hc.lightened(0.1), c + Vector3(0, hh + 0.2, 0))
						dm.scale = Vector3(hw * 0.32, 1.9, depth * 0.3)
					elif hk % 2 == 1:
						_mesh(HumanoidScript.box(Vector3(hw * 0.45, 1.6, depth * 0.4)), hc.darkened(0.06), c + Vector3(hw * 0.15, hh + 1.1, depth * 0.1))
				else:
					var roof := _mesh(HumanoidScript.cyl(0.0, 1.0, 1.0, 4), roofc, c + Vector3(0, hh + (1.3 if homes == "thatch" else 0.9), 0))
					roof.rotation.y = PI / 4
					roof.scale = Vector3(hw * 0.78, 2.6 if homes == "thatch" else 1.8, depth * 0.78)
				_mesh(HumanoidScript.box(Vector3(1.2, 2.0, 0.1)), Color("#3a2416"), c + Vector3(0, 1.0, door_z))
	# 府衙
	var hall := Vector3(0, 0, CITY_Z + 6.0)
	_solid(hall + Vector3(0, 3, 0), Vector3(26, 6, 9))
	_mesh(HumanoidScript.box(Vector3(28, 1.0, 11)), wallc.darkened(0.1) if str(arch.hall) != "chinese" else Color("#8d8576"), hall + Vector3(0, 0.5, 0))
	match str(arch.hall):
		"column":      # 列柱神殿
			var marble := wallc.lightened(0.12)
			_mesh(HumanoidScript.box(Vector3(22, 5.6, 6)), marble.darkened(0.08), hall + Vector3(0, 3.8, -1.0))
			for k in 8:
				_mesh(HumanoidScript.cyl(0.5, 0.58, 5.6, 12), marble, hall + Vector3(-12.25 + k * 3.5, 3.8, 4.0))
			_mesh(HumanoidScript.box(Vector3(29, 0.9, 12)), marble, hall + Vector3(0, 7.05, 0))
			var ped := _mesh(HumanoidScript.cyl(0.0, 1.0, 1.0, 4), roofc, hall + Vector3(0, 8.6, 0))
			ped.rotation.y = PI / 4
			ped.scale = Vector3(20.5, 2.2, 8.5)
		"dome":        # 穹顶大殿，两侧高塔
			_mesh(HumanoidScript.box(Vector3(22, 6, 8.5)), housec, hall + Vector3(0, 4.0, 0))
			_mesh(HumanoidScript.box(Vector3(6, 7.4, 9.0)), housec.lightened(0.08), hall + Vector3(0, 4.7, 0))
			_mesh(HumanoidScript.box(Vector3(3.2, 5.0, 0.3)), Color("#2a2420"), hall + Vector3(0, 3.5, 4.5))
			var dm := _mesh(HumanoidScript.ball(1.0), Color(str(arch.dome)), hall + Vector3(0, 7.2, 0))
			dm.scale = Vector3(6.2, 5.2, 4.2)
			_mesh(HumanoidScript.cyl(0.0, 0.25, 1.6, 6), Color("#d9b04a"), hall + Vector3(0, 13.0, 0))
			for sx in [-1.0, 1.0]:
				_mesh(HumanoidScript.cyl(0.6, 0.8, 12.0, 10), housec.lightened(0.05), hall + Vector3(sx * 13.0, 7.0, 0))
				_mesh(HumanoidScript.cyl(1.0, 1.0, 0.4, 10), housec.darkened(0.1), hall + Vector3(sx * 13.0, 11.0, 0))
				var md := _mesh(HumanoidScript.ball(1.0), Color(str(arch.dome)), hall + Vector3(sx * 13.0, 13.0, 0))
				md.scale = Vector3(0.9, 1.3, 0.9)
		"shikhara":    # 层叠塔庙
			for k in 5:
				_mesh(HumanoidScript.box(Vector3(20 - k * 3.6, 2.0, 8.6 - k * 1.3)), wallc.lightened(0.04 * k), hall + Vector3(0, 2.0 + k * 2.0, 0))
				_mesh(HumanoidScript.box(Vector3(20.6 - k * 3.6, 0.3, 9.2 - k * 1.3)), wallc.darkened(0.15), hall + Vector3(0, 3.0 + k * 2.0, 0))
			_mesh(HumanoidScript.cyl(0.0, 1.6, 3.0, 8), Color("#d9b04a"), hall + Vector3(0, 12.6, 0))
			for sx in [-1.0, 1.0]:
				_mesh(HumanoidScript.cyl(0.0, 1.4, 4.5, 8), wallc.lightened(0.06), hall + Vector3(sx * 11.5, 4.2, 0))
		"yurt":        # 汗帐
			_mesh(HumanoidScript.cyl(8.0, 8.0, 4.0, 20), housec, hall + Vector3(0, 3.0, 0))
			_mesh(HumanoidScript.cyl(1.0, 8.5, 3.6, 20), roofc, hall + Vector3(0, 6.8, 0))
			_mesh(HumanoidScript.cyl(8.1, 8.1, 0.5, 20), colors[1], hall + Vector3(0, 4.6, 0))
			_mesh(HumanoidScript.cyl(1.1, 1.1, 0.4, 12), Color("#d9b04a"), hall + Vector3(0, 8.8, 0))
			_mesh(HumanoidScript.box(Vector3(2.6, 3.2, 0.3)), colors[1].darkened(0.3), hall + Vector3(0, 2.6, 8.0))
		"longhouse":   # 茅顶长屋
			_mesh(HumanoidScript.box(Vector3(24, 3.6, 8)), housec.darkened(0.1), hall + Vector3(0, 2.8, 0))
			var lr := _mesh(HumanoidScript.cyl(0.0, 1.0, 1.0, 4), roofc, hall + Vector3(0, 7.4, 0))
			lr.rotation.y = PI / 4
			lr.scale = Vector3(19.5, 5.6, 8.2)
			for sx in [-1.0, 1.0]:
				_mesh(HumanoidScript.box(Vector3(0.35, 5.0, 0.35)), Color("#4a3322"), hall + Vector3(sx * 2.0, 3.5, 4.2))
				_mesh(HumanoidScript.box(Vector3(0.3, 3.4, 0.3)), Color("#4a3322"), hall + Vector3(sx * 1.2, 9.4, 4.2)).rotation.z = -sx * 0.45
			_mesh(HumanoidScript.box(Vector3(2.6, 3.2, 0.3)), Color("#2a2420"), hall + Vector3(0, 2.6, 4.1))
		"fort":        # 层台碉楼
			_mesh(HumanoidScript.box(Vector3(24, 6, 8)), wallc, hall + Vector3(0, 4.0, 0))
			_mesh(HumanoidScript.box(Vector3(15, 3.6, 6.4)), wallc.lightened(0.06), hall + Vector3(0, 8.8, 0))
			_mesh(HumanoidScript.box(Vector3(15.4, 0.9, 6.8)), roofc, hall + Vector3(0, 10.9, 0))
			_mesh(HumanoidScript.box(Vector3(24.4, 0.8, 8.4)), roofc, hall + Vector3(0, 7.2, 0))
			for k in 7:
				_mesh(HumanoidScript.box(Vector3(0.9, 1.4, 0.2)), Color("#2a2420"), hall + Vector3(-9 + k * 3.0, 4.6, 4.05))
		_:
			_mesh(HumanoidScript.box(Vector3(24, 5, 8)), Color(str(arch.pillar)), hall + Vector3(0, 3.5, 0))
			_mesh(HumanoidScript.box(Vector3(29, 0.7, 12)), roofc, hall + Vector3(0, 6.3, 0))
			_mesh(HumanoidScript.box(Vector3(18, 2.2, 6)), Color(str(arch.pillar)), hall + Vector3(0, 7.7, 0))
			_mesh(HumanoidScript.box(Vector3(22, 0.7, 9)), roofc, hall + Vector3(0, 9.1, 0))
	_standard(Vector3(-16.5, 0, CITY_Z + 13.0), str(b.def_f), 9.0)
	_standard(Vector3(13.5, 0, CITY_Z + 13.0), str(b.def_f), 9.0)
	for sx in [-1.0, 1.0]:      # 街口灯柱
		for bd in bands:      # 每条横街口一对
			var z: float = bd[2]
			_mesh(HumanoidScript.cyl(0.08, 0.1, 2.6), Color("#3a2a1a"), Vector3(sx * (ave - 1.8), 1.3, z))
			_mesh(HumanoidScript.box(Vector3(0.4, 0.5, 0.4)), Color("#d8a03a"), Vector3(sx * (ave - 1.8), 2.7, z))


# 守军分兵：三成上城头（弓手优先），三成半留守城内，其余出城迎战；最强的武将坐镇府衙
func _garrison() -> void:
	# 玩家主持守城并选了城头迎击：全军不出城，一半上城头，其余（含骑兵、武将）在城内待命
	var hold: bool = defense == "wall" and bool(b.leads)
	var sol: Array = []
	var rest: Array = []
	for u in units[1]:
		if u.is_player:
			continue
		if not u.is_general and not u.mounted:
			sol.append(u)
		else:
			rest.append(u)
	sol.sort_custom(func(x, y): return int(x.weapon == "bow") > int(y.weapon == "bow"))
	var n := sol.size()
	var n_wall := int(n * (0.5 if hold else 0.3))
	var n_in := (n - n_wall) if hold else int(n * 0.35)
	for i in n_wall:
		sol[i].place(Vector3(lerpf(-CITY_X + 16.0, CITY_X - 16.0, (i + 0.5) / n_wall), WALL_Y, -49.9), 1)
	var mi := 0
	for i in n_in:
		if i % 4 == 3 and not nooks.is_empty():      # 四个里有一个伏在巷子里
			sol[n - 1 - i].place(nooks[(i / 4) % nooks.size()] + Vector3(0, 0, ((i / 4 / nooks.size()) % 3 - 1) * 1.3), 2)
		else:
			sol[n - 1 - i].place(Vector3((mi % 10 - 4.5) * 2.0, 0, YARD_Z - 20.0 - (mi / 10) * 2.4), 2)
			mi += 1
	var best = null
	for u in rest:
		if u.is_general and (best == null or u.war > best.war):
			best = u
	if best != null and n_in > 0:
		best.place(Vector3(0, 0, CITY_Z + 18.0), 2)
	if hold:
		var k := 0
		for u in rest:
			if u != best:
				u.place(Vector3((k % 4 - 1.5) * 2.8, 0, YARD_Z - 7.0 - (k / 4 % 5) * 2.6), 2)      # 中央大街上待命
				k += 1
	if defense == "wall":
		player.place(Vector3(6, WALL_Y, -51), 1)


func zone_name(z: int) -> String:
	return [Lang.t("城外"), Lang.t("城头"), Lang.t("城内")][z]


func enemy_in_zone(team: int, z: int) -> bool:
	for e in units[1 - team]:
		if not e.dead and e.zone == z and not e.fleeing:
			return true
	return false


func nearest_link(f, kind: String, raised_only := false, by_b := false):
	var best = null
	var best_d := INF
	for l in links:
		if l.kind != kind or (raised_only and not l.up):
			continue
		var d: float = f.position.distance_squared_to(l.b if by_b else l.a)
		if d < best_d:
			best_d = d
			best = l
	return best


# 攻方各队分头去不同的云梯，中间两架人多些
func ladder_for(f) -> Dictionary:
	var want: float = LADDER_X[[2, 3, 1, 4, 2, 3, 0, 5][f.get_instance_id() % 8]]
	for l in links:
		if l.kind == "ladder" and is_equal_approx(l.a.x, want):
			return l
	return nearest_link(f, "ladder")


func raise_ladder(l: Dictionary) -> void:
	if l.up:
		return
	l.up = true
	var a: Vector3 = l.a
	var top: Vector3 = l.b + Vector3(0, 0.6, 1.2)
	var n := Node3D.new()
	world.add_child(n)
	var ln := a.distance_to(top)
	for sx in [-1.0, 1.0]:
		_mesh(HumanoidScript.box(Vector3(0.09, 0.09, ln)), Color("#6b4a2b"), Vector3(sx * 0.38, 0, 0), n)
	for k in int(ln / 0.55):
		_mesh(HumanoidScript.box(Vector3(0.76, 0.06, 0.06)), Color("#7a5a3c"), Vector3(0, 0, -ln / 2 + 0.4 + k * 0.55), n)
	n.look_at_from_position((a + top) / 2, top)
	_msg(Lang.t("云梯架起！登城！"))
	Sfx.play_at("gate_hit", a, -4.0)


func hit_gate(power: float, inner := false) -> void:
	if inner:
		if gate2_open:
			return
		gate2_hp -= power
		last_hit_t = clock
		Sfx.play_at("gate_hit", Vector3(0, 0, YARD_Z))
		if gate2_hp <= 0.0:
			gate2_open = true
			gate2_node.queue_free()
			_planks(YARD_Z - 3.0, YARD_Z + 4.0)
			_msg(Lang.t("城门已破！杀入城中！"))
			Sfx.play("gate_break")
		return
	if gate_open:
		return
	gate_hp -= power
	last_hit_t = clock
	Sfx.play_at("gate_hit", Vector3(0, 0, -47))
	if gate_hp <= 0.0:
		gate_open = true
		gate_node.queue_free()
		_planks(-56.0, -45.0)
		_msg(Lang.t("外门已破！冲进瓮城，再破内门！"))
		Sfx.play("gate_break")


func _planks(z0: float, z1: float) -> void:      # 碎门板
	for k in 5:
		var pl := _mesh(HumanoidScript.box(Vector3(1.6, 0.12, 2.6)), Color("#3a2416"), Vector3(randf_range(-GATE_X, GATE_X), 0.08, randf_range(z0, z1)))
		pl.rotation.y = randf() * TAU


# 两道门都破了，城才算开
func breached() -> bool:
	return gate_open and gate2_open


# 过城门的路：对准门洞，穿瓮城，过内门。inward = 往城里去
func gate_path(p: Vector3, sx: float, inward: bool) -> Vector3:
	if inward:
		# 人在门洞的宽度以内就照直往里走，不在才靠到最近的门边——不再各找各的“车道”：
		# 从桥上下来的人原先要在门槛前横着换道，你往左我往右，顶成一堆谁也进不去
		var g1 := GATE_X - 0.7
		var gx := clampf(p.x, -g1, g1)
		if p.z > -47.0:      # 还在墙外（墙面在 -46.6）：被挤到门洞两旁的，先退回门前对正再进
			if absf(p.x) > GATE_X + 2.5 and absf(p.x) < GATE_X + 9.4 and p.z < -43.2:      # 贴着墙根过来：门阙的墩台挡着，从墩台外沿绕过去
				return Vector3(signf(p.x) * (GATE_X + 1.9), 0, -43.9)
			return Vector3(gx, 0, -45.2) if absf(p.x) > GATE_X - 0.2 else Vector3(gx, 0, -60.0)
		if p.z > YARD_Z + 2.5 and absf(p.x) > GATE_X - 0.5:
			return Vector3(gx, 0, YARD_Z + 2.0)
		return Vector3(gx, 0, YARD_Z - 4.0)
	if p.z < YARD_Z - 1.0:
		if absf(p.x) > GATE_X - 0.7 or p.z < YARD_Z - 4.5:
			return Vector3(clampf(p.x, -GATE_X + 1.1, GATE_X - 1.1), 0, YARD_Z - 3.4)
		return Vector3(p.x, 0, -60.0)
	if p.z < -56.5 and absf(p.x) > GATE_X - 0.5:
		return Vector3(clampf(p.x, -GATE_X + 1.1, GATE_X - 1.1), 0, -57.5)
	return Vector3(clampf(p.x, -GATE_X + 0.7, GATE_X - 0.7), 0, -44.0)


# 每半秒数一次：门洞与瓮城里挤了多少自己人，城头上站了多少守军
func _count_crowd() -> void:
	wall_men = 0
	for t in 2:
		var c := 0
		for u in units[t]:
			if u.dead:
				continue
			if u.zone == 0 and u.position.z < -43.5 and absf(u.position.x) < YARD_X + 1.0:
				c += 1
			elif t == 1 and u.zone == 1:
				wall_men += 1
		jam[t] = c >= JAM_N


# 城墙、门洞、城内的活动范围（代替碰撞体）。顺带更新所在区域。
func constrain(f) -> void:
	var p: Vector3 = f.position
	if f.zone == 1:
		p.x = clampf(p.x, -CITY_X + 2.0, CITY_X - 2.0)
		p.z = clampf(p.z, -53.2, -49.2)
	else:
		if f.zone == 0:
			if moat:
				if p.z >= MOAT_Z1:
					f.moat_side = 1
				elif p.z <= MOAT_Z0:
					f.moat_side = -1
				else:      # 河面上：在桥上就沿桥走，否则退回原来那一岸
					var on_bridge := false
					for br in bridges:
						if p.x > br[0] - 0.5 and p.x < br[1] + 0.5:
							p.x = clampf(p.x, br[0] + 0.25, br[1] - 0.25)
							on_bridge = true
							break
					if not on_bridge:
						p.z = (MOAT_Z1 + 0.02) if f.moat_side >= 0 else (MOAT_Z0 - 0.02)
			if p.z < -46.6:
				if not gate_open:
					p.z = -46.6      # 城门关着：谁也过不去
				elif p.z > -55.4:    # 墙身这一段只有门洞能过
					if absf(p.x) < GATE_X + 0.3:
						p.x = clampf(p.x, -GATE_X, GATE_X)
					else:
						p.z = -55.4 if f.yard else -46.6
				else:                # 瓮城里
					f.yard = true
					p.x = clampf(p.x, -YARD_X + 0.4, YARD_X - 0.4)
					if p.z < YARD_Z + 0.4:
						if gate2_open and absf(p.x) < GATE_X + 0.3:
							p.x = clampf(p.x, -GATE_X, GATE_X)
							if p.z < YARD_Z - 1.4:
								f.zone = 2
								f.yard = false
						else:
							p.z = YARD_Z + 0.4
			else:
				f.yard = false
				if p.z < -44.2 and absf(p.x) > GATE_X + 2.9 and absf(p.x) < GATE_X + 7.9:      # 门阙的墩台
					p.z = -44.2
			p.z = minf(p.z, 92.0)
		else:
			p.z = minf(p.z, -55.4)
			var ox := YARD_X + 1.4      # 瓮城的墙挡在门内横街当中
			var oz := YARD_Z - 1.4
			if absf(p.x) < ox and p.z > oz:
				if gate2_open and absf(p.x) < GATE_X + 0.3:
					p.x = clampf(p.x, -GATE_X, GATE_X)
					if p.z > YARD_Z + 0.4:
						f.zone = 0
						f.yard = true
				elif ox - absf(p.x) < p.z - oz:
					p.x = ox if p.x >= 0.0 else -ox
				else:
					p.z = oz
			p.z = maxf(p.z, (CITY_Z + 11.5) if absf(p.x) < 14.5 else CITY_Z)
			p.x = clampf(p.x, -CITY_X, CITY_X)
	f.position = p


# 城内认路：三条横街（门内横街、十字街、府前广场）靠中央大街相连，四片街坊是实心的。
# 不在同一条街上，就先回中央大街，再顺着大街走到对方那条横街。
func _street(z: float) -> int:      # 在第几条横街上（1 起）；0 = 不在横街上（在巷子里）
	for i in bands.size():
		var top: float = bands[i][0]
		var bot: float = bands[i][1]
		if (i == 0 or z <= top) and (i == bands.size() - 1 or z >= bot):
			return i + 1
	return 0


func _row_at(z: float) -> int:
	var best := 0
	var bd := INF
	for i in rows.size():
		var d := absf(z - (float(rows[i].z0) + float(rows[i].z1)) / 2.0)
		if d < bd:
			bd = d
			best = i
	return best


func _lane(ri: int, px: float, tx: float, here := false) -> float:      # 这一排里挑哪条巷子；here = 就认离 px 最近的
	if here and absf(px) < ave:      # 人就在中央大街上（大街宽了，不能光看离哪条巷子的中线近）
		return 0.0
	var best := 0.0
	var bd := INF
	for c in rows[ri].lanes:
		var d: float = absf(px - c) + (0.0 if here else absf(tx - c))
		if d < bd:
			bd = d
			best = c
	return best


func city_route(p: Vector3, t: Vector3) -> Vector3:
	var sp := _street(p.z)
	var st := _street(t.z)
	var ps := 1.0 if p.x >= 0.0 else -1.0
	var ts := 1.0 if t.x >= 0.0 else -1.0
	# 门内横街被瓮城隔成左右两半，只在瓮城背后那一条（z≈-67.6）连通
	if sp == 1 and p.z > YARD_Z - 2.2:
		if st == 1 and ps == ts and absf(t.x) >= YARD_X + 1.4:
			return t
		return Vector3(ps * maxf(absf(p.x), YARD_X + 2.4), 0, YARD_Z - 3.6)
	if sp == 1 and st == 1:
		if t.z > YARD_Z - 2.2:
			var tx := ts * maxf(absf(t.x), YARD_X + 2.4)
			return Vector3(tx, 0, YARD_Z - 3.6) if absf(p.x - tx) > 1.0 else t
		return t
	var aw := ave - 0.8
	if (sp != 0 and sp == st) or (absf(p.x) < aw and absf(t.x) < aw):
		return t
	# 把街和巷排成一条线：第 k 条横街在 k，第 r 排院落（及其间的巷子）在 r + 1.5
	var rt := _row_at(t.z)
	var tpos: float = float(st) if st != 0 else rt + 1.5
	if sp != 0:
		var inward: bool = tpos > float(sp)
		var ri := (sp - 1) if inward else (sp - 2)
		var nb := (sp + 1) if inward else (sp - 1)
		var c := _lane(ri, p.x, t.x)
		if st == 0 and ri == rt:      # 对方就在紧挨着的这排巷子里
			c = _lane(rt, t.x, t.x, true)
		var bx := clampf(p.x, -aw + 0.4, aw - 0.4) if c == 0.0 else c
		if absf(p.x - bx) > 0.6:
			return Vector3(bx, 0, bands[sp - 1][2])
		return Vector3(bx, 0, t.z) if (st == 0 and ri == rt) else Vector3(bx, 0, bands[nb - 1][2])
	# 人在巷子里：顺着脚下这条巷子，走到朝对方去的那条横街
	var rp := _row_at(p.z)
	var cl := _lane(rp, p.x, p.x, true)
	if st == 0 and rt == rp and absf(_lane(rt, t.x, t.x, true) - cl) < 0.1:
		return t
	var go_in: bool = tpos > rp + 1.5 or (st == 0 and rt == rp and absf(p.z - float(rows[rp].z1)) < absf(p.z - float(rows[rp].z0)))
	var nb2 := (rp + 2) if go_in else (rp + 1)
	return Vector3(clampf(p.x, -aw + 0.4, aw - 0.4) if cl == 0.0 else cl, 0, bands[nb2 - 1][2])


# 要去的地方隔着护城河时，先奔最顺路的桥。返回眼下该朝哪个点走。
func moat_route(p: Vector3, t: Vector3) -> Vector3:
	if siege and p.z < -55.4 and t.z < -55.4:
		if (absf(p.x) < YARD_X + 0.2 and p.z > YARD_Z - 0.2) or (absf(t.x) < YARD_X + 0.2 and t.z > YARD_Z - 0.2):
			return t      # 瓮城里是一块空地
		return city_route(p, t)
	if not moat:
		return t
	var ps := 1 if p.z >= MOAT_Z1 else (-1 if p.z <= MOAT_Z0 else 0)
	var ts := 1 if t.z >= MOAT_Z1 else (-1 if t.z <= MOAT_Z0 else 0)
	if ps == ts and ps != 0:
		return t
	var best := 0.0
	var bd := INF
	for br in bridges:
		var c: float = (br[0] + br[1]) / 2.0
		var d: float = absf(p.x - c) + absf(t.x - c)
		if d < bd:
			bd = d
			best = c
	var far_z := (MOAT_Z0 - 1.2) if t.z < (MOAT_Z0 + MOAT_Z1) / 2.0 else (MOAT_Z1 + 1.2)
	if ps == 0 or absf(p.x - best) < 1.0:
		return Vector3(best, 0, far_z)
	return Vector3(best, 0, (MOAT_Z1 + 0.7) if ps > 0 else (MOAT_Z0 - 0.7))


# 玩家走到云梯或马道口并朝另一头走，就自动上下
func try_link(f, mv: Vector3) -> void:
	for l in links:
		for rev in [false, true]:
			var a: Vector3 = l.b if rev else l.a
			var bb: Vector3 = l.a if rev else l.b
			var za: int = l.zb if rev else l.za
			var zb: int = l.za if rev else l.zb
			if f.zone != za or f.position.distance_to(a) > 1.5:
				continue
			var dir := bb - a
			dir.y = 0
			if mv.normalized().dot(dir.normalized()) < 0.5:
				continue
			if f.mounted:
				if warn_t <= 0.0:
					warn_t = 3.0
					_msg(Lang.t("战马上不了城墙——下马（R / 手柄 −），或走城门"))
				return
			if l.kind == "ladder" and not l.up:
				if f.team != 0:
					return
				raise_ladder(l)
			f.start_link(a, bb, float(l.t), zb)
			return


# ───────────── 布阵 ─────────────

func _general_weapon(gname: String) -> String:
	if DB.GENERAL_WEAPONS.has(gname):
		return DB.GENERAL_WEAPONS[gname]
	var cw := str(Game.comp(gname).get("weapon", ""))
	if cw != "":
		return cw
	return ["glaive", "spear", "dao"][absi(hash(gname)) % 3]


func _add_unit(team: int, kind: String, pos: Vector3, gname := "", war := 50, weapon := "dao", mounted := false, coat := "", face_key := ""):
	var f = FighterScript.new()
	world.add_child(f)
	if naval:      # 船上没有马
		mounted = false
	if coat == "":
		coat = HORSE_COATS[randi() % HORSE_COATS.size()]
	f.face_key = face_key
	f.setup(self, team, colors[team], kind, gname, war, weapon, mounted, Color(coat))
	f.position = pos
	f.rotation.y = 0.0 if team == 0 else PI
	f.face_yaw = f.rotation.y
	f.think = randf() * 0.5
	f.cd = randf() * 1.0
	units[team].append(f)
	return f


func _spawn_all() -> void:
	# 有多少人就是多少人：两军都上得了场就全上；人多了，场上的名额按双方总兵力的比例分，其余在后队候着、分批增援
	var n := [0, 0]
	scale_troops = 1.0
	var total: int = troops[0] + troops[1]
	var wt := [float(troops[0]), float(troops[1])]
	wt[pteam] *= 1.0 + Game.sk("tactics") * 0.08      # 战术：己方多占些名额
	for t in 2:
		if total <= FIELD_TOTAL:
			n[t] = troops[t]
		else:
			var share := roundi(FIELD_TOTAL * wt[t] / (wt[0] + wt[1]))
			n[t] = clampi(share, mini(troops[t], FIELD_MIN), mini(troops[t], FIELD_TOTAL - mini(troops[1 - t], FIELD_MIN)))
		if palace:      # 殿里站不开：一次至多 PALACE_CAP 人，余下的在殿外候补
			n[t] = mini(troops[t], PALACE_CAP)
		pool[t] = troops[t] - n[t]
		field_cap[t] = n[t]
	crowded = n[0] + n[1] > 130
	sim_lod = n[0] + n[1] > 300
	Engine.max_physics_steps_per_frame = 2      # 卡的时候宁可慢一点，不要越补越卡
	# 人越多，每秒算的步数越少；过了五百人只算三十步（你自己的人物在两步之间补位，见 _process）
	huge = n[0] + n[1] > 520
	Engine.physics_ticks_per_second = (30 if huge else 40) if crowded else 60
	get_viewport().mesh_lod_threshold = 4.0 if crowded else 1.0
	if crowded:      # 影子图少分两层：每个人少画一两遍
		sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 50.0 if crowded else 80.0      # 人多时远处的兵不投影：影子那一遍要把人再画一次
	ridx = [] if b.type == "arena" else Game.fit_idx()
	if ridx.size() + 1 > n[pteam]:      # 亲兵要分批上阵：等级低的先上，精锐押后
		var keyed: Array = []
		for qi in ridx.size():
			keyed.append([Game.elv(Game.player.squad[ridx[qi]]), qi, ridx[qi]])
		keyed.sort_custom(func(x, y): return x[0] < y[0] if x[0] != y[0] else x[1] < y[1])
		ridx = keyed.map(func(x): return x[2])
	var gen_lists: Array = [b.att_gens, b.def_gens]
	var spread := gap if not palace else (float(hall.front) - float(hall.back)) * 0.3
	var cols := 15 if not palace else (8 if x_lim < 17.0 else (10 if x_lim < 24.0 else 14))
	for team in 2:
		var back := 1.0 if team == 0 else -1.0
		var z0 := spread * back
		if siege:      # 攻方在远处列阵；出城的守军背靠城墙
			z0 = 52.0 if team == 0 else -22.0
		var soldier_kind := "bandit" if (b.type == "bandit" and team == 0) else "soldier"
		var in_form: bool = open_field and not naval and soldier_kind == "soldier"      # 正规军在野地里列阵而进；山贼一拥而上
		var gl: Array = gen_lists[team]
		for i in gl.size():
			var g = Game.gens.get(gl[i], null)
			var is_comp: bool = team == pteam and not Game.comp(str(gl[i])).is_empty()      # 同伴（酒肆结识的，或劝降的敌将）
			var war := Game.comp_war(str(gl[i])) if (is_comp or g == null) else int(g.war)
			var gcoat := str(Game.item(str(DB.GENERAL_HORSES.get(gl[i], ""))).get("col", ""))
			var grow := i / 8      # 将多了分排站，一排八员
			var gin := mini(8, gl.size() - grow * 8)
			var gu = _add_unit(team, "general", Vector3((i % 8 - (gin - 1) / 2.0) * 6.0, 0, z0 - back * (2.0 - grow * 4.0)), gl[i], war, _general_weapon(gl[i]), (war >= 80 or gcoat != "") and not palace, gcoat)
			if is_comp:      # 同伴自己练的本事：铁骨、强击、步战
				var csk: Dictionary = Game.comp(str(gl[i])).get("skills", {})
				gu.max_hp += int(csk.get("iron", 0)) * 8.0
				gu.hp = gu.max_hp
				gu.dmg *= 1.0 + int(csk.get("strike", 0)) * 0.06
				gu.move_speed *= 1.0 + int(csk.get("athletics", 0)) * 0.03
				gu.foot_speed *= 1.0 + int(csk.get("athletics", 0)) * 0.03
			gens_alive[team] += 1
			had_gens[team] = true
		var big_squad: bool = team == pteam and ridx.size() > 24      # 亲兵多了就居中列阵
		var px := (x_lim - 6.5) if palace else (0.0 if big_squad else 13.0)
		var sq_cols := 6 if (palace or not big_squad) else (20 if in_form else 12)
		var vet_lv := float(b.get("att_vet" if team == 0 else "def_vet", 0.0))
		var pz := z0 - back * 3.0
		if in_form and team == pteam:      # 你和亲兵站在大阵前头，不和阵里的人叠在一处
			var sq_rows := (mini(ridx.size(), n[team]) + sq_cols - 1) / sq_cols
			pz = z0 - back * (5.3 + maxi(0, sq_rows - 1) * 1.6)
		var sq := 0
		if team == pteam:
			wslots = Game.weapon_slots()
			var horse: Dictionary = Game.item(str(Game.player.eq.horse))
			player = _add_unit(team, "player", Vector3(px, 0, pz), str(Game.player.name), 50,
				str(Game.item(wslots[0]).w), not horse.is_empty() and defense != "wall" and not palace, str(horse.get("col", "")))
			player.set_item(wslots[0], false)
			sq = mini(ridx.size(), n[team])
			squad_n = sq
		var roster: Array = []
		if team == pteam:
			for ri0 in ridx:
				roster.append(Game.player.squad[ri0])
		var rest: int = n[team] - sq
		var n_cav := 0 if (b.type == "bandit" or palace) else int(rest * 0.15)
		# 列阵：近战在前排成横阵（宽约为深的三倍），弓手另成几排跟在后面，骑兵分两列护在两翼
		var f_foot: int = rest - n_cav
		var f_bow := int(f_foot * 0.22)
		var f_mel: int = f_foot - f_bow
		var f_cols := clampi(ceili(sqrt(maxf(1.0, f_mel) * 3.0)), 10, 44)
		var f_rows: int = (f_mel + f_cols - 1) / f_cols
		for i in n[team]:
			var pos: Vector3
			var wpn := "spear"
			var mt := false
			if i < sq:
				pos = Vector3(px + (i % sq_cols - (sq_cols - 1) / 2.0) * 1.6, 0, pz + back * (1.8 + (i / sq_cols) * 1.6))
				var rk := str(roster[i].k)      # 亲兵按名册上各人的兵种上阵
				wpn = "spear" if rk == "cav" else rk
				mt = rk == "cav" and not palace
			else:
				var j: int = i - sq
				if j < n_cav:
					# 骑兵列于两翼
					var side := -1.0 if j % 2 == 0 else 1.0
					pos = Vector3(side * (19.0 + (j / 2) * 2.4), 0, z0 + back * 1.0)
					if in_form:
						pos = Vector3(side * (f_cols * 0.75 + 6.0 + (j / 4) * 2.4), 0, z0 + back * (1.0 + ((j / 2) % 2) * 2.8))
					wpn = "spear" if j % 3 != 2 else "glaive"
					mt = true
				else:
					j -= n_cav
					var foot: int = rest - n_cav
					pos = Vector3((j % cols - (cols - 1) / 2.0) * 1.8 + randf_range(-0.2, 0.2), 0, z0 + back * (1.5 + (j / cols) * 1.8))
					if in_form:
						var fj: int = j if j < f_mel else j - f_mel
						var ftot: int = f_mel if j < f_mel else f_bow
						var frow: int = fj / f_cols
						var fin: int = mini(f_cols, ftot - frow * f_cols)      # 这一排站几个：末排不满就居中
						var fz := 1.5 + frow * 1.5 if j < f_mel else 1.5 + f_rows * 1.5 + 2.5 + frow * 1.6
						pos = Vector3((fj % f_cols - (fin - 1) / 2.0) * 1.5 + randf_range(-0.12, 0.12), 0, z0 + back * fz)
					# 前排刀盾与长枪相间，最后两成是弓手
					if j >= foot - int(foot * 0.22):
						wpn = "bow"
					else:
						wpn = "dao" if (j % 5 < 2) else "spear"
			if soldier_kind == "bandit":
				wpn = "bow" if i % 6 == 5 else "saber"
				mt = false
			var u = _add_unit(team, soldier_kind, pos, "", 50, wpn, mt, "", str(roster[i].name) if i < sq else "")
			u.in_squad = i < sq
			if u.in_squad:
				# 每个亲兵按自己的等级得到加成与专长
				u.roster_i = ridx[i]
				squad_res[ridx[i]] = {"i": ridx[i], "alive": true, "kills": 0}
				u.apply_troop(str(roster[i].k), Game.elv(roster[i]), Game.route_key(Game.ecul(roster[i]), str(roster[i].k), Game.ebr(roster[i])), Game.ecul(roster[i]))
			elif soldier_kind == "soldier" and vet_lv > 0.0:
				# 不是亲兵的士兵：按所在军队的训练度定等级，同样有加成、专长和外观
				var slv := clampi(int(vet_lv) + (1 if randf() < vet_lv - int(vet_lv) else 0), 0, 5)
				if slv > 0:
					u.apply_troop(_troop_key(u), slv, Game.route_key(team_cul[team], _troop_key(u), team_branch[team]), team_cul[team])
			if palace and team == 1:      # 宫中禁卫是百里挑一的精锐
				u.max_hp *= 1.4
				u.hp = u.max_hp
				u.dmg *= 1.15
			if b.type == "bandit" and team == 0:
				u.position += Vector3(randf_range(-4, 4), 0, randf_range(-3, 3))
		initial[team] = units[team].size() + pool[team]
		if team == pteam:
			next_roster = sq
		if in_form:      # 各人记下自己在阵里的位置；阵头 = 站得最靠前的那一个
			var lead := INF
			for u in units[team]:
				lead = minf(lead, (u.position.z - z0) * back)
			for u in units[team]:
				u.slot = Vector3(u.position.x, 0, (u.position.z - z0) * back - lead)
				u.formed = true
			form_z[team] = z0 + back * lead
			form_on[team] = true
	can_rout = open_field and not naval


# 增援：场上的人少于上限、后面还有人，就从本阵后方补上来
func _reinforce() -> void:
	for team in 2:
		var k := 0
		while pool[team] > 0 and soldiers_alive(team) < field_cap[team] and k < 3:
			k += 1
			pool[team] -= 1
			var back := 1.0 if team == 0 else -1.0
			var pos := Vector3(randf_range(-16.0, 16.0), 0, back * (72.0 if siege else gap + 18.0))
			var zone := 0
			if siege and team == 1:      # 守军的后援从城里出来
				# 落在十字街上（两侧街坊是实心的，落进去就出不来了）
				pos = Vector3(randf_range(-12.0, 12.0), 0, CITY_Z + 17.5 + randf_range(-1.8, 1.8))      # 府前广场
				zone = 2
			elif palace:
				pos = Vector3(randf_range(-x_lim + 2.0, x_lim - 2.0), 0, (float(hall.front) - 2.0) if team == 0 else (float(hall.back) + 2.0))
			var wpn: String = ["dao", "spear", "spear", "bow"][randi() % 4]
			var mt := false
			var kind := "bandit" if (b.type == "bandit" and team == 0) else "soldier"
			if kind == "bandit":
				wpn = "bow" if randi() % 6 == 5 else "saber"
			var roster: Array = Game.player.squad if team == pteam else []
			var ri := -1
			if team == pteam and next_roster < ridx.size():
				ri = ridx[next_roster]
				next_roster += 1
				var rk := str(roster[ri].k)
				wpn = "spear" if rk == "cav" else rk
				mt = rk == "cav" and not palace and not (siege and zone != 0)
			elif kind == "soldier" and not palace and not naval and randf() < 0.15 and not (zone != 0 and not gate_open):
				# 后队里也有骑兵，比例和开场一样；守城的后援要城门开着才骑马出来
				wpn = "spear" if randi() % 3 != 2 else "glaive"
				mt = true
			if not siege and not palace:
				pos.y = ground_y(pos.x, pos.z)
			var u = _add_unit(team, kind, pos, "", 50, wpn, mt, "", str(roster[ri].name) if ri >= 0 else "")
			if siege:
				u.place(pos, zone)
				u.to_wall = team == 1      # 守军后援：城门关着出不去，就上城头
			if ri >= 0:
				u.in_squad = true
				u.roster_i = ri
				squad_res[ri] = {"i": ri, "alive": true, "kills": 0}
				u.apply_troop(str(roster[ri].k), Game.elv(roster[ri]), Game.route_key(Game.ecul(roster[ri]), str(roster[ri].k), Game.ebr(roster[ri])), Game.ecul(roster[ri]))
			elif kind == "soldier":
				var vet_lv := float(b.get("att_vet" if team == 0 else "def_vet", 0.0))
				var slv := clampi(int(vet_lv) + (1 if randf() < vet_lv - int(vet_lv) else 0), 0, 5)
				if slv > 0:
					u.apply_troop(_troop_key(u), slv, Game.route_key(team_cul[team], _troop_key(u), team_branch[team]), team_cul[team])
		if k > 0 and team == pteam:
			_feed(Lang.t("援兵上来了　（后队还有 %d 人）") % pool[team], Color("#b8d8ff"))


func _troop_key(u) -> String:
	if u.mounted:
		return "cav"
	return "bow" if u.weapon == "bow" else ("dao" if u.weapon == "dao" or u.weapon == "saber" else "spear")


func nearest_enemy(f):
	var best = null
	var best_d := INF
	var ranged: bool = f.is_ranged()
	var foes: Dictionary = team_grid[1 - f.team]
	if foes.is_empty():
		return null
	# 先按粗格子由近及远找三圈：找到一个、再往外的圈又不可能更近，就是他了。混战里敌人就在跟前，不必把对面几百人挨个量一遍
	var fp: Vector3 = f.position
	var cx := int(floor(fp.x / TGRID))
	var cz := int(floor(fp.z / TGRID))
	var f_zone: int = f.zone
	for r in 5:
		if best != null and (r - 1) * TGRID * (r - 1) * TGRID >= best_d:
			return best
		if r == 4:
			break
		for dx in range(-r, r + 1):
			var edge := absi(dx) == r
			var dz := -r
			while dz <= r:
				var cell = foes.get((cx + dx) * 4096 + cz + dz)
				if cell != null:
					for e in cell:
						if e.dead:
							continue
						# 攻城战里只打够得着的：近战同一区域，弓箭可及相邻区域
						if siege and e.zone != f_zone and not (ranged and absi(e.zone - f_zone) == 1):
							continue
						var d: float = fp.distance_squared_to(e.position)
						if e.is_player:
							d *= 1.3
						if e.fleeing:      # 先打还在打的，逃的放在后头
							d *= 4.0
						if d < best_d:
							best_d = d
							best = e
				dz += 1 if edge else maxi(1, 2 * r)      # 圈里只看最外一环
	# 三圈之内没有定论（敌人还远，或够得着的不在跟前）：老办法，全量一遍
	best = null
	best_d = INF
	for e in units[1 - f.team]:
		if e.dead:
			continue
		if siege and e.zone != f_zone and not (ranged and absi(e.zone - f_zone) == 1):
			continue
		var d2: float = fp.distance_squared_to(e.position)
		if e.is_player:
			d2 *= 1.3
		if e.fleeing:
			d2 *= 4.0
		if d2 < best_d:
			best_d = d2
			best = e
	return best


# 弓手 f 朝 e 放箭，箭路上有没有东西挡着（城墙、瓮城、院落、树干）；按箭的抛物线取点
func shot_blocked(f, e) -> bool:
	var p0: Vector3 = f.position + Vector3(0, 1.95 if f.mounted else 1.45, 0)
	var p1: Vector3 = e.position + Vector3(0, 1.15, 0)
	var d := p0.distance_to(p1)
	if d < 2.0:
		return false
	var hi := p0.y > WALL_Y - 1.0
	var tt := d / FighterScript.ARROW_SPEED
	var rise := FighterScript.ARROW_G * tt * tt / 8.0
	var n := ceili(d / (1.0 if siege else 3.0))
	var prev := p0
	var has_trees := not trees.is_empty()
	for i in range(1, n + 1):
		var k := float(i) / n
		var p := p0.lerp(p1, k)
		p.y += 4.0 * rise * k * (1.0 - k)
		if siege and i < n and solid_at(p, hi):
			return true
		if has_trees and tree_hit(prev, p, 0.55):      # 箭有偏差，树干旁边留出半步
			return true
		prev = p
	return false


# 射程里另找一个箭路通畅的敌人（由近到远看五个）；没有就返回 null
func clear_target(f, srange: float):
	var cand: Array = []
	for e in units[1 - f.team]:
		if e.dead or not e.visible:
			continue
		if siege and e.zone != f.zone and absi(e.zone - f.zone) != 1:
			continue
		var d: float = f.position.distance_to(e.position)
		if d <= srange:
			cand.append([d, e])
	cand.sort_custom(func(a, b): return a[0] < b[0])
	for i in mini(5, cand.size()):
		if cand[i][1] != f.target and not shot_blocked(f, cand[i][1]):
			return cand[i][1]
	return null


# 玩家放箭时的辅助瞄准：镜头正前方小夹角内最近的敌人
func player_aim():
	var f := -cam.global_transform.basis.z
	var from := cam.global_position
	var best = null
	var best_s := INF
	for e in units[1 - pteam]:
		if e.dead:
			continue
		var to: Vector3 = e.position + Vector3(0, 1.1, 0) - from
		var d := to.length()
		if d > 70.0 or d < 1.5:
			continue
		var c := f.dot(to / d)
		if c < 0.992:
			continue
		var s := d * (1.0 + (1.0 - c) * 200.0)
		if s < best_s:
			best_s = s
			best = e
	return best


# 准星所指的远处一点
func aim_point() -> Vector3:
	return cam.global_position + (-cam.global_transform.basis.z) * 70.0


# 打中了：血花或火星、战况播报；与玩家有关的再加打击停顿、镜头震动、手柄震动
func fx_hit(victim, from, amount: float, blocked: bool, parried: bool) -> void:
	var mine: bool = from == player or victim == player
	var at: Vector3 = victim.position + Vector3(0, 2.0 if victim.mounted else 1.25, 0)
	if mine or at.distance_squared_to(Sfx.listener) < 900.0:
		if fx_pool.size() < 14:
			var np := CPUParticles3D.new()
			np.one_shot = true
			np.emitting = false
			np.amount = 22
			np.lifetime = 0.45
			np.explosiveness = 1.0
			np.direction = Vector3.UP
			np.spread = 70.0
			np.initial_velocity_min = 1.5
			np.initial_velocity_max = 4.0
			np.gravity = Vector3(0, -9.0, 0)
			np.scale_amount_min = 0.5
			np.scale_amount_max = 1.2
			# 飞溅的血点、火星：朝镜头的小软点，飞出去越来越小、越来越淡（原来是一颗颗红色小球）
			var sc := Curve.new()
			sc.add_point(Vector2(0.0, 1.0))
			sc.add_point(Vector2(1.0, 0.25))
			np.scale_amount_curve = sc
			var fg := Gradient.new()
			fg.set_color(0, Color(1, 1, 1, 1.0))
			fg.set_color(1, Color(1, 1, 1, 0.0))
			np.color_ramp = fg
			var qm := QuadMesh.new()
			qm.size = Vector2(0.11, 0.11)
			var pmat := StandardMaterial3D.new()
			pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			pmat.vertex_color_use_as_albedo = true
			pmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			pmat.albedo_texture = _soft()
			pmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			pmat.billboard_keep_scale = true
			qm.material = pmat
			np.mesh = qm
			np.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			world.add_child(np)
			fx_pool.append(np)
		var p: CPUParticles3D = fx_pool[fx_i % fx_pool.size()]
		fx_i += 1
		p.position = at
		p.color = Color("#ffd98a") if blocked else Color("#9a1010")
		p.restart()
		if not blocked:
			_fx_mist(at)
	if not mine:
		return
	if from != player:
		hit_note = ""
	if victim == player:
		shake = maxf(shake, 0.12 if blocked else 0.3)
		if parried:
			_feed(Lang.t("完美招架！"), Color("#ffe08a"))
		elif blocked:
			_feed(Lang.t("挡住了　-%d") % roundi(amount), Color("#cfd6e0"))
		else:
			_feed(Lang.t("你被击中　-%d") % roundi(amount), Color("#ff8a7a"))
	else:
		if blocked:
			_feed(Lang.t("被对手挡下"), Color("#cfd6e0"))
		else:
			_feed(Lang.t("击中　%d") % roundi(amount) + hit_note, Color("#b8e6a0"))
			if not Game.autopilot and DisplayServer.get_name() != "headless":      # 打击停顿
				Engine.time_scale = 0.12
				get_tree().create_timer(0.055, true, false, true).timeout.connect(func(): Engine.time_scale = 1.0)
	hit_note = ""
	for d in Input.get_connected_joypads():
		Input.start_joy_vibration(d, 0.4, 0.2 if blocked else 0.7, 0.12)


func _feed(txt: String, col: Color) -> void:
	feed.append([Lang.fix(txt), col, 3.5])
	while feed.size() > 6:
		feed.pop_front()


# 这一点是不是在实心的东西里：街坊、城墙、瓮城的墙。from_wall = 城头射出的箭（探身出垛口，不算被自家城墙挡住）
func solid_at(p: Vector3, from_wall := false) -> bool:
	var ax := absf(p.x)
	if p.z < -55.0:
		if p.y < 4.4 and p.z < YARD_Z - 6.0:
			for row in rows:
				if p.z < row.z0 and p.z > row.z1:
					for cell in row.cells:
						if p.x > cell[0] and p.x < cell[1]:
							return true      # 院落
					break
		if p.y < 8.0 and p.z > YARD_Z - 1.4:
			if ax > YARD_X and ax < YARD_X + 1.4:
				return true      # 瓮城侧墙
			if p.z < YARD_Z and ax < YARD_X + 1.4 and not (gate2_open and ax < GATE_X + 0.4 and p.y < 5.6):
				return true      # 瓮城后墙与内门
		return false
	if not from_wall and p.z < -48.0 and p.z > -54.0 and p.y < WALL_Y - 0.4:
		return not (gate_open and ax < GATE_X + 0.5 and p.y < 6.0)      # 城墙；门破了门洞是通的
	return false


# 人撞上树干：推回树干外沿（斜着撞上去自然就顺着绕开；正对着撞就往一侧让半步）
func tree_push(p: Vector3, rad: float, side: float) -> Vector3:
	var gx := floori(p.x / 8.0)
	var gz := floori(p.z / 8.0)
	for ox in [-1, 0, 1]:
		for oz in [-1, 0, 1]:
			var cell = tree_grid.get(Vector2i(gx + ox, gz + oz), null)
			if cell == null:
				continue
			for ti in cell:
				var tr: Array = trees[ti]
				var dx: float = p.x - tr[0]
				var dz: float = p.z - tr[1]
				var r: float = 0.3 * tr[2] + rad
				var d2 := dx * dx + dz * dz
				if d2 >= r * r:
					continue
				var d := sqrt(d2)
				if d < 0.01:
					dx = 1.0
					dz = 0.0
					d = 1.0
				dx /= d
				dz /= d
				p.x = tr[0] + dx * r - dz * 0.03 * side
				p.z = tr[1] + dz * r + dx * 0.03 * side
	return p


# 这一小段箭路上有没有树干挡着（树冠不挡箭）
func tree_hit(p0: Vector3, p1: Vector3, pad := 0.0) -> bool:
	var gx := floori(p1.x / 8.0)
	var gz := floori(p1.z / 8.0)
	var a2 := Vector2(p0.x, p0.z)
	var b2 := Vector2(p1.x, p1.z)
	var seg := a2.distance_to(b2)
	for ox in [-1, 0, 1]:
		for oz in [-1, 0, 1]:
			var cell = tree_grid.get(Vector2i(gx + ox, gz + oz), null)
			if cell == null:
				continue
			for ti in cell:
				var tr: Array = trees[ti]
				var sc: float = tr[2]
				var q := Geometry2D.get_closest_point_to_segment(Vector2(tr[0], tr[1]), a2, b2)
				if q.distance_to(Vector2(tr[0], tr[1])) > 0.3 * sc + pad:
					continue
				var h: float = lerpf(p0.y, p1.y, (a2.distance_to(q) / seg) if seg > 0.001 else 0.0) - float(tr[4])
				if h >= 0.0 and h < 2.4 * sc:
					return true
	return false


func spawn_arrow(origin: Vector3, vel: Vector3, dmg: float, team: int, from, brk: bool) -> void:
	var n := Node3D.new()
	world.add_child(n)
	n.position = origin
	var shaft := MeshInstance3D.new()
	shaft.mesh = HumanoidScript.cyl(0.012, 0.012, 0.85, 4)
	shaft.material_override = HumanoidScript.mat(Color("#e8dcc0") if not brk else Color("#ffd24a"))
	shaft.rotation.x = PI / 2
	n.add_child(shaft)
	var tip := MeshInstance3D.new()
	tip.mesh = HumanoidScript.cyl(0.0, 0.03, 0.12, 4)
	tip.material_override = HumanoidScript.mat(Color("#cfd3da"), 0.8)
	tip.rotation.x = -PI / 2
	tip.position.z = -0.48
	n.add_child(tip)
	n.look_at(origin + vel)
	shots += 1
	var want := 0.0      # 这一箭本来要飞多远（到目标的距离）
	if from != null and is_instance_valid(from) and from.target != null and is_instance_valid(from.target):
		want = origin.distance_to(from.target.position)
	arrows.append({"o": origin, "want": want, "n": n, "v": vel, "dmg": dmg, "team": team, "from": from, "brk": brk, "life": 3.0, "stuck": false, "hi": origin.y > WALL_Y - 1.0})


func _physics_process(delta: float) -> void:
	if get_tree().paused:
		return
	cam_pos = cam.global_position
	cam_fwd = -cam.global_transform.basis.z
	_grid_build()
	_form_tick(delta)
	if sim_lod and Engine.get_physics_frames() % 8 == 0:
		_near_tick()
	if crowd != null:
		crowd.tick()
	for a in arrows.duplicate():
		var n: Node3D = a.n
		a.life -= delta
		if a.life <= 0.0:
			n.queue_free()
			arrows.erase(a)
			continue
		if a.stuck:
			continue
		a.v.y -= FighterScript.ARROW_G * delta
		var p0: Vector3 = n.position
		var p1: Vector3 = p0 + a.v * delta
		var hit = null
		# 只看箭身边那几格里的人，不必把对面全军挨个量一遍（箭多人多时这是笔大开销）
		var at: int = a.team
		var gx := int(floor((p0.x + p1.x) * 0.5 / GRID))
		var gz := int(floor((p0.z + p1.z) * 0.5 / GRID))
		for ix in range(gx - 1, gx + 2):
			for iz in range(gz - 1, gz + 2):
				var cell = grid_all.get(ix * 4096 + iz)
				if cell == null or hit != null:
					continue
				for e in cell:
					if e.team == at or e.dead:
						continue
					var c: Vector3 = e.position + Vector3(0, 1.0, 0)
					var q := Geometry3D.get_closest_point_to_segment(c, p0, p1)
					var dv := q - c
					if absf(dv.y) < 1.0 and Vector2(dv.x, dv.z).length() < 0.5:
						hit = e
						break
		if hit == null and ((siege and solid_at(p1, bool(a.hi))) or (not trees.is_empty() and tree_hit(p0, p1))):      # 钉在墙上、屋上、树上
			n.position = p0
			a.stuck = true
			a.life = 6.0
			if p0.distance_to(a.o) < float(a.want) - 1.5:      # 还没飞到目标就被挡下
				shots_wasted += 1
			continue
		if hit != null:
			var shooter = a.from if is_instance_valid(a.from) else null
			hit.take_damage(a.dmg, shooter, p0, a.brk, 3.0)
			n.queue_free()
			arrows.erase(a)
		elif p1.y <= ground_y(p1.x, p1.z) + 0.05:
			p1.y = ground_y(p1.x, p1.z) + 0.05
			n.position = p1
			a.stuck = true
			a.life = 6.0
		else:
			n.position = p1
			n.look_at(p1 + a.v)


# ───────────── 人挤人：分格子找近邻，代替兵与兵之间的物理碰撞 ─────────────
const GRID := 1.6
var grid := {}
var grid_all := {}      # 所有活人（连同正在爬梯、跃起的），给箭找靶子用


const TGRID := 8.0      # 找敌人用的粗格子
var team_grid := [{}, {}]

func _grid_build() -> void:
	grid.clear()
	grid_all.clear()
	team_grid[0].clear()
	team_grid[1].clear()
	for t in 2:
		var tg: Dictionary = team_grid[t]
		for u in units[t]:
			if u.dead:
				continue
			var tk := int(floor(u.position.x / TGRID)) * 4096 + int(floor(u.position.z / TGRID))
			if tg.has(tk):
				tg[tk].append(u)
			else:
				tg[tk] = [u]
			var k := int(floor(u.position.x / GRID)) * 4096 + int(floor(u.position.z / GRID))
			if grid_all.has(k):
				grid_all[k].append(u)
			else:
				grid_all[k] = [u]
			if u.link_t >= 0.0 or u.jump_y > 0.3:
				continue
			if grid.has(k):
				grid[k].append(u)
			else:
				grid[k] = [u]


# 阵线上的压力：这人周围二十来米里敌我各有多少。敌人多出一截，这一带就顶不住——边打边退，阵线被一步步压回去
func press_at(f) -> float:
	var cx := int(floor(f.position.x / TGRID))
	var cz := int(floor(f.position.z / TGRID))
	var own := 0
	var foe := 0
	var mine: Dictionary = team_grid[f.team]
	var theirs: Dictionary = team_grid[1 - f.team]
	for dx in range(-1, 2):
		for dz in range(-1, 2):
			var k := (cx + dx) * 4096 + cz + dz
			if mine.has(k):
				own += mine[k].size()
			if theirs.has(k):
				foe += theirs[k].size()
	if own + foe < 8:
		return 0.0
	return clampf((float(foe) / (own + foe) - 0.56) * 2.2, 0.0, 0.6)


# 逐帧细算的圈子有多大：平时是你身边十米；两军挤成一团时十米内能有三百人，
# 就把圈子收到“镜头里离你最近的 NEAR_N 个人”为止，再远的隔帧算
const NEAR_N := 90
var near2 := 100.0
func _near_tick() -> void:
	var lis: Vector3 = Sfx.listener
	var ds: Array[float] = []
	for tm in 2:
		for u in units[tm]:
			var d2: float = u.position.distance_squared_to(lis)
			if d2 < 100.0 and not u.dead:
				var to: Vector3 = u.position - cam_pos
				if to.dot(cam_fwd) >= to.length() * 0.45:
					ds.append(d2)
	if ds.size() <= NEAR_N:
		near2 = 100.0
	else:
		ds.sort()
		near2 = maxf(25.0, ds[NEAR_N - 1])


# 别人是挡路的障碍：朝他去的那部分速度抹掉（顺着边滑过去），已经叠在一起的再推开
func crowd_block(f, v: Vector3, delta: float) -> Vector3:
	var px: float = f.position.x
	var pz: float = f.position.z
	var py: float = f.position.y
	var fr: float = f.rad
	var f_team: int = f.team
	var cx := int(floor(px / GRID))
	var cz := int(floor(pz / GRID))
	var vx := v.x
	var vz := v.z
	var ox := 0.0
	var oz := 0.0
	var f_bow: bool = f.is_ranged()
	var f_go: bool = not f_bow and v.length_squared() > 1.0      # 正在赶路的近战兵
	for ix in range(cx - 1, cx + 2):
		for iz in range(cz - 1, cz + 2):
			var cell = grid.get(ix * 4096 + iz)
			if cell == null:
				continue
			for e in cell:
				var ep: Vector3 = e.position
				var dx := ep.x - px
				var dz := ep.z - pz
				var d2 := dx * dx + dz * dz
				if d2 >= 1.09 or e == f:      # 两个骑兵挨着也不过 1.04 米：先按最大的半径粗筛，多数人到这儿就过了
					continue
				var r: float = fr + e.rad
				if d2 >= (r + 0.04) * (r + 0.04) or absf(ep.y - py) > 1.6 or e.dead:
					continue
				# 自家弓手不挡近战兵的路：赶路的径直穿过那一排，弓手往旁边让一步
				if e.team == f_team:
					if f_go and e.is_ranged():
						continue
					if f_bow and not e.is_ranged() and e.velocity.length_squared() > 1.0:
						var ev: Vector3 = e.velocity
						var el := sqrt(ev.x * ev.x + ev.z * ev.z)
						var side := 1.0 if (-dx * -ev.z + -dz * ev.x) >= 0.0 else -1.0      # 我在他行进方向的哪一侧，就往哪一侧让
						var pen2 := r - sqrt(d2)
						if pen2 > 0.0:
							ox += -ev.z / el * side * pen2
							oz += ev.x / el * side * pen2
						continue
				var d := sqrt(d2)
				if d < 0.001:      # 正好叠在一处：各往一边挪
					dx = 1.0 if f.get_instance_id() > e.get_instance_id() else -1.0
					dz = 0.0
					d = 1.0
					d2 = 0.0
				else:
					dx /= d
					dz /= d
				var vn := vx * dx + vz * dz
				if vn > 0.0:
					vx -= dx * vn
					vz -= dz * vn
				var pen := r - (0.0 if d2 == 0.0 else d)
				if pen > 0.0:
					ox -= dx * pen
					oz -= dz * pen
	if ox != 0.0 or oz != 0.0:
		var k := minf(0.5 / delta, 3.0 / maxf(0.001, sqrt(ox * ox + oz * oz)))      # 每帧挪开一半，最快 3 米/秒
		vx += ox * k
		vz += oz * k
	return Vector3(vx, 0.0, vz)


# ───────────── 列阵 ─────────────
func slot_pos(f) -> Vector3:
	var t: int = f.team
	var loc := Vector3(f.slot.x, 0.0, (1.0 if t == 0 else -1.0) * f.slot.z * form_sq[t])
	if form_yaw[t] != 0.0:
		loc = loc.rotated(Vector3.UP, form_yaw[t])
	return Vector3(form_x[t] + loc.x, 0.0, form_z[t] + loc.z)


# 这一方的阵眼下朝哪边推进
func form_dir(t: int) -> Vector3:
	return Vector3(0, 0, -1.0 if t == 0 else 1.0).rotated(Vector3.UP, form_yaw[t])


# 阵线往前推：前头离敌人还远就走，贴上了就停住、后排压紧；敌人没剩几个或是久不接战，就散阵各自为战
func _form_tick(delta: float) -> void:
	form_t -= delta
	var upd := form_t <= 0.0
	if upd:
		form_t = 0.4
	for t in 2:
		if not form_on[t] or over:
			continue
		var back := 1.0 if t == 0 else -1.0
		var adv := form_dir(t)
		if upd:
			var ds: Array = []
			var head := Vector3(form_x[t], 0, form_z[t])
			var mid := Vector3.ZERO
			for e in units[1 - t]:
				if not e.dead and not e.fleeing:
					ds.append(maxf(0.0, adv.dot(e.position - head)))
					mid += e.position
			ds.sort()
			# 整阵转向：敌军大队不在正前方，就慢慢把阵面转过去（至多转五十来度；贴近了不再转，免得阵脚乱）
			if not ds.is_empty():
				var to: Vector3 = mid / ds.size() - head
				to.y = 0.0
				if to.length() > 22.0 and not form_hit[t]:
					form_aim[t] = clampf(Vector3(0, 0, -back).signed_angle_to(to, Vector3.UP), -0.95, 0.95)
			# 看第六近的敌人，不看最近的：一两骑冲到跟前，不至于让全阵停步
			form_go[t] = not ds.is_empty() and float(ds[mini(5, ds.size() - 1)]) > 9.0 and back * form_z[t] > -(z_max - 30.0)
			if ds.size() < 6 or (form_hit[t] and clock - maxf(last_hit_t, form_hit_t) > 8.0):
				form_on[t] = false
				continue
		form_yaw[t] = move_toward(form_yaw[t], form_aim[t], delta * 0.14)
		if form_go[t]:
			form_x[t] += adv.x * MARCH * delta
			form_z[t] += adv.z * MARCH * delta
			form_sq[t] = move_toward(form_sq[t], 1.0, delta * 0.2)
		else:
			form_sq[t] = move_toward(form_sq[t], 0.72, delta * 0.15)


# 头一批人散阵冲上去：喊杀声起
func form_broke(team: int) -> void:
	if form_hit[team]:
		return
	form_hit[team] = true
	form_hit_t = clock
	if not form_hit[1 - team]:
		Sfx.play("horn", -6.0)


# 逃出战场的人：活着，但这一仗不再回来
func on_flee(f) -> void:
	units[f.team].erase(f)
	fled[f.team] += 1
	f.queue_free()


# 军心动摇：人数掉到快要溃败时，身边敌众我寡的兵会先各自逃散（将领、你的亲兵不逃）
func _waver(team: int, frac: float, rf: float) -> void:
	if not can_rout or frac > rf + 0.15 or (team == 1 and last_stand):
		return
	var us: Array = units[team]
	for i in 4:
		if us.is_empty():
			return
		var u = us[randi() % us.size()]
		if u.dead or u.fleeing or u.is_general or u.is_player or u.in_squad:
			continue
		var odds := 0
		for e in units[1 - team]:
			if not e.dead and e.position.distance_squared_to(u.position) < 81.0:
				odds += 1
		if odds == 0:
			continue
		for m in us:
			if m != u and not m.dead and not m.fleeing and m.position.distance_squared_to(u.position) < 81.0:
				odds -= 1
		if odds > 0:
			u.fleeing = true
			u.formed = false
			u.blocking = false


func soldiers_alive(team: int) -> int:
	var c := 0
	for u in units[team]:
		if not u.is_general and not u.is_player:
			c += 1
	return c


func on_death(f, from) -> void:
	units[f.team].erase(f)
	_fx_stain(f.position)
	if f.is_general:
		gens_alive[f.team] -= 1
		_msg(Lang.t("%s军大将【%s】败退！") % [names[f.team], f.gname])
	if from != null and is_instance_valid(from) and from.roster_i >= 0 and f.team != pteam:
		squad_res[from.roster_i].kills += 1
	if f.roster_i >= 0:
		squad_res[f.roster_i].alive = false
	if from == player and f.team != pteam:
		kills += 1
		if f.is_general:
			gen_kills += 1
			gens_down.append(f.gname)
			_msg(Lang.t("你击破了敌将【%s】！") % f.gname)
		_roll_loot(f)
	if f == player:
		player_down = true
		if Game.autopilot or over or units[pteam].is_empty():
			_msg(Lang.t("你身负重伤，倒下了……"))
			_finish_numeric()
		else:      # 部下还在厮杀：看着他们打完
			spectating = true
			_msg(Lang.t("你身负重伤，倒下了……部下仍在厮杀。\n（Tab / ＋：不看了，交给余部了结）"))
			msg_t = 8.0


# 倒下的战马留在原地
func drop_horse(at: Vector3, ry: float, col: Color, team: int) -> void:
	var hp := HumanoidScript.new()
	world.add_child(hp)
	hp.build_horse_only(colors[team], col)
	hp.position = at + Vector3(0, 0.25, 0)
	hp.rotation = Vector3(0, ry, PI / 2)
	var tm := Timer.new()      # 计时器挂在马身上：战场提前收掉时跟着一起没
	tm.wait_time = 14.0
	tm.one_shot = true
	tm.autostart = true
	hp.add_child(tm)
	tm.timeout.connect(hp.queue_free)


# 亲手击破的敌人有机会留下兵器或战马
func _roll_loot(f) -> void:
	var id := ""
	if f.is_general:
		var sig := str(DB.GENERAL_ITEMS.get(f.gname, ""))
		var hsig := str(DB.GENERAL_HORSES.get(f.gname, ""))
		var top := 2 if f.war >= 85 else 1
		if sig != "" and not Game.has_item(sig) and not loot.has(sig) and randf() < 0.25:
			id = sig
		elif hsig != "" and not Game.has_item(hsig) and not loot.has(hsig) and randf() < 0.25:
			id = hsig
		elif randf() < 0.4:
			id = _fresh(Game.random_item("weapon", "dao" if f.weapon == "saber" else f.weapon, 1, top))
		elif f.mounted and randf() < 0.45:
			id = _fresh(Game.random_item("horse", "", 1, top))
		elif randf() < 0.25:
			id = _fresh(Game.random_item(["armor", "head", "boots", "shield"][randi() % 4], "", 1, top))
	elif f.mounted and randf() < 0.12:
		id = _fresh(Game.random_item("horse", "", 0, 1))
	elif randf() < 0.03:
		id = _fresh(Game.random_item("", "", 0, 1))
	if id != "":
		loot.append(id)
		_msg(Lang.t("缴获【%s】！") % Game.item_name(id))
		Sfx.play("loot")


func _fresh(id: String) -> String:
	return "" if loot.has(id) else id


# ───────────── 胜负 ─────────────

func _check_rout() -> void:
	for team in 2:
		var cnt: int = pool[team]
		for u in units[team]:      # 正在逃的不算还在打的
			if not u.fleeing:
				cnt += 1
		var frac := cnt / float(maxi(1, initial[team]))
		var rf: float = Game.rout_frac() if (team == pteam and b.type != "arena") else 0.2      # 自己这边看士气
		_waver(team, frac, 0.5 if (had_gens[team] and _real_gens(team) and gens_alive[team] <= 0) else rf)      # 主将没了，一半人就撑不住
		var routed: bool = frac <= rf or (had_gens[team] and _real_gens(team) and gens_alive[team] <= 0 and frac <= 0.5)
		if team == 1 and last_stand:
			routed = false      # 无路可退，战至最后一人
		if cnt == 0 or routed:
			over = true
			winner = 1 - team
			for u in units[team]:
				u.fleeing = true
			_msg((Lang.t("%s军全军覆没！") if cnt == 0 else Lang.t("%s军溃败！")) % names[team])
			end_t = 2.8
			return


# 这一方有没有正经的将领（同伴不算：同伴倒下不至于全军溃散）
func _real_gens(team: int) -> bool:
	for g in (b.att_gens if team == 0 else b.def_gens):
		if Game.gens.has(g) and str(Game.gens[g].get("held", "")) != "comp":
			return true
	return false


func _finish_numeric() -> void:
	if over:
		return
	over = true
	numeric = true
	var pw := [0.0, 0.0]
	for team in 2:
		for u in units[team]:
			if not u.dead:
				pw[team] += u.hp * u.dmg
		pw[team] += pool[team] * 500.0
	if retreated and b.leads:
		winner = 1 - pteam
	else:
		winner = 0 if pw[0] * randf_range(0.8, 1.2) > pw[1] * randf_range(0.8, 1.2) else 1
	end_t = 1.8


func _make_result() -> void:
	var left := [0, 0]
	for team in 2:
		var alive := minf(troops[team], soldiers_alive(team) + pool[team] + fled[team])
		if team == winner:
			alive = alive * 0.75 if numeric else alive + 0.3 * (troops[team] - alive)
		else:
			alive = alive * (0.35 if numeric else 0.7)
		left[team] = int(alive)
	var pct := 0.0
	if is_instance_valid(player) and not player.dead:
		pct = player.hp / player.max_hp
	var gen_hp := {}      # 各将收兵时的伤势：若还有宫城之战，带伤上阵
	for team in 2:
		for u in units[team]:
			if u.is_general:
				gen_hp[u.gname] = 0.0 if u.dead else clampf(u.hp / u.max_hp, 0.0, 1.0)
	result = {
		"gen_hp": gen_hp,
		"winner": winner, "att_left": left[0], "def_left": left[1], "kills": kills,
		"gen_kills": gen_kills, "hp_pct": pct, "player_down": player_down,
		"loot": loot, "squad": squad_res.values(), "gens_down": gens_down,
	}


func _show_result() -> void:
	_make_result()
	if Game.autopilot:
		_leave()
		return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var won := winner == pteam
	Sfx.play("victory" if won else "defeat")
	var title := Lang.t("胜　利") if won else Lang.t("败　北")
	var body := Lang.t("%s军 余 %d　｜　%s军 余 %d\n\n亲手斩获 %d 人　击破敌将 %d 员") % [names[0], int(result.att_left), names[1], int(result.def_left), kills, gen_kills]
	if not loot.is_empty():
		var ln: Array = []
		for id in loot:
			ln.append(Game.item_name(id))
		body += Lang.t("\n缴获：") + "、".join(ln)
	if player_down:
		body += Lang.t("\n你身负重伤，战局由余部自行了结。")
	elif retreated:
		body += Lang.t("\n你下令鸣金收兵。") if b.leads else Lang.t("\n你退出了战阵。")
	var next := Lang.t("返回")
	if Game.needs_palace(b, result):
		title = Lang.t("城　破") if pteam == 0 else Lang.t("外城失守")
		var hn: String = Game.hall_name(str(b.to))
		body += Lang.t("\n\n%s是%s的国都——%s退守%s，尚有最后一战！") % [b.to, names[1], names[1], hn]
		next = (Lang.t("杀入") if pteam == 0 else Lang.t("退守")) + hn
	result_panel = _panel(title, Color("#ffd98a") if won else Color("#c06060"), body, [[next, _leave]])


func _exit_tree() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8


func _leave() -> void:
	get_tree().paused = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Game.finish_battle(result)
	if Game.pending_battle != null and Game.pending_battle.type == "palace":
		# 国都外城已破：接着打宫城
		if Game.autopilot:
			get_parent().add_child(load("res://scenes/Battle.tscn").instantiate())
			queue_free()
		else:
			get_tree().change_scene_to_file("res://scenes/Battle.tscn")
		return
	if not Game.autopilot:
		get_tree().change_scene_to_file("res://scenes/Main.tscn")


# ───────────── 每帧 ─────────────

func _process(delta: float) -> void:
	if get_tree().paused:
		return
	clock += delta
	warn_t -= delta
	_fx_tick(delta)
	me_back = Vector3.ZERO
	if is_instance_valid(player):
		Sfx.listener = player.position
		if crowded and not player.dead:      # 物理步数少于画面帧数：把你的人物摆在上一步和这一步之间，走动才不一顿一顿
			me_back = (player.prev_pos - player.position) * (1.0 - Engine.get_physics_interpolation_fraction())
			me_back.y = 0.0
			if me_back.length_squared() > 2.0:      # 是挪过去的（上城、下马道）
				me_back = Vector3.ZERO
			player.model.position = player.global_transform.basis.inverse() * me_back
	if siege:
		crowd_t -= delta
		if crowd_t <= 0.0:
			crowd_t = 0.5
			_count_crowd()
	if not over and clock - last_hit_t > 45.0:
		_finish_numeric()      # 两军久不接战：按余部实力了结
	var js: Vector2 = Game.joy_stick(1)
	if not over:      # 没有鼠标：方向键转视角（也用来定出招方向）
		js += Vector2(float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_DOWN)) - float(Input.is_physical_key_pressed(KEY_UP)))
		js = js.limit_length(1.0)
	look_acc = look_acc * exp(-delta * 7.0) + js * delta * 420.0
	_update_arrow()
	if spectating and not over:
		if spec == null or not is_instance_valid(spec) or spec.dead:
			spec = null
			var bd := INF
			for u in units[pteam]:
				var dd: float = u.position.distance_squared_to(cam_target)
				if not u.dead and dd < bd:
					bd = dd
					spec = u
			if spec == null:
				_finish_numeric()
	yaw -= js.x * delta * 2.8
	pitch = clampf(pitch + js.y * delta * 1.6, -0.45, 1.15)
	shake = maxf(0.0, shake - delta * 1.6)
	_update_cam(minf(1.0, delta * 14.0))
	if not feed.is_empty():
		var bb := ""
		for it in feed:
			it[2] -= delta
			bb += "[color=#%s]%s[/color]\n" % [Color(it[1], clampf(it[2], 0.0, 1.0)).to_html(true), it[0]]
		feed = feed.filter(func(x): return x[2] > 0.0)
		feed_lbl.text = bb
	elif feed_lbl.text != "":
		feed_lbl.text = ""
	cross.visible = is_instance_valid(player) and player.is_ranged() and not over
	if not over:
		check_t -= delta
		if check_t <= 0.0:
			check_t = 0.4
			_reinforce()
			_check_rout()
	elif end_t > 0.0:
		end_t -= delta
		if end_t <= 0.0:
			_show_result()
	if msg_t > 0.0:
		msg_t -= delta
		if msg_t <= 0.0:
			msg_lbl.text = Lang.fix("")
	_update_hud()


# 准星旁的小箭头：下一击从哪边来
func _update_arrow() -> void:
	if dir_arrow == null:
		return
	var show: bool = is_instance_valid(player) and not player.dead and not player.is_ranged() and not over
	dir_arrow.visible = show
	if not show:
		return
	var mv: String = player.cur_move if player.attack_t >= 0.0 else ""
	if mv == "":
		var la := look_acc
		if la.length() > 5.0:
			mv = ("slash_r" if la.x > 0.0 else "slash_l") if absf(la.x) >= absf(la.y) else ("chop" if la.y < 0.0 else "thrust")
		else:
			mv = player.last_pick
	var off := {"slash_r": Vector2(46, 0), "slash_l": Vector2(-46, 0), "chop": Vector2(0, -46), "thrust": Vector2(0, 46)}
	if not off.has(mv):
		dir_arrow.visible = false
		return
	dir_arrow.position = Vector2(800, 450) + off[mv]
	dir_arrow.rotation = (-off[mv]).angle()
	dir_arrow.color = Color(1.0, 0.85, 0.4, 0.95) if player.attack_t >= 0.0 else Color(1, 1, 1, 0.4)


func _update_cam(k: float) -> void:
	var mounted: bool = is_instance_valid(player) and player.mounted
	if spectating and spec != null and is_instance_valid(spec):
		cam_target = cam_target.lerp(spec.position, k * 0.3)
	elif is_instance_valid(player) and not player.dead:
		cam_target = cam_target.lerp(player.position + me_back, k)
	# 越肩视角：镜头略偏在右肩后方，人物不挡准星
	var right := Vector3(cos(yaw), 0, -sin(yaw))
	var dist := cam_dist + (1.6 if mounted else 0.0)
	var t := cam_target + Vector3(0, 2.25 if mounted else 1.62, 0) + right * (0.55 if not mounted else 0.3)
	var off := Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * dist
	var p := t + off
	p.y = maxf(p.y, ground_y(p.x, p.z) + 0.35)
	if shake > 0.0:
		p += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * 0.25
	cam.position = p
	cam.look_at(t + Vector3(0, 0.25, 0))
	var drawing: bool = is_instance_valid(player) and player.is_ranged() and player.attack_t >= 0.0 and not player.hit_done
	cam.fov = lerpf(cam.fov, 48.0 if drawing else 70.0, minf(1.0, k * 0.6))


func _input(e: InputEvent) -> void:
	if (get_tree().paused or (over and end_t <= 0.0)) and e is InputEventJoypadButton and e.pressed \
			and (e.button_index == JOY_BUTTON_A or e.button_index == JOY_BUTTON_B):
		var f := get_viewport().gui_get_focus_owner()
		if f is Button:
			get_viewport().set_input_as_handled()
			f.pressed.emit()
		return
	if over and end_t <= 0.0:
		return
	if e is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= e.relative.x * 0.004
		pitch = clampf(pitch + e.relative.y * 0.003, -0.45, 1.15)
		look_acc += e.relative
	elif e is InputEventMouseButton and e.pressed:
		if e.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_dist = maxf(2.6, cam_dist - 0.5)
		elif e.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_dist = minf(16.0, cam_dist + 0.6)
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_ESCAPE:
				_toggle_pause()
			KEY_TAB:
				if spectating and not over:
					_finish_numeric()
			KEY_Q:
				_cycle_weapon()
			KEY_R:
				_toggle_mount()
			KEY_1:
				_set_order(0)
			KEY_2:
				_set_order(1)
			KEY_3:
				_set_order(2)
			KEY_4:
				_select_group("all")
			KEY_5:
				_select_group("inf")
			KEY_6:
				_select_group("arc")
			KEY_7:
				_select_group("cav")
	elif e is InputEventJoypadButton and e.pressed:
		match e.button_index:
			JOY_BUTTON_START:
				if spectating and not over:
					_finish_numeric()
				else:
					_toggle_pause()
			JOY_BUTTON_Y:
				_cycle_weapon()
			JOY_BUTTON_BACK:
				_toggle_mount()
			JOY_BUTTON_DPAD_UP:
				_set_order(0)
			JOY_BUTTON_DPAD_LEFT:      # 左右：换号令对象（全体 / 步卒 / 弓手 / 骑兵）
				_select_group(ORDER_SELS[(ORDER_SELS.find(order_sel) + 3) % 4])
			JOY_BUTTON_DPAD_RIGHT:
				_select_group(ORDER_SELS[(ORDER_SELS.find(order_sel) + 1) % 4])
			JOY_BUTTON_DPAD_DOWN:      # 下：跟随 ↔ 坚守
				var cur_o: int = int(orders["inf" if order_sel == "all" else order_sel])
				_set_order(2 if cur_o != 2 else 1)


func _cycle_weapon() -> void:
	if not is_instance_valid(player) or player.dead or player.attack_t >= 0.0 or get_tree().paused:
		return
	if wslots.size() < 2:
		_msg(Lang.t("只带了一件兵器（兵器栏有四格；弓要另带一格箭）"))
		return
	var id: String = wslots[(wslots.find(player.item_id) + 1) % wslots.size()]
	player.set_item(id)
	_msg(Lang.t("换用：%s") % Game.item_name(id))


# 下马：战马留在原地；回到马旁再按一次上马
func _toggle_mount() -> void:
	if not is_instance_valid(player) or player.dead or get_tree().paused or over:
		return
	if player.mounted:
		if not player.set_mounted(false):
			return
		horse_prop = HumanoidScript.new()
		world.add_child(horse_prop)
		horse_prop.build_horse_only(colors[pteam], player.horse_col)
		horse_prop.position = player.position
		horse_prop.rotation.y = player.rotation.y
		horse_zone = player.zone
		player.position += Vector3(cos(player.rotation.y), 0, -sin(player.rotation.y)) * 1.2
		_msg(Lang.t("下马步战"))
	elif horse_prop != null:
		if player.zone != horse_zone or player.position.distance_to(horse_prop.position) > 4.0:
			_msg(Lang.t("战马不在身边"))
			return
		var at := horse_prop.position
		var ry := horse_prop.rotation.y
		if player.set_mounted(true):
			horse_prop.queue_free()
			horse_prop = null
			player.position = at
			player.rotation.y = ry
			player.face_yaw = ry
			_msg(Lang.t("上马"))
	else:
		_msg(Lang.t("你没有带战马上阵"))


func group_of(u) -> String:
	return "cav" if u.mounted else ("arc" if u.is_ranged() else "inf")


func order_for(u) -> int:
	return int(orders[group_of(u)])


# 对选中的兵种下令
func _set_order(o: int) -> void:
	for g in orders:
		if order_sel == "all" or order_sel == g:
			orders[g] = o
	if o == 2:
		for u in units[pteam]:
			if u.in_squad and (order_sel == "all" or order_sel == group_of(u)):
				u.hold_pos = u.position
	for u in units[pteam]:      # 下了号令就出阵听令：不再跟着大阵走
		if (u.in_squad or u.is_player) and (order_sel == "all" or order_sel == group_of(u)):
			u.formed = false
	_msg(Lang.t("%s：%s") % [_sel_name(order_sel), [Lang.t("冲锋"), Lang.t("跟随"), Lang.t("坚守")][o]])


func _select_group(g: String) -> void:
	order_sel = g
	_msg(Lang.t("号令对象：%s") % _sel_name(g))


func _sel_name(g: String) -> String:
	return {"all": Lang.t("全体"), "inf": Lang.t("步卒"), "arc": Lang.t("弓手"), "cav": Lang.t("骑兵")}[g]


func _toggle_pause() -> void:
	if over:
		return
	if get_tree().paused:
		get_tree().paused = false
		pause_panel.queue_free()
		pause_panel = null
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		var help := Lang.t("手柄（Joy-Con）：左摇杆 移动　右摇杆 视角　ZR/R 攻击　ZL/L 格挡\nX 换兵器　− 上马/下马　按下左摇杆 疾跑　十字键 号令（上 冲锋　下 跟随/坚守　左右 换兵种）　＋ 暂停\n键鼠：WASD 移动　鼠标 视角　左键 攻击　右键 格挡\nQ 换兵器　R 上马/下马　Shift 疾跑　滚轮 远近　1/2/3 冲锋/跟随/坚守　4/5/6/7 全体/步卒/弓手/骑兵\n\n出招：按住攻击键 = 举起兵器蓄势，松开 = 劈出；蓄得久些力道更大\n四个方向：按下攻击键的一瞬，视角往哪边带，兵器就从哪边来——右 = 右斩　左 = 左斩　上 = 当头劈下　下 = 突刺\n（准星旁的小箭头就是下一击的方向；视角不动时看脚下推着的方向）\n一击只中一人。迎着对手冲上去的一击更重（速度加成），打在头上更重\n蓄势时按格挡 = 收招（虚晃一下）\n格挡：有盾举盾，没盾用兵器招架；对手兵器落下前一瞬才举挡 = 完美招架，对手被震开\n弓：准星所指即箭的去向，按住拉满再放\n骑马：带着速度能把步卒撞开；马也会挨打，马倒了人就落地；别往端平的长枪上撞\n你倒下后战斗不会停：部下接着打，Tab / ＋ 可交给余部了结\n攻城：走到云梯脚下朝城墙走 = 登城；城头内侧有马道下到城里；城门可以砍破\n\n已连接手柄：") + Game.joy_names() + Lang.t("\n\n跳：空格 / 手柄 B。跃起时不会被人挡住，能从人堆里跳出去；骑着马也能跳") + Lang.t("\n没有鼠标也能打：J 攻击（按住蓄势、松开出手）　K 格挡　方向键 转视角——出手前按一下方向键就是定出招方向") + Lang.t("\n骑马：W 催马、S 收缰（停住后再按是倒退），A / D 拨转马头；马起步、收住都要时间，跑得越快弯越大。兵器朝视角所指的方向挥")
		pause_panel = _panel(Lang.t("暂　停"), Color.WHITE, help, [[Lang.t("继续"), _toggle_pause], [Lang.t("鸣金收兵") if b.leads else Lang.t("退出战阵"), _retreat], [Lang.t("回到主界面　（放弃此战）"), _quit_to_menu]])


# 丢下这一仗回主界面：进度停在开战前自动存的那一档
func _quit_to_menu() -> void:
	get_tree().paused = false
	Game.pending_battle = null
	Game.new_game()
	get_tree().change_scene_to_file("res://scenes/Main.tscn")


func _retreat() -> void:
	_toggle_pause()
	retreated = true
	_finish_numeric()


# ───────────── HUD ─────────────

func _lbl(pos: Vector2, sz: Vector2, font_size: int, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.position = pos
	l.size = sz
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	hud.add_child(l)
	return l


func _bar(pos: Vector2, sz: Vector2, col: Color) -> ProgressBar:
	var p := ProgressBar.new()
	p.position = pos
	p.size = sz
	p.show_percentage = false
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = col
	fill.set_corner_radius_all(4)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.55)
	bg.border_color = Color(0, 0, 0, 0.9)
	bg.set_border_width_all(2)
	bg.set_corner_radius_all(4)
	p.add_theme_stylebox_override("fill", fill)
	p.add_theme_stylebox_override("background", bg)
	hud.add_child(p)
	return p


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Control.new()
	hud.theme = Game.theme
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# 左：我方  右：敌方
	var order := [pteam, 1 - pteam]
	for i in 2:
		var t: int = order[i]
		var x := 60.0 if i == 0 else 940.0
		bars[t] = _bar(Vector2(x, 44), Vector2(600, 22), colors[t])
		bars[t].max_value = maxi(1, initial[t])
		if i == 1:
			bars[t].fill_mode = ProgressBar.FILL_END_TO_BEGIN
		bar_lbls[t] = _lbl(Vector2(x, 12), Vector2(600, 30), 22, HORIZONTAL_ALIGNMENT_LEFT if i == 0 else HORIZONTAL_ALIGNMENT_RIGHT)
	kills_lbl = _lbl(Vector2(660, 38), Vector2(280, 30), 20, HORIZONTAL_ALIGNMENT_CENTER)
	msg_lbl = _lbl(Vector2(300, 150), Vector2(1000, 50), 34, HORIZONTAL_ALIGNMENT_CENTER)
	msg_lbl.add_theme_color_override("font_color", Color("#ffe08a"))
	hp_bar = _bar(Vector2(60, 838), Vector2(420, 26), Color("#c8372d"))
	hp_lbl = _lbl(Vector2(60, 806), Vector2(420, 30), 20)
	order_lbl = _lbl(Vector2(60, 772), Vector2(700, 30), 18)
	var hint := _lbl(Vector2(640, 838), Vector2(920, 30), 16, HORIZONTAL_ALIGNMENT_RIGHT)
	hint.text = Lang.fix(Lang.t("左键 按住蓄势·松开出手（出手前带一下鼠标定方向）　右键 格挡　Q 换兵器　R 上下马　Esc 暂停/说明").replace("R ", Lang.t("空格 跳　") + "R ") + Lang.t("\n无鼠标：J 攻击　K 格挡　方向键 视角"))
	if not Input.get_connected_joypads().is_empty():
		hint.text = Lang.fix(Lang.t("ZR 按住蓄势·松开出手（右摇杆定方向）　ZL 格挡　X 换兵器　− 上下马　＋ 暂停/说明").replace("X ", Lang.t("B 跳　") + "X "))
	weapon_lbl = _lbl(Vector2(500, 838), Vector2(300, 30), 20)
	feed_lbl = RichTextLabel.new()
	feed_lbl.bbcode_enabled = true
	feed_lbl.position = Vector2(60, 560)
	feed_lbl.size = Vector2(420, 200)
	feed_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed_lbl.scroll_active = false
	feed_lbl.add_theme_font_size_override("normal_font_size", 18)
	feed_lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	feed_lbl.add_theme_constant_override("outline_size", 5)
	hud.add_child(feed_lbl)
	dir_arrow = Polygon2D.new()
	dir_arrow.polygon = PackedVector2Array([Vector2(12, 0), Vector2(-8, -9), Vector2(-8, 9)])
	dir_arrow.visible = false
	hud.add_child(dir_arrow)
	cross = _lbl(Vector2(780, 428), Vector2(40, 40), 26, HORIZONTAL_ALIGNMENT_CENTER)
	cross.text = "+"
	cross.visible = false
	obj_lbl = _lbl(Vector2(300, 74), Vector2(1000, 30), 18, HORIZONTAL_ALIGNMENT_CENTER)
	obj_lbl.add_theme_color_override("font_color", Color("#ffe9b0"))
	var kind := (Lang.t("攻城") if pteam == 0 else Lang.t("守城")) if siege else (Lang.t("水战") if naval else (Lang.t("剿匪") if b.type == "bandit" else Lang.t("野战")))
	var tname: String = {"mountain": "山地", "hill": "丘陵", "forest": "密林", "coast": "水滨"}.get(terrain, "")
	if palace:
		_msg(Lang.t("%s · %s之战") % [b.to, hall.name])
	else:
		_msg("%s · %s　%s" % [b.to, kind, (Lang.t("水上") if naval else (str(bio.name) + ((" · " + Lang.t(tname)) if tname != "" else "")))])
	if last_stand:
		msg_lbl.text += Lang.fix(Lang.t("\n%s已无路可退——背水一战！") % names[1])
		msg_t = 5.0


func _update_hud() -> void:
	for t in 2:
		bars[t].value = units[t].size() + pool[t]
		var est := int(minf(troops[t], soldiers_alive(t) + pool[t]))
		if palace:
			bar_lbls[t].text = Lang.fix(Lang.t("%s%s　%d 人") % [names[t], (Lang.t("禁卫") if hall.grand else Lang.t("亲卫")) if t == 1 else Lang.t("军"), units[t].size()])
		elif b.type == "bandit":
			bar_lbls[t].text = Lang.fix(Lang.t("%s　%d 人") % [names[t], units[t].size()])
		else:
			bar_lbls[t].text = Lang.fix(Lang.t("%s军　%d") % [str(names[t]).trim_suffix("军"), est])
	kills_lbl.text = Lang.fix(Lang.t("斩获 %d") % kills)
	if is_instance_valid(player):
		hp_bar.max_value = player.max_hp
		hp_bar.value = maxf(0.0, player.hp)
		hp_lbl.text = Lang.fix("%s　%d / %d" % [Game.player.name, int(maxf(0.0, player.hp)), int(player.max_hp)])
	if is_instance_valid(player):
		var mv_name := ""
		if player.attack_t >= 0.0:
			mv_name = "　" + str(FighterScript.MOVES[player.cur_move].cn)
		weapon_lbl.text = Lang.fix("【%s】%s%s%s" % [Game.item_name(player.item_id), Lang.t("·骑") if player.mounted else "", (Lang.t("　箭 %d") % player.ammo) if player.is_ranged() else "", mv_name])
	if siege and is_instance_valid(player):
		var gate_s := Lang.t("城门 %d%%") % int(maxf(0.0, gate_hp) / GATE_HP * 100.0)
		if gate_open:
			gate_s = Lang.t("城门已破") if gate2_open else Lang.t("外门已破 · 内门 %d%%") % int(maxf(0.0, gate2_hp) / (GATE_HP * 0.8) * 100.0)
		var zs: String = zone_name(player.zone)
		if pteam == 0:
			obj_lbl.text = Lang.fix("【%s】%s　%s" % [zs, [Lang.t("击退出城之敌，走到云梯下登城，或砍破城门"), Lang.t("肃清城头，从内侧马道下城"), Lang.t("巷战：杀向府衙，击溃守军")][player.zone], gate_s])
		else:
			obj_lbl.text = Lang.fix("【%s】%s　%s" % [zs, [Lang.t("城外迎敌；可从云梯或城门回城"), Lang.t("守住城头，把登城之敌砍下去"), Lang.t("巷战：守住府衙")][player.zone], gate_s])
	if squad_n > 0:
		var on := [Lang.t("冲锋"), Lang.t("跟随"), Lang.t("坚守")]
		order_lbl.text = Lang.fix(Lang.t("随军 %d 人　号令〔%s〕　步:%s 弓:%s 骑:%s") % [squad_n, _sel_name(order_sel), on[int(orders.inf)], on[int(orders.arc)], on[int(orders.cav)]])
	else:
		order_lbl.text = Lang.fix("")


func _msg(s: String) -> void:
	if msg_lbl != null:
		msg_lbl.text = Lang.fix(s)
		msg_t = 3.0


func _panel(title: String, title_col: Color, body: String, buttons: Array) -> Control:
	var center := CenterContainer.new()
	hud.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.08, 0.06, 0.94)
	sb.border_color = Color("#8a6d3b")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(22)
	pc.add_theme_stylebox_override("panel", sb)
	center.add_child(pc)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 18)
	pc.add_child(vb)
	var t := Label.new()
	t.text = Lang.fix(title)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.add_theme_font_size_override("font_size", 52)
	t.add_theme_color_override("font_color", title_col)
	vb.add_child(t)
	var l := Label.new()
	l.text = Lang.fix(body)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(620, 0)
	l.add_theme_font_size_override("font_size", 20)
	vb.add_child(l)
	var hb := HBoxContainer.new()
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 24)
	vb.add_child(hb)
	for bt in buttons:
		var btn := Button.new()
		btn.text = Lang.fix(bt[0])
		btn.custom_minimum_size = Vector2(180, 46)
		btn.pressed.connect(bt[1])
		hb.add_child(btn)
	hb.get_child(0).grab_focus.call_deferred()
	return center
