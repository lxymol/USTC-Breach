extends Node3D
## Phase 1 Minimal Boot Scene for USTC Campus Combat
## Phase 2 parallel workers will mount CampusWorld, DestructionManager, Player, BotManager, VFXManager, and HUD here.

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun: DirectionalLight3D = $SunLight


func _ready() -> void:
	if world_env != null:
		world_env.environment = AssetLibrary.create_campus_environment()
	if sun != null:
		sun.light_energy = 1.65
		sun.light_color = Color(1.0, 0.96, 0.89)
		sun.shadow_enabled = true
	print("[USTC Campus Combat] Phase 1 Boot Ready | Engine: Godot %s | Origin: Guo Moruo Plaza (0,0,0)" % Engine.get_version_info().get("string", "4.8"))
