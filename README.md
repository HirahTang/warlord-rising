# Warlord Rising · 乱世从戎

A historical strategy game built in Godot 4: start as a common soldier, fight
your way up in real-time 3D battles, and end as a warlord ruling an empire.
The map runs from Britain and North Africa to Korea and Japan, across four eras.

从一名小卒做起，在 3D 战场上亲手拼杀，一路做到割据一方的霸主。地图西起不列颠与北非，
东到朝鲜与日本，共四个时代。

![Strategy map](docs/map.png)
![Siege: on the wall, the gate broken, the city below](docs/battle.png)

## Features · 特色

- **2.5D campaign map · 2.5D 大地图** — real relief (mountains, forests, rivers,
  sea) with walled cities, villages, and parties shown as animated figures.
  March freely; time passes only while you move or wait. Bandits, patrols,
  caravans and armies roam the world: the strong chase you, the weak run.
  立体地形上的城池、村落与队伍；山贼、巡境的将领、商队、大军都在图上游走。
- **Directional combat · 方向战斗** — hold to ready a stroke, release to strike;
  the direction you push picks left slash, right slash, overhead or thrust.
  Shields, parries, perfect parries, feints, mounted charges, manually aimed
  bows with limited arrows, and separate orders for infantry, archers and
  cavalry. One blow hits one man; speed adds damage; horses can be struck down
  and can ride men over; if you fall, your men fight on.
  按住蓄势、松开出手；举盾、招架、完美招架、虚晃、冲锋；弓要带箭；步、弓、骑分别下令。
  一击只中一人，速度加伤害，马会被砍倒也能撞人；你倒下了部下接着打。
- **Faces · 容貌** — every soldier has their own face; shape yours with 18
  sliders in the face editor. 每个士兵各有一张脸；十八个参数捏出你自己的脸。
- **Equipment · 装备** — four weapon slots (weapons, bow, arrows and shield
  each take one), helmet, body armor, greaves and mount. Cut and thrust damage,
  speed, length, weight; armor protects by hit location. 四格兵器栏，弓与箭各占一格。
- **Towns and villages · 城镇与村庄** — walk the streets in third person: smith,
  recruiter, trading post, tavern. Hire troops for gold, and trade goods whose
  prices rise with distance from where they are produced; one button buys up
  to what you can carry or afford. 可以走进去的城与村：铁匠铺、募兵处、货栈、酒肆；
  花钱募兵，贩运货物，离产地越远越值钱，一键买到驮满或钱花完。
- **Inventory and trade windows · 装备与买卖窗口** — item pictures rendered from
  3D models, drag and drop between pack, equipment slots and the shop, a live
  preview of your character, stat comparison on hover. Recruiting, officers,
  diplomacy, saves and the face editor open as windows too. 物品图由三维模型渲染；
  行囊、装备栏、铺子之间可以拖拽；募兵、将领、外交、存档、捏脸也都是窗口。
- **Meet people on the road · 路上的人** — walk up to any friendly party and
  press E: trade with caravans, ask for news, join an officer's lord, or attack.
  走近任何非敌对的队伍按 E：与商队买卖、打听消息、就地投效，或动手。
- **One party · 一支随军** — your army is the party that follows you. Its size
  is capped by your Command skill, which grows by winning battles and studying.
  March it to an enemy city and press E to besiege; up to 480 soldiers are on
  the field at once, split by the two armies' strength, and the rest arrive as
  reinforcements. 你的军队就是随军的这支队伍，人数上限看统率；带到敌城下按 E 攻城，
  场上同时至多四百八十人，按两军兵力的比例分，其余分批增援。
- **Map & menus · 地图与菜单** — click the map to march (click a city, village
  or party to go there and enter / talk); a bottom bar holds Character, Pack,
  Party, Ledger, Prisoners, Camp and the world Situation, plus Officers and
  Diplomacy once you rule; entering a town opens a centred town menu.
  点地图行军，底栏放人物、行囊、部曲、收支、俘虏、扎营、形势，做了君主还有将领与外交；进城是居中的城镇菜单。
- **Character · 人物** — battles give experience; each level grants one attribute
  point (Might, Command, Wits, Charm) and two skill points across eleven skills.
  打仗得经验升级，分配四项属性与十一项技能。
