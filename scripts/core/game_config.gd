extends Node
## Frozen Phase 1 Configuration Contract for USTC Campus Combat (Godot 4.8 Forward+ / Jolt Physics)
## Coordinate Convention (from OSM + Photo-Verified Blueprint):
##   Origin (0, 0, 0) = Guo Moruo Statue (郭沫若先生像)
##   +X = Campus East, +Z = Campus South (-Z = Campus North), +Y = Up (1 unit = 1 meter)

const APP_VERSION := "4.4.3"
const APP_VERSION_CODE := 40403

# ---------------------------------------------------------------------------
# 1:1 Metric Player & Physics Scale
# ---------------------------------------------------------------------------
const PLAYER_HEIGHT: float = 1.75
const PLAYER_CROUCH_HEIGHT: float = 1.12
const PLAYER_RADIUS: float = 0.36
const EYE_HEIGHT: float = 1.62
const CROUCH_EYE_HEIGHT: float = 1.02
const GRAVITY: float = 16.0

# ---------------------------------------------------------------------------
# Named 3D Physics Layers (1-indexed layer numbers & bitmasks matching project.godot)
# ---------------------------------------------------------------------------
const LAYER_NUM_WORLD: int = 1
const LAYER_NUM_DESTRUCTIBLE: int = 2
const LAYER_NUM_DEBRIS: int = 3
const LAYER_NUM_PLAYER: int = 4
const LAYER_NUM_BOT: int = 5
const LAYER_NUM_BOT_HEAD: int = 6
const LAYER_NUM_PROJECTILE: int = 7

const LAYER_WORLD: int = 1 << 0          # 1  - Static terrain, roads, structural slabs
const LAYER_DESTRUCTIBLE: int = 1 << 1   # 2  - Fine-grained masonry walls, glass, props, trees
const LAYER_DEBRIS: int = 1 << 2         # 4  - Jolt RigidBody3D debris chunks & falling trunks
const LAYER_PLAYER: int = 1 << 3         # 8  - Player CharacterBody3D
const LAYER_BOT: int = 1 << 4            # 16 - AI Bot CharacterBody3D body hitbox
const LAYER_BOT_HEAD: int = 1 << 5       # 32 - AI Bot dedicated headshot Area3D/StaticBody3D
const LAYER_PROJECTILE: int = 1 << 6     # 64 - Straight-line bombs & ballistic projectiles

const MASK_SOLID_WORLD: int = LAYER_WORLD | LAYER_DESTRUCTIBLE
const MASK_PLAYER_COLLISION: int = LAYER_WORLD | LAYER_DESTRUCTIBLE | LAYER_DEBRIS | LAYER_BOT
const MASK_BOT_COLLISION: int = LAYER_WORLD | LAYER_DESTRUCTIBLE | LAYER_DEBRIS | LAYER_PLAYER | LAYER_BOT
const MASK_PLAYER_SHOT: int = LAYER_WORLD | LAYER_DESTRUCTIBLE | LAYER_DEBRIS | LAYER_BOT | LAYER_BOT_HEAD
const MASK_BOT_SHOT: int = LAYER_WORLD | LAYER_DESTRUCTIBLE | LAYER_DEBRIS | LAYER_PLAYER | LAYER_BOT | LAYER_BOT_HEAD
const MASK_GRAPPLE: int = LAYER_WORLD | LAYER_DESTRUCTIBLE
const MASK_BOMB_HIT: int = LAYER_WORLD | LAYER_DESTRUCTIBLE | LAYER_DEBRIS | LAYER_BOT | LAYER_BOT_HEAD

# ---------------------------------------------------------------------------
# Player Locomotion & Camera Tuning
# ---------------------------------------------------------------------------
const WALK_SPEED: float = 5.8
const SPRINT_SPEED: float = 9.4
const CROUCH_SPEED: float = 3.1
const ADS_SPEED_MULT: float = 0.58
const AIR_CONTROL_ACCEL: float = 14.0
const GROUND_ACCEL: float = 34.0
const GROUND_DECEL: float = 30.0
const JUMP_VELOCITY: float = 6.9
const PLAYER_MAX_HP: float = 100.0
const BOT_MAX_HP: float = 100.0
const RESPAWN_DELAY: float = 3.0

const FOV_DEFAULT: float = 75.0
const FOV_SPRINT: float = 84.0
const FOV_ADS: float = 42.0
const FOV_SKILL_ADS: float = 48.0
const MOUSE_SENSITIVITY_DEFAULT: float = 0.0022
static var ADS_SENSITIVITY_MULT: float = 0.48
const TUNING_JSON_PATH: String = "res://data/gameplay_tuning.json"

# ---------------------------------------------------------------------------
# Weapons Configuration (Slot 1 = Tactical Assault Rifle, Slot 2 = Precision Sniper Rifle)
# Stored as mutable static dicts reloaded from res://data/gameplay_tuning.json
# after boot.tscn mounts a delta .pck so balance/zoom updates NEVER need a full .exe!
# ---------------------------------------------------------------------------
static var WEAPONS: Dictionary = {
	"rifle": {
		"id": "rifle",
		"slot": 1,
		"display_name": "QBZ-191 战术步枪",
		"short_name": "战术步枪",
		"scene_key": "weapon_tactical_carbine",
		"damage": 28.0,
		"headshot_mult": 2.1,
		"rpm": 660.0,
		"mag_size": 30,
		"reserve_max": -1,
		"infinite_ammo": true,
		"reload_time": 1.65,
		"pellets": 1,
		"spread_hip": 0.016,
		"spread_ads": 0.0022,
		"recoil_pitch": 1.25,
		"recoil_yaw": 0.38,
		"wall_damage": 24.0,
		"range": 195.0,
		"automatic": true,
		"ads_fov": 38.0,
		"has_sniper_scope": false,
	},
	"sniper": {
		"id": "sniper",
		"slot": 2,
		"display_name": "CS/LR4 战术狙击枪",
		"short_name": "战术狙击",
		"scene_key": "weapon_marksman_rifle",
		"damage": 88.0,
		"headshot_mult": 2.4,
		"rpm": 54.0,
		"mag_size": 5,
		"reserve_max": -1,
		"infinite_ammo": true,
		"reload_time": 2.10,
		"pellets": 1,
		"spread_hip": 0.042,
		"spread_ads": 0.0002,
		"recoil_pitch": 4.2,
		"recoil_yaw": 0.65,
		"wall_damage": 92.0,
		"range": 340.0,
		"automatic": false,
		"ads_fov": 18.0,
		"has_sniper_scope": true,
	},
}

# ---------------------------------------------------------------------------
# Grapple Hook Configuration (Input: E ONLY — NEVER F!)
# ---------------------------------------------------------------------------
const GRAPPLE: Dictionary = {
	"max_range": 46.0,
	"pull_speed": 26.5,
	"pull_accel": 64.0,
	"swing_damping": 0.12,
	"cooldown": 1.6,
	"release_boost": 4.8,
	"detach_distance": 2.6,
	"min_distance": 2.2,
	"rope_thickness": 0.045,
}

# ---------------------------------------------------------------------------
# Straight-Line Arcane / Demolition Skill Configuration
# Input Contract: Q toggles Skill Equip State -> LMB casts straight-line orb, RMB focuses/aims
# High-impact tactical breach power (carves wide structural holes & topples columns!)
# ---------------------------------------------------------------------------
static var BOMB_SKILL: Dictionary = {
	"id": "demolition_bomb",
	"display_name": "奥术爆破",
	"launcher_scene_key": "weapon_launcher",
	"projectile_scene_key": "weapon_bomb",
	"speed": 42.0,
	"gravity": 0.0,
	"max_lifetime": 4.5,
	"max_charges": 2,
	"cooldown": 7.0,
	"blast_radius": 4.4,
	"crater_radius": 3.5,
	"crater_depth": 0.72,
	"entity_damage": 100.0,
	"player_damage_max": 100.0,
	"structural_damage": 175.0,
	"impulse_strength": 20.5,
	"self_damage_mult": 0.30,
	"ads_fov": 48.0,
	"recoil_pitch": 2.2,
}

# ---------------------------------------------------------------------------
# Deployable Destructible Physical Wall Skill (F toggles Preview -> RMB Vertical/Horizontal -> LMB Deploys)
# Exact tuned dimensions matching 9 x 8 grid of 0.42m x 0.34m concrete blocks
# ---------------------------------------------------------------------------
static var BARRIER_SKILL: Dictionary = {
	"cooldown": 9.0,
	"max_charges": 2,
	"width": 3.78,
	"height": 2.72,
	"thickness": 0.34,
	"forward_dist": 2.05,
	"far_dist": 3.20,
	"min_clearance": 1.05,
	"block_hp": 52.0,
	"max_active_per_owner": 0,
}