- **Tavern · 酒肆** — mercenaries, wandering heroes to hire as companions, a
  ransom broker, news, a round of drinks. 佣兵、可结为同伴的游侠、赎金贩子、消息。
- **Upkeep · 军饷粮草士气** — wages every seven days, grain eaten daily, morale
  that drifts with Command and party size; unpaid or hungry men desert, and low
  morale breaks your line sooner. 七天一饷、每天吃粮；欠饷断粮会开小差，士气低更早溃散。
- **Arena · 擂台** — fight three, five or eight alone for a monthly prize.
- **Portrait dialogue · 带头像的对话** — talking to parties, foes and tavern heroes.
- **Spoils & prisoners · 战利品与俘虏** — after a victory a window opens: take the
  arms the enemy dropped (and a looted caravan's goods), hold prisoners to ransom
  in a city or persuade into your party, keep or release captured officers. Some
  of your fallen are only wounded and return after a few days' rest.
  打了胜仗弹出战利品窗口：收兵器甲仗与商队的货，收押俘虏（进城换赎金或劝降），发落被擒的敌将；倒下的部下有一部分只是负伤。
- **Career · 从戎之路** — soldier → officer → governor → warlord → hegemon.
  Recruit officers, send them on campaigns, appoint governors who raise their
  own troops, grant villages as fiefs, move your capital.
  招揽将领、遣将出征、任命自己募兵的太守、分封村落、迁都。
- **Legions · 军团** — as a ruler, group any number of officers into a legion based
  in a border city; it picks its own targets, asks you for funds, and moves its
  base forward as it conquers. The number of legions grows with your territory
  (up to eight); rival powers field legions too. 君主可诏令任意多员将领合为军团，
  驻在边城自己找仗打，军资不够向你请饷，破城后移驻前进；军团数随疆土增加（至多八个），别国同样有军团。
- **Troop transfers · 调兵** — order an officer to move troops and he picks
  the outnumbered border cities himself, bringing spare men from the interior
  trip after trip. Transfer columns and officers
  sent to a post march across the map as visible parties, and enemy armies,
  patrols and bandits can intercept them. 指定一员将领调兵，他自己挑兵力吃亏的边城，把内地的余兵一趟趟带过去；
  调兵队和赴任的将领都在大地图上行军，会被敌军、巡逻队、山贼截击。
- **Tax collectors · 代收村税** — send an officer to tour your villages and
  collect the taxes; he keeps a fifth, and his party can be robbed on the road.
  指定将领带队逐村收税，八成归你、两成归他，路上会被截。
- **Four eras · 四个时代** — Warring States (战国), the fall of Han (汉末),
  Sui–Tang transition (隋末唐初), Five Dynasties (五代十国); each with the
  contemporary powers of Eurasia, from Rome and Parthia to the Caliphate.
- **Sieges · 攻城** — ladders, gates, street fighting through a deep city of
  small houses and lanes, and a final palace fight when a capital falls.
  云梯、城门、纵深街巷里的巷战；国都陷落时还有一场殿堂之战。
- **Diplomacy · 外交** — gifts, alliances, allied reinforcements, betrayal.
- **Chinese and English · 中英双语** — switch on the title screen.

## Run · 运行

Requires [Godot 4.7](https://godotengine.org/) or newer. No other dependencies.

```sh
git clone https://github.com/HirahTang/warlord-rising.git
cd warlord-rising
godot --headless --path . --import   # once: import the character, head and horse models
godot --path .
```

On macOS you can also double-click `乱世从戎.command` (it runs the import step
for you the first time).

## Controls · 操作

The campaign map is played on the keyboard; battles are designed for a gamepad
(tested with Joy-Con) and also work with keyboard and mouse.
大地图用键盘操作；战斗为手柄（Joy-Con）设计，键鼠同样可用。

**Map · 大地图**

| | Keyboard · 键盘 | Gamepad · 手柄 |
|---|---|---|
| March · 行军 | WASD | Left stick · 左摇杆 |
| Wait · 原地等候 | Space | Y |
| Enter city or village, attack, talk to a party · 进城／进村／攻城／搭话 | E or Enter | A |
| Leave, close menu · 出城／关菜单 | Esc | B |
| Menus · 菜单 | ↑↓ + Enter | D-pad + A |
| Pack · 行囊 | I | X |
| Character · 人物 / Party · 部曲 / Ledger · 收支 | C / P / B | (bottom bar · 底栏) |
| Officers · 将领 / Diplomacy · 外交 (rulers · 君主) | K / L | − / (bottom bar · 底栏) |
| Camp · 扎营 / Situation · 形势 | T / M | (bottom bar · 底栏) |
| Saves · 存档 | (System · 系统) | + |
| Zoom · 缩放 | Mouse wheel, − and = | L / R |
| Look around · 移动镜头 | Drag · 拖动 | Right stick (when not marching) |

**Battle · 战斗**

| | Gamepad (Joy-Con / Switch layout) · 手柄 | Keyboard / mouse · 键鼠 |
|---|---|---|
| Move · 移动 | Left stick · 左摇杆 | WASD |
| Camera, aim · 视角／瞄准 | Right stick · 右摇杆 | Mouse · 鼠标 |
| Attack (hold, release) · 攻击（按住蓄势，松开出手） | ZR / R | LMB · 左键 |
| Block, parry · 格挡／招架 | ZL / L | RMB · 右键 |
| Sprint · 疾跑 | Click left stick · 按下左摇杆 | Shift |
| Switch weapon · 换兵器 | X | Q |
| Mount / dismount · 上下马 | − | R |
| Jump · 跳 | B | Space |
| Orders · 号令 | D-pad: ↑ charge, ↓ follow/hold, ←→ pick infantry/archers/cavalry | 1/2/3 charge/follow/hold · 4/5/6/7 all/infantry/archers/cavalry |
| Pause / help · 暂停 | + | Esc |

Push a direction as you press attack to choose the stroke: right, left, back
(overhead) or forward (thrust). The pause screen lists everything.
出手瞬间推着方向选择招式：右斩、左斩、后=下劈、前=突刺。完整说明见暂停界面。

## Credits · 素材

- Human body and animations: *Universal Animation Library* by
  [Quaternius](https://quaternius.com) (CC0).
- Horse: *Farm Animals* pack by Quaternius (CC0).
- Heads and face shapes: [MakeHuman](https://www.makehumancommunity.org) base
  mesh and targets (CC0).

Everything else — scenery, armor, weapons, sound — is generated in code.

## Development · 开发

Everything is GDScript under `scripts/`; scenes are built in code.

```sh
godot --headless --path . -s tools/smoke_test.gd   # regression test, ~7 min, expects "失败项：0"
godot --headless --path . -s tools/world_test.gd   # quick campaign-map simulation
godot --headless --path . -s tools/world_sim.gd -- sanguo 40   # 40-year whole-map simulation (LMAX=n sets the legion cap)
godot --headless --path . -s tools/convoy_test.gd  # troop transfers, map marches and interception
godot --path . -s tools/perf_probe.gd              # frame rate of a large battle (needs a window; MODE=siege|field)
godot --path . -s tools/pose_lab.gd -- dao slash_r,chop 0.2,0.4,0.6   # render attack poses to user://pose.png
python3 tools/prep_mannequin.py <dir>              # rebuild assets/mannequin from the source glTF
python3 tools/prep_head.py <dir>                   # rebuild assets/head from the MakeHuman base mesh and targets
python3 tools/gen_map.py                           # rebuild the campaign-map heightmap (assets/map/height.png)
godot --path . -s tools/ui_test.gd                 # simulated key presses through the map UI (needs a window)
godot --path . -s tools/town_test.gd               # town ↔ menu round trip (needs a window)
godot --path . -s tools/talk_test.gd               # talking to caravans and officers (needs a window)
python3 tools/gen_scenarios.py                     # regenerate scripts/Scenarios.gd
python3 tools/gen_lang.py                          # regenerate scripts/LangData.gd (English text)
python3 tools/gen_audio.py                         # regenerate audio/*.wav
```

`scripts/Scenarios.gd` and `scripts/LangData.gd` are generated — edit the
generators in `tools/`, not the output.

## License

[MIT](LICENSE)