# ---------------------------------------------------------------------------
# Extensible Multi-Skill Loadout Catalog (Grapple is a universal movement ability, NOT a skill slot)
# Shared single source of truth for HUD ability dock, Title Screen loadout strip, & future skill picker
# ---------------------------------------------------------------------------
const SKILL_LOADOUT_CATALOG: Dictionary = {
	"grapple": {
		"id": "grapple",
		"display_name": "战术抓钩",
		"short_name": "抓钩",
		"category": "通用机动",
		"is_universal_ability": true,
		"icon": "grapple",
		"action": "grapple",
		"default_key": "E",
		"cooldown": 1.6,
		"max_charges": 1,
		"hero_slot": false,
		"accent_color": Color(0.56, 0.78, 0.94, 1.0),
		"unlocked": true,
		"coming_soon": false,
		"description": "钢索抓钩",
	},
	"arcane_blast": {
		"id": "arcane_blast",
		"display_name": "奥术爆破",
		"short_name": "奥术爆破",
		"category": "爆破技能",
		"is_universal_ability": false,
		"icon": "arcane",
		"action": "skill_toggle",
		"default_key": "Q",
		"cooldown": 7.0,
		"max_charges": 2,
		"hero_slot": false,
		"accent_color": Color(0.84, 0.71, 0.43, 1.0),
		"unlocked": true,
		"coming_soon": false,
		"description": "左键发射 · 右键瞄准",
	},
	"barrier_wall": {
		"id": "barrier_wall",
		"display_name": "构筑墙体",
		"short_name": "构筑墙体",
		"category": "构筑技能",
		"is_universal_ability": false,
		"icon": "barrier",
		"action": "skill_wall",
		"default_key": "F",
		"cooldown": 9.0,
		"max_charges": 2,
		"hero_slot": false,
		"accent_color": Color(0.54, 0.78, 0.94, 1.0),
		"unlocked": true,
		"coming_soon": false,
		"description": "左键放置 · 右键竖直/水平",
	},
	"extensible_slot": {
		"id": "extensible_slot",
		"display_name": "自选技能槽",
		"short_name": "扩展槽",
		"category": "扩展",
		"is_universal_ability": false,
		"icon": "plus",
		"action": "",
		"default_key": "3",
		"cooldown": 0.0,
		"max_charges": 0,
		"hero_slot": false,
		"accent_color": Color(0.64, 0.70, 0.78, 1.0),
		"unlocked": false,
		"coming_soon": true,
		"subtitle": "敬请期待",
		"description": "预留扩展战术技能位，支持后续自由装配技能",
	},
}

const DEFAULT_SKILL_LOADOUT: Dictionary = {
	"slot_1": "arcane_blast",
	"slot_2": "barrier_wall",
}

const SKILL_LOADOUT_SLOT_ORDER: Array[String] = ["slot_1", "slot_2"]

# ---------------------------------------------------------------------------
# Fine-Grained Building Destruction & Debris Crush Configuration
# ---------------------------------------------------------------------------
const DESTRUCTION: Dictionary = {
	"block_width": 0.55,
	"block_height": 0.45,
	"block_depth": 0.36,
	"brick_hp": 45.0,
	"concrete_hp": 85.0,
	"plaster_hp": 35.0,
	"glass_hp": 12.0,
	"wood_hp": 38.0,
	"tree_trunk_hp": 90.0,
	"max_active_debris": 160,
	"debris_lifetime": 14.0,
	"debris_mass_brick": 26.0,
	"debris_mass_concrete": 42.0,
	"debris_mass_tree": 140.0,
	"crush_min_speed": 3.5,
	"crush_min_mass": 14.0,
	"crush_min_fall_height": 1.4,
	"crush_damage_per_momentum": 0.42,
	"crush_max_damage": 120.0,
	"crush_cooldown": 0.35,
}

# ---------------------------------------------------------------------------
# Authentic 1:1 USTC East Campus Coordinate Blueprint (Guo Moruo Plaza Hero Core)
# ---------------------------------------------------------------------------
const PLAYABLE_BOUNDS: Rect2 = Rect2(-76.0, -82.0, 200.0, 236.0) # X[-76..+124], Z[-82..+154]
const ARENA_MIN: Vector3 = Vector3(-76.0, -2.0, -82.0)
const ARENA_MAX: Vector3 = Vector3(124.0, 42.0, 154.0)

const ROADS: Dictionary = {
	"qinfen_z": -11.5,     # 勤奋路 (E-W north of Guo Moruo Plaza)
	"hongzhuan_z": 93.0,   # 红专路 (E-W pedestrian road north of Old Library)
	"guomoruo_x": -77.6,   # 郭沫若路 (N-S west boundary)
	"tianshi_x": 75.3,     # 天使路 (N-S east road between Plaza & H2O Auditorium)
	"hanhai_z": -93.8,     # 瀚海路 (E-W north of First Teaching Building)
	"zhongzhi_z": 44.5,    # 中直路 (E-W west axis toward West Main Gate)
	"road_width": 8.4,
}

const LANDMARKS: Dictionary = {
	"guo_moruo_statue": {
		"label": "郭沫若像",
		"pos": Vector3(0.0, 0.0, 0.0),
		"terrace_rect": Rect2(-10.2, -7.8, 20.6, 12.8), # X[-10.2..+10.4], Z[-7.8..+5.0]
		"pedestal_size": Vector3(2.4, 2.2, 2.0),
		"statue_height": 2.8,
	},
	"first_teaching_building": {
		"label": "第一教学楼 201#",
		"bounds": Rect2(-61.4, -77.8, 123.8, 55.4),     # X[-61.4..+62.4], Z[-77.8..-22.4]
		"height": 17.7,
		"floors": 4,
		"floor_height": 4.2,
		"main_spine": Rect2(-61.4, -77.8, 123.8, 18.8), # Z[-77.8..-59.0]
		"central_hall": Rect2(-16.0, -59.0, 32.6, 4.6), # Z[-59.0..-54.4]
		"west_wing": Rect2(-61.4, -59.0, 13.7, 35.4),   # X[-61.4..-47.7], Z[-59.0..-23.6]
		"west_head": Rect2(-61.4, -36.0, 20.6, 12.4),   # X[-61.4..-40.8], Z[-36.0..-23.6]
		"east_wing": Rect2(49.0, -59.0, 13.3, 36.5),    # X[+49.0..+62.3], Z[-59.0..-22.5]
		"east_head": Rect2(42.3, -34.8, 19.9, 12.3),    # X[+42.3..+62.2], Z[-34.8..-22.5]
		"south_portico": Vector3(0.0, 0.0, -54.4),
		"north_entrance": Vector3(0.0, 0.0, -76.8),
		"forecourt_drives_x": [-37.7, 0.0, 38.8],
	},
	"old_library": {
		"label": "图 书 馆",
		"bounds": Rect2(-55.8, 118.4, 117.3, 32.7),     # X[-55.8..+61.5], Z[+118.4..+151.1]
		"center_block": Rect2(-15.0, 126.0, 34.2, 17.0),
		"west_wing": Rect2(-55.8, 119.5, 40.8, 25.0),
		"east_wing": Rect2(19.2, 119.5, 42.3, 25.0),
		"center_height": 16.5,
		"wing_height": 12.8,
		"entrance": Vector3(0.5, 0.0, 126.0),
		"cedars": [Vector3(-15.0, 0.0, 114.0), Vector3(17.0, 0.0, 114.0)],
		"topiary_pos": Vector3(0.5, 0.0, 112.0),
		"topiary_radius": 3.5,
	},
	"new_library_crown": {
		"label": "东区图书馆新馆",
		"bounds": Rect2(-58.5, 150.9, 122.7, 34.7),     # Z[+150.9..+185.6], 6F
		"height": 24.0,
		"west_tower_x": Vector2(-24.0, -15.0),
		"east_tower_x": Vector2(16.0, 25.0),
	},
	"h2o_auditorium": {
		"label": "水上报告厅",
		"subtitle": "H2O Auditorium",
		"bounds": Rect2(88.2, 7.3, 32.6, 29.0),         # X[+88.2..+120.8], Z[+7.3..+36.3]
		"main_box": Rect2(88.2, 12.2, 18.3, 18.8),      # H=11.5, cantilever Y=4.0..11.5
		"main_height": 11.5,
		"lobby_box": Rect2(106.2, 7.3, 14.6, 29.0),     # H=9.5
		"lobby_height": 9.5,
		"pond_rect": Rect2(81.5, 4.0, 42.0, 36.0),
		"pond_y": -0.6,
		"bridge_z": [14.8, 32.0],
	},
	"guo_moruo_plaza": {
		"label": "郭沫若广场",
		"bounds": Rect2(-68.5, -7.9, 141.0, 98.6),      # X[-68.5..+72.5], Z[-7.9..+90.7]
		"reflecting_basin": Rect2(-2.1, 10.9, 4.4, 18.7),
		"planter_north": Rect2(-2.6, 38.7, 4.8, 19.3),
		"planter_south": Rect2(-5.8, 64.6, 12.6, 7.0),
		"flagpole_center": Vector3(0.4, 0.0, 83.0),
		"flagpole_radius": 8.5,
		"flagpole_heights": [17.0, 15.5, 15.5],
	},
	"ustc_1958_cafe": {
		"label": "USTC 1958",
		"bounds": Rect2(-54.2, -1.9, 19.5, 10.5),       # X[-54.2..-34.7], Z[-1.9..+8.6]
		"height": 4.5,
	},
	"motto_stele": {
		"label": "勤奋学习 红专并进",
		"pos": Vector3(51.9, 0.0, 11.0),
		"size": Vector3(3.0, 1.5, 0.32),
	},
	"scientist_busts": [
		{"name": "华罗庚像", "pos": Vector3(-49.9, 0.0, 35.8)},
		{"name": "郭永怀像", "pos": Vector3(-49.2, 0.0, 67.0)},
		{"name": "钱临照像", "pos": Vector3(53.7, 0.0, 61.2)},
	],
	"vistas": {
		"cherry_avenue_x": 0.0,
		"cherry_avenue_z": Vector2(-223.0, -93.0),
		"glasses_lake": Rect2(-62.0, -172.0, 46.0, 61.0),
		"old_north_gate": Vector3(-1.1, 0.0, -241.3),
		"west_main_gate": Vector3(-205.6, 0.0, 29.6),
		"scgy_building": Rect2(88.5, 49.9, 16.3, 49.0),
		"second_teaching": Rect2(104.6, 52.6, 74.0, 55.6),
	},
}

# Tactical Spawn & Domination Coordinates (all verified on clear ground)
const SPAWN_POINTS_DEFENDERS: Array[Vector3] = [
	Vector3(0.0, 0.2, -32.0),     # 一教中庭前广场 (Hero default player start facing South toward Guo Moruo Statue!)
	Vector3(-24.0, 0.2, -36.0),   # 一教西侧前庭
	Vector3(24.0, 0.2, -36.0),    # 一教东侧前庭
	Vector3(-34.0, 0.2, -16.0),   # 勤奋路西段
	Vector3(34.0, 0.2, -16.0),    # 勤奋路东段
	Vector3(-18.0, 0.2, -46.0),   # 一教南门西
	Vector3(18.0, 0.2, -46.0),    # 一教南门东
	Vector3(0.0, 0.2, -18.0),     # 勤奋路中轴
]

const SPAWN_POINTS_RAIDERS: Array[Vector3] = [
	Vector3(0.0, 0.2, 104.0),     # 老图书馆北门广场
	Vector3(-28.0, 0.2, 102.0),   # 红专路西段
	Vector3(30.0, 0.2, 102.0),    # 红专路东段
	Vector3(64.0, 0.2, 24.0),     # 天使路西侧 (望向水上报告厅)
	Vector3(76.0, 0.2, 48.0),     # 天使路南段
	Vector3(-42.0, 0.2, 78.0),    # 郭沫若广场西南草坪步道
	Vector3(44.0, 0.2, 78.0),     # 郭沫若广场东南步道
	Vector3(66.0, 0.2, -4.0),     # 天使路北口
]

const DOMINATION_POINTS: Array[Dictionary] = [
	{"id": "A", "name": "一教前庭", "pos": Vector3(0.0, 0.0, -40.0), "radius": 8.0},
	{"id": "B", "name": "郭沫若广场", "pos": Vector3(0.0, 0.0, 34.0), "radius": 9.5},
	{"id": "C", "name": "天使路 / 水上报告厅", "pos": Vector3(75.3, 0.0, 22.0), "radius": 8.5},
]

# ---------------------------------------------------------------------------
# Match Settings & Difficulty Profiles
# ---------------------------------------------------------------------------
const TEAM_DEFENDERS: int = 0
const TEAM_RAIDERS: int = 1

const TEAM_NAMES: Dictionary = {
	0: "科大守卫 (USTC)",
	1: "突袭小队 (Raiders)",
}

const TEAM_COLORS: Dictionary = {
	0: Color(0.18, 0.56, 0.96, 1.0),
	1: Color(0.92, 0.30, 0.24, 1.0),
}

const DIFFICULTY_PROFILES: Dictionary = {
	"easy": {
		"label": "轻松",
		"aim_spread": 0.085,
		"reaction_time": 0.55,
		"fire_burst_interval": 1.15,
		"damage_mult": 0.65,
		"move_speed": 4.6,
	},
	"normal": {
		"label": "标准",
		"aim_spread": 0.048,
		"reaction_time": 0.32,
		"fire_burst_interval": 0.72,
		"damage_mult": 0.90,
		"move_speed": 5.4,
	},
	"hard": {
		"label": "硬核",
		"aim_spread": 0.025,
		"reaction_time": 0.16,
		"fire_burst_interval": 0.45,
		"damage_mult": 1.15,
		"move_speed": 6.2,
	},
}

const DEFAULT_MATCH_SETTINGS: Dictionary = {
	"mode": "tdm",           # "tdm" | "ffa" | "domination" | "sandbox"
	"bot_count": 8,          # total bots (0..16)
	"difficulty": "normal",  # "easy" | "normal" | "hard"
	"target_score": 25,
	"match_duration": 480.0,
	"mouse_sensitivity": MOUSE_SENSITIVITY_DEFAULT,
}

var match_settings: Dictionary = DEFAULT_MATCH_SETTINGS.duplicate(true)
var default_skill_loadout: Dictionary = DEFAULT_SKILL_LOADOUT.duplicate(true)
var active_skill_loadout: Dictionary = DEFAULT_SKILL_LOADOUT.duplicate(true)


func _ready() -> void:
	reload_tuning_from_pack()


func _get(property: StringName) -> Variant:
	match property:
		&"WEAPONS":
			return WEAPONS
		&"BOMB_SKILL":
			return BOMB_SKILL
		&"BARRIER_SKILL":
			return BARRIER_SKILL
		&"ADS_SENSITIVITY_MULT":
			return ADS_SENSITIVITY_MULT
	return null


## Hot-reloads tunable weapon/skill/zoom values from res://data/gameplay_tuning.json.
## Called on boot AND right after BootLoader mounts a delta patch_*.pck so balance
## changes NEVER require editing [autoload] scripts or re-downloading the full .exe!
func reload_tuning_from_pack() -> void:
	if not FileAccess.file_exists(TUNING_JSON_PATH):
		return
	var raw := FileAccess.get_file_as_string(TUNING_JSON_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var data := parsed as Dictionary
	if data.has("ads_sensitivity_mult"):
		ADS_SENSITIVITY_MULT = clampf(float(data["ads_sensitivity_mult"]), 0.15, 1.0)
	var w_raw: Variant = data.get("weapons", {})
	if w_raw is Dictionary:
		for wid in (w_raw as Dictionary).keys():
			if WEAPONS.has(wid) and (w_raw as Dictionary)[wid] is Dictionary:
				var dst: Dictionary = WEAPONS[wid]
				var src: Dictionary = (w_raw as Dictionary)[wid]
				for k in src.keys():
					dst[k] = src[k]
	var b_raw: Variant = data.get("bomb_skill", {})
	if b_raw is Dictionary:
		for k in (b_raw as Dictionary).keys():
			BOMB_SKILL[k] = (b_raw as Dictionary)[k]
	var w2_raw: Variant = data.get("barrier_skill", {})
	if w2_raw is Dictionary:
		for k in (w2_raw as Dictionary).keys():
			BARRIER_SKILL[k] = (w2_raw as Dictionary)[k]


func reset_match_settings() -> void:
	match_settings = DEFAULT_MATCH_SETTINGS.duplicate(true)


func get_skill_catalog_entry(skill_id: String) -> Dictionary:
	return SKILL_LOADOUT_CATALOG.get(skill_id, SKILL_LOADOUT_CATALOG["extensible_slot"])


func get_active_skill_slots() -> Array[Dictionary]:
	var slots: Array[Dictionary] = []
	for slot_key in SKILL_LOADOUT_SLOT_ORDER:
		var skill_id: String = str(active_skill_loadout.get(slot_key, DEFAULT_SKILL_LOADOUT.get(slot_key, "extensible_slot")))
		var entry: Dictionary = get_skill_catalog_entry(skill_id).duplicate(true)
		entry["slot_key"] = slot_key
		slots.append(entry)
	return slots


func get_difficulty_profile(diff_key: String = "") -> Dictionary:
	var key: String = diff_key if diff_key != "" else str(match_settings.get("difficulty", "normal"))
	return DIFFICULTY_PROFILES.get(key, DIFFICULTY_PROFILES["normal"])


func get_weapon_config(weapon_id: String) -> Dictionary:
	var key := "sniper" if weapon_id == "shotgun" else weapon_id
	return WEAPONS.get(key, WEAPONS["rifle"])
