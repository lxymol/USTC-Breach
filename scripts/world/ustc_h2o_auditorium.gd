class_name USTCH2OAuditorium
extends Node3D
## Hero #3: USTC East Campus Water Auditorium (水上报告厅 / H2O Auditorium, 203#)
## Exact Coordinates: X[+88.2..+120.8], Z[+7.3..+36.3], sitting over dark-teal reflecting pond X[+81.5..+123.5], Z[+4.0..+40.0].
## Iconic 2018 Renovated Modern Landmark:
##   - West Main Auditorium Box (X[+88.2..+106.5], Z[+12.2..+31.0], H=11.5m): bold cantilevered upper volume (Y=4.0..11.5m)
##     clad in warm horizontal rust-brown terracotta/wood slats hovering over smooth light-grey concrete colonnade piers!
##   - East Recessed Lobby (X[+106.2..+120.8], Z[+7.3..+36.3], H=9.5m): smooth grey concrete, full-height black-mullion
##     shatterable glass curtain wall, 10 granite steps, bilingual signage "水上报告厅 / H2O Auditorium"!
##   - Animated Forward+ reflective teal water shader + wide stone entry bridges from 天使路 (Z=+14.8 & Z=+32.0)
##     with authentic horizontal 5-bar stainless-steel railings (H=1.05m)!
##   - Enterable foyer, tiered auditorium seating & stage, fine-grained destructible exterior/interior bays, interior stairs to roof!

const BUILDING_ID: String = "h2o_auditorium"
const DECK_Y: float = 0.25
const LOBBY_Y: float = 1.25
const CANTILEVER_Y: float = 4.0
const LOBBY_ROOF_Y: float = 9.5
const MAIN_ROOF_Y: float = 11.5
const POND_WATER_Y: float = -0.55
const POND_FLOOR_Y: float = -1.15

const GameConfigScript = preload("res://scripts/core/game_config.gd")
const DestructionSystemScript = preload("res://scripts/world/destruction_system.gd")
const TreeManagerScript = preload("res://scripts/world/tree_manager.gd")

var _destruction: DestructionSystemScript
var _static_root: Node3D
var _decor_root: Node3D
var _al: Node = null
var _queued_louver_batches: Dictionary = {}


func build(destruction: DestructionSystemScript) -> void:
	name = "USTCH2OAuditorium"
	_destruction = destruction
	_al = get_node_or_null("/root/AssetLibrary")

	_static_root = Node3D.new()
	_static_root.name = "StaticStructure"
	add_child(_static_root)

	_decor_root = Node3D.new()
	_decor_root.name = "DetailsAndWater"
	add_child(_decor_root)

	_build_reflecting_pond_and_bridges()
	_build_h2o_summer_pond_gardens()
	_build_west_cantilevered_auditorium()
	_build_east_lobby_and_curtain_wall()
	_build_auditorium_interior_and_roof_stairs()
	_flush_batched_h2o_props()


# ---------------------------------------------------------------------------
# Dark-Teal Reflecting Pond (Animated Water Shader) + Stone Entry Bridges (5-Bar Railings)
# ---------------------------------------------------------------------------
func _build_reflecting_pond_and_bridges() -> void:
	# Solid pond basin safety floor (keep_static=true so players knocked into water never fall into infinite void!)
	_add_static_box(Vector3(102.5, POND_FLOOR_Y - 0.15, 22.0), Vector3(42.5, 0.30, 36.5), "concrete_dark", true, true)

	# Perimeter dark granite pond retaining curbs + weathered waterline stain band
	_add_static_box(Vector3(81.5, -0.45, 22.0), Vector3(0.6, 1.35, 36.4), "concrete_dark", true)
	_add_static_box(Vector3(123.5, -0.45, 22.0), Vector3(0.6, 1.35, 36.4), "concrete_dark", true)
	_add_static_box(Vector3(102.5, -0.45, 4.0), Vector3(42.6, 1.35, 0.6), "concrete_dark", true)
	_add_static_box(Vector3(102.5, -0.45, 40.0), Vector3(42.6, 1.35, 0.6), "concrete_dark", true)

	var stain_mat := StandardMaterial3D.new()
	stain_mat.albedo_color = Color(0.11, 0.16, 0.14, 1.0)
	stain_mat.roughness = 0.48
	for st_spec in [
		{"pos": Vector3(81.82, POND_WATER_Y + 0.04, 22.0), "size": Vector3(0.06, 0.24, 35.8)},
		{"pos": Vector3(123.18, POND_WATER_Y + 0.04, 22.0), "size": Vector3(0.06, 0.24, 35.8)},
		{"pos": Vector3(102.5, POND_WATER_Y + 0.04, 4.32), "size": Vector3(41.8, 0.24, 0.06)},
		{"pos": Vector3(102.5, POND_WATER_Y + 0.04, 39.68), "size": Vector3(41.8, 0.24, 0.06)},
	]:
		var smi := MeshInstance3D.new()
		var sbm := BoxMesh.new()
		sbm.size = st_spec["size"] as Vector3
		smi.mesh = sbm
		smi.material_override = stain_mat
		smi.position = st_spec["pos"] as Vector3
		_decor_root.add_child(smi)

	# Gentle underwater escape step shelf along West pond curb so players in water can jump/walk back up easily
	_add_stair_ramp(Vector3(83.2, POND_FLOOR_Y, 22.0), Vector3(81.5, 0.15, 22.0), 8.0)

	# Animated Reflective Teal Water Surface Shader
	var water_mi := MeshInstance3D.new()
	water_mi.name = "H2OReflectingPond"
	var wp := PlaneMesh.new()
	wp.size = Vector2(41.8, 35.8)
	wp.subdivide_width = 24
	wp.subdivide_depth = 24
	water_mi.mesh = wp
	water_mi.material_override = create_animated_water_material(Color(0.06, 0.22, 0.26, 0.88), Color(0.16, 0.38, 0.42, 0.92))
	water_mi.position = Vector3(102.5, POND_WATER_Y, 22.0)
	water_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_decor_root.add_child(water_mi)

	# Wide Fine-Destructible Stone Entry Bridges connecting 天使路 (X=+79.0) across the pond to Auditorium Deck (X=+89.5)!
	for bz in [9.8, 32.0]:
		var br_pid: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(84.2, DECK_Y - 0.16, bz), 11.0, 4.6, 0.32, "granite_plaza", 0.85)
		if br_pid >= 0:
			_destruction.set_panel_block_hp(br_pid, 64.0)
		# Destructible bridge piers dipping into the pond
		_add_static_box(Vector3(84.0, -0.55, bz - 1.8), Vector3(0.55, 1.4, 0.55), "concrete", true)
		_add_static_box(Vector3(84.0, -0.55, bz + 1.8), Vector3(0.55, 1.4, 0.55), "concrete", true)
		# Gentle transition ramp from 天使路 sidewalk onto bridge deck (destructible!)
		_add_stair_ramp(Vector3(77.8, 0.0, bz), Vector3(79.0, DECK_Y, bz), 4.6)
		# Iconic 5-Bar Stainless-Steel Railings (H=1.05m) — 100% LAUNCHABLE!
		_add_five_bar_railing(Vector3(79.0, DECK_Y, bz - 2.2), Vector3(88.6, DECK_Y, bz - 2.2))
		_add_five_bar_railing(Vector3(79.0, DECK_Y, bz + 2.2), Vector3(88.6, DECK_Y, bz + 2.2))

	# West, North & South Waterside Promenade Terrace Deck (Z[+7.5..+34.5]) — Fine-Destructible Granite Slab!
	var deck_pid: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(97.5, DECK_Y - 0.16, 21.0), 19.5, 27.0, 0.32, "granite_plaza", 0.90)
	if deck_pid >= 0:
		_destruction.set_panel_block_hp(deck_pid, 68.0)
	# Waterside railings along open deck edges between bridges (100% LAUNCHABLE!)
	_add_five_bar_railing(Vector3(87.9, DECK_Y, 12.2), Vector3(87.9, DECK_Y, 29.6))
	_add_five_bar_railing(Vector3(87.9, DECK_Y, 7.6), Vector3(106.5, DECK_Y, 7.6))
	_add_five_bar_railing(Vector3(87.9, DECK_Y, 34.4), Vector3(106.5, DECK_Y, 34.4))


## Photorealistic July summer lotus pads (荷叶), delicate pink-white lotus blossoms (荷花) on H2O pond
## & manicured boxwood globe accents framing both stone entry bridges (ZERO impact on destructible panels/wings!)
func _build_h2o_summer_pond_gardens() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 19580715
	var pad_xforms: Array[Transform3D] = []
	var bloom_xforms: Array[Transform3D] = []
	var clusters: Array[Vector2] = [
		Vector2(84.8, 17.5), Vector2(85.2, 24.5), Vector2(84.2, 37.2),
		Vector2(84.6, 5.8), Vector2(94.0, 5.6), Vector2(101.5, 5.8),
		Vector2(94.5, 37.4), Vector2(102.0, 37.2),
	]
	for cl in clusters:
		for _i in range(4):
			var ang: float = rng.randf_range(0.0, TAU)
			var rad: float = rng.randf_range(0.35, 1.85)
			var px: float = clampf(cl.x + cos(ang) * rad, 82.4, 105.5)
			var pz: float = clampf(cl.y + sin(ang) * rad, 4.8, 39.2)
			var sc: float = rng.randf_range(0.32, 0.52)
			pad_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(sc, 1.0, sc)), Vector3(px, POND_WATER_Y + 0.025, pz)))
			if rng.randf() < 0.42:
				var bs: float = rng.randf_range(0.18, 0.28)
				bloom_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(bs, bs * 1.08, bs)), Vector3(px, POND_WATER_Y + 0.055, pz)))

	if not pad_xforms.is_empty():
		var pad_mesh: ArrayMesh = TreeManagerScript.create_summer_lotus_pad_mesh()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = pad_mesh
		mm.instance_count = pad_xforms.size()
		for i in range(pad_xforms.size()):
			mm.set_instance_transform(i, pad_xforms[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "H2OPondSummerLotusPads"
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.visibility_range_end = 0.0
		mmi.ignore_occlusion_culling = true
		_decor_root.add_child(mmi)

	if not bloom_xforms.is_empty():
		var bl_mesh: ArrayMesh = TreeManagerScript.create_summer_lotus_bloom_mesh()
		var mm2 := MultiMesh.new()
		mm2.transform_format = MultiMesh.TRANSFORM_3D
		mm2.mesh = bl_mesh
		mm2.instance_count = bloom_xforms.size()
		for i in range(bloom_xforms.size()):
			mm2.set_instance_transform(i, bloom_xforms[i])
		var mmi2 := MultiMeshInstance3D.new()
		mmi2.name = "H2OPondSummerLotusBlooms"
		mmi2.multimesh = mm2
		mmi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi2.visibility_range_end = 0.0
		mmi2.ignore_occlusion_culling = true
		_decor_root.add_child(mmi2)

	# Manicured boxwood globe accents framing both stone bridge entrances off 天使路!
	if _al != null and _al.has_method("get_summer_shrub_mesh"):
		var bx_mesh: Mesh = _al.call("get_summer_shrub_mesh", "boxwood_sphere") as Mesh
		if bx_mesh != null:
			var pts: Array[Vector3] = [
				Vector3(78.6, 0.0, 6.8), Vector3(78.6, 0.0, 12.8),
				Vector3(78.6, 0.0, 29.0), Vector3(78.6, 0.0, 35.0),
			]
			var mm3 := MultiMesh.new()
			mm3.transform_format = MultiMesh.TRANSFORM_3D
			mm3.mesh = bx_mesh
			mm3.instance_count = pts.size()
			var bradii := PackedFloat32Array()
			var bheights := PackedFloat32Array()
			for i in range(pts.size()):
				mm3.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3(0.84, 0.82, 0.84)), pts[i]))
				bradii.append(0.50)
				bheights.append(0.84)
			var mmi3 := MultiMeshInstance3D.new()
			mmi3.name = "H2OBridgeBoxwoodGlobes"
			mmi3.multimesh = mm3
			mmi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			mmi3.visibility_range_end = 0.0
			mmi3.ignore_occlusion_culling = true
			_decor_root.add_child(mmi3)
			_destruction.register_batched_foliage_group("H2OBridgeBoxwoodGlobes", mmi3, pts, bradii, bheights, "")


func _add_five_bar_railing(p_start: Vector3, p_end: Vector3) -> void:
	var diff := p_end - p_start
	var length: float = diff.length()
	if length < 0.2:
		return
	var mid := (p_start + p_end) * 0.5
	var yaw: float = atan2(diff.x, diff.z)
	var steel: StandardMaterial3D = _al.call("get_material", "steel_silver")

	var rail_parts: Array = []
	# 5 Horizontal stainless-steel bars (H = 0.25, 0.45, 0.65, 0.85, 1.05m)
	for b_idx in range(5):
		var bar_y: float = 0.24 + float(b_idx) * 0.20
		rail_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, bar_y, 0.0)), "size": Vector3(0.035 if b_idx < 4 else 0.06, 0.035 if b_idx < 4 else 0.055, length)})

	# Vertical stanchion posts + welded flange baseplates every ~2.2m & top corner miter endcaps
	var posts: int = maxi(2, int(ceil(length / 2.2)) + 1)
	for i in range(posts):
		var frac: float = float(i) / float(posts - 1)
		var lz: float = (frac - 0.5) * length
		rail_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.525, lz)), "size": Vector3(0.055, 1.05, 0.055)})
		rail_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.011, lz)), "size": Vector3(0.13, 0.022, 0.13)})
		if i == 0 or i == posts - 1:
			rail_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 1.045, lz)), "size": Vector3(0.075, 0.07, 0.075)})

	var rail_mi := MeshInstance3D.new()
	rail_mi.name = "H2OFiveBarRailing"
	rail_mi.mesh = DestructionSystemScript.build_merged_box_array_mesh({"steel_silver": rail_parts}, _al)
	rail_mi.position = mid
	rail_mi.rotation.y = yaw
	_decor_root.add_child(rail_mi)

	var rail_body := _create_prop_body(mid + Vector3(0.0, 0.54, 0.0), Vector3(0.14, 1.08, length), yaw)
	_destruction.register_launchable_prop(BUILDING_ID, rail_body, rail_mi, 28.0, "steel_silver", Vector3(0.18, 1.08, minf(length, 5.5)), 26.0, Vector3(0.0, 0.54, 0.0), "metal")
	var _unused_steel := steel


static func create_animated_water_material(deep_col: Color, shallow_col: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode blend_mix, cull_disabled, specular_schlick_ggx;

uniform vec4 deep_color : source_color = vec4(0.06, 0.22, 0.26, 0.88);
uniform vec4 shallow_color : source_color = vec4(0.16, 0.38, 0.42, 0.92);

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float t = TIME;

	// Dual-direction primary swells + crisp capillary cross-ripples in world space (m)
	float p1 = wp.x * 1.15 + wp.y * 0.78 + t * 1.35;
	float p2 = wp.x * -0.88 + wp.y * 1.24 - t * 1.05;
	float p3 = wp.x * 3.10 - wp.y * 2.45 + t * 2.25;
	float p4 = wp.x * -2.65 - wp.y * 3.35 - t * 1.85;

	// Analytical partial derivatives (dh/dx, dh/dz) — zero TANGENT/BINORMAL/NORMAL_MAP dependency!
	float c1 = cos(p1) * 0.032;
	float c2 = cos(p2) * 0.026;
	float c3 = cos(p3) * 0.013;
	float c4 = cos(p4) * 0.011;

	float dhdx = c1 * 1.15 + c2 * -0.88 + c3 * 3.10 + c4 * -2.65;
	float dhdz = c1 * 0.78 + c2 * 1.24 + c3 * -2.45 + c4 * -3.35;

	vec3 world_n = normalize(vec3(-dhdx, 1.0, -dhdz));
	NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);

	float wave_h = sin(p1) * 0.032 + sin(p2) * 0.026 + sin(p3) * 0.013 + sin(p4) * 0.011;
	float slope_mag = clamp(length(vec2(dhdx, dhdz)) * 3.2, 0.0, 1.0);
	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);

	// Schlick Fresnel sky reflection (F0 = 0.02 for water)
	float fresnel = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Depth-tinted emerald/teal absorption + warm golden-afternoon sun crest shimmer
	float depth_mix = clamp(0.32 + wave_h * 2.6 + fresnel * 0.45, 0.0, 1.0);
	vec3 water_tint = mix(deep_color.rgb, shallow_color.rgb, depth_mix);
	vec3 sky_refl = vec3(0.44, 0.65, 0.86);
	vec3 sun_dir = normalize(vec3(-0.55, 0.62, -0.56));
	float crest_glint = pow(clamp(dot(world_n, sun_dir), 0.0, 1.0), 10.0) * 0.16;

	vec3 final_col = mix(water_tint, sky_refl, clamp(fresnel * 0.78, 0.0, 0.82));
	final_col += vec3(1.0, 0.90, 0.72) * crest_glint;
	ALBEDO = clamp(final_col, vec3(0.0), vec3(0.95));

	float shimmer_edge = smoothstep(0.02, 0.24, slope_mag) * 0.06;
	ALPHA = clamp(mix(deep_color.a, 0.96, fresnel * 0.55 + shimmer_edge), 0.80, 0.96);
	ROUGHNESS = clamp(0.055 + slope_mag * 0.045, 0.045, 0.11);
	SPECULAR = 0.65;
	METALLIC = 0.10;
}
"""
	var smat := ShaderMaterial.new()
	smat.shader = sh
	smat.set_shader_parameter("deep_color", deep_col)
	smat.set_shader_parameter("shallow_color", shallow_col)
	return smat


# ---------------------------------------------------------------------------
# West Main Auditorium Box (X[+88.2..+106.5], Z[+12.2..+31.0], H=11.5m)
# Cantilevered Rust-Brown Terracotta/Wood Slats (Y=4.0..11.5m) Over Concrete Colonnade Piers!
# ---------------------------------------------------------------------------
func _build_west_cantilevered_auditorium() -> void:
	# Register collapsible cantilevered auditorium volume (outward normal West toward water pond & plaza!)
	_destruction.register_structural_wing("h2o_cantilever", BUILDING_ID, Vector3(97.35, 7.6, 21.6), Vector3(18.6, 11.5, 19.2), 0.52, Vector3(-1.0, 0.0, 0.0))

	# 8 Heavy Fine-Grained DESTRUCTIBLE Reinforced-Concrete Colonnade Piers supporting the cantilevered auditorium!
	# Severing >=55% of these 8 piers topples the auditorium directionally toward the severed side!
	var pier_coords: Array[Vector2] = [
		Vector2(89.6, 13.4), Vector2(89.6, 19.2), Vector2(89.6, 25.0), Vector2(89.6, 29.8),
		Vector2(95.4, 13.4), Vector2(95.4, 29.8),
		Vector2(101.2, 13.4), Vector2(101.2, 29.8),
	]
	var pier_h: float = CANTILEVER_Y - POND_FLOOR_Y
	for pi in range(pier_coords.size()):
		var p: Vector2 = pier_coords[pi]
		_destruction.register_structural_column("h2o_cantilever", BUILDING_ID, "h2o_pier_%d" % pi, Vector3(p.x, POND_FLOOR_Y, p.y), 0.88, pier_h, 0.88, "concrete", 0, true)

	# Recessed ground-level auditorium enclosure plinth (Y = DECK_Y..DECK_Y+1.0)
	_add_static_box(Vector3(98.5, DECK_Y + 0.5, 21.6), Vector3(14.5, 1.0, 14.0), "concrete", true)
	# Fine-grained DESTRUCTIBLE colonnade soffit floor slab + perimeter fascia beams (ZERO floating static divider!)
	var h2o_soffit: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(97.55, CANTILEVER_Y - 0.22, 21.6), 17.7, 18.1, 0.44, "concrete", 0.78)
	if h2o_soffit >= 0:
		_destruction.set_panel_block_hp(h2o_soffit, 58.0)
		_destruction.register_wing_panel("h2o_cantilever", h2o_soffit, false, 1)
	var fw: int = _destruction.register_wall_box(BUILDING_ID, Vector3(88.2, CANTILEVER_Y - 0.22, 21.6), Vector3(18.8, 0.44, 0.48), "concrete", -PI * 0.5, 0.48, 0.44, false, true)
	var fn: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, CANTILEVER_Y - 0.22, 12.2), Vector3(18.4, 0.44, 0.48), "concrete", 0.0, 0.48, 0.44, false, true)
	var fs: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, CANTILEVER_Y - 0.22, 31.0), Vector3(18.4, 0.44, 0.48), "concrete", 0.0, 0.48, 0.44, false, true)
	for fpid in [fw, fn, fs]:
		_destruction.set_panel_block_hp(fpid, 55.0)
		_destruction.register_wing_panel("h2o_cantilever", fpid, false, 1)

	# Recessed warm LED soffit cove light strips along cantilever perimeter underside (wing-bound!)
	var cove_mat := StandardMaterial3D.new()
	cove_mat.albedo_color = Color(1.0, 0.94, 0.80)
	cove_mat.emission_enabled = true
	cove_mat.emission = Color(1.0, 0.88, 0.64)
	cove_mat.emission_energy_multiplier = 1.85
	for cove_spec in [
		{"pos": Vector3(88.65, CANTILEVER_Y - 0.45, 21.6), "size": Vector3(0.14, 0.05, 17.6)},
		{"pos": Vector3(97.35, CANTILEVER_Y - 0.45, 12.65), "size": Vector3(17.2, 0.05, 0.14)},
		{"pos": Vector3(97.35, CANTILEVER_Y - 0.45, 30.55), "size": Vector3(17.2, 0.05, 0.14)},
	]:
		var cmi := MeshInstance3D.new()
		var cbm := BoxMesh.new()
		cbm.size = cove_spec["size"] as Vector3
		cmi.mesh = cbm
		cmi.material_override = cove_mat
		cmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cmi.position = cove_spec["pos"] as Vector3
		_decor_root.add_child(cmi)
		_destruction.register_wing_static_node("h2o_cantilever", cmi, null, 1)

	# Bold Cantilevered Upper Volume (Y = 4.0..11.5m, H = 7.5m):
	# Fine-grained 0.42m x 0.34m destructible warm rust-brown terracotta/wood slat facades!
	var upper_h: float = MAIN_ROOF_Y - CANTILEVER_Y # 7.5m
	var upper_cy: float = CANTILEVER_Y + upper_h * 0.5

	# West Facade facing 天使路 & 郭沫若广场 (X = +88.2, Z[+12.2..+31.0]) — Hero Destructible Slat Wall!
	var west_pid: int = _destruction.register_wall_box(BUILDING_ID, Vector3(88.2, upper_cy, 21.6), Vector3(18.8, upper_h, 0.42), "h2o_slats", -PI * 0.5, 0.46, 0.38)
	# North & South Cantilevered Slat Walls (Z = +12.2 & Z = +31.0)
	var north_pid: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, upper_cy, 12.2), Vector3(18.3, upper_h, 0.42), "h2o_slats", 0.0, 0.46, 0.38)
	var south_pid: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, upper_cy, 31.0), Vector3(18.3, upper_h, 0.42), "h2o_slats", 0.0, 0.46, 0.38)
	_destruction.register_wing_panel("h2o_cantilever", west_pid, false, 1)
	_destruction.register_wing_panel("h2o_cantilever", north_pid, false, 1)
	_destruction.register_wing_panel("h2o_cantilever", south_pid, false, 1)

	# Segmented destructible horizontal rust-brown louver accent ribs bound to each slat wall (zero floating ribs!)
	_add_destructible_louver_ribs(Vector3(87.92, CANTILEVER_Y, 21.6), 18.8, upper_h, -PI * 0.5, west_pid)
	_add_destructible_louver_ribs(Vector3(97.35, CANTILEVER_Y, 11.92), 18.3, upper_h, 0.0, north_pid)
	_add_destructible_louver_ribs(Vector3(97.35, CANTILEVER_Y, 31.28), 18.3, upper_h, 0.0, south_pid)

	# Main Auditorium Flat Roof Slab (Y = 11.5m) — 100% DESTRUCTIBLE floor slab + Parapet!
	var main_roof_pid: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(97.35, MAIN_ROOF_Y - 0.18, 21.6), 18.6, 19.2, 0.36, "concrete", 0.78)
	if main_roof_pid >= 0:
		_destruction.set_panel_block_hp(main_roof_pid, 58.0)
		_destruction.register_wing_panel("h2o_cantilever", main_roof_pid, false, 2)
	var rp1: int = _destruction.register_wall_box(BUILDING_ID, Vector3(88.25, MAIN_ROOF_Y + 0.42, 21.6), Vector3(18.6, 0.85, 0.32), "concrete", -PI * 0.5, 0.48, 0.38)
	var rp2: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, MAIN_ROOF_Y + 0.42, 12.25), Vector3(18.2, 0.85, 0.32), "concrete", 0.0, 0.48, 0.38)
	var rp3: int = _destruction.register_wall_box(BUILDING_ID, Vector3(97.35, MAIN_ROOF_Y + 0.42, 30.95), Vector3(18.2, 0.85, 0.32), "concrete", 0.0, 0.48, 0.38)
	_destruction.register_wing_panel("h2o_cantilever", rp1, false, 2)
	_destruction.register_wing_panel("h2o_cantilever", rp2, false, 2)
	_destruction.register_wing_panel("h2o_cantilever", rp3, false, 2)


# ---------------------------------------------------------------------------
# East Recessed Entrance Lobby (X[+106.2..+120.8], Z[+7.3..+36.3], H=9.5m)
# Smooth Grey Concrete + 10 Granite Steps + Full-Height Black-Mullion Glass Curtain Wall!
# ---------------------------------------------------------------------------
func _build_east_lobby_and_curtain_wall() -> void:
	# Lobby floor plinth (Y = -1.15..1.25m) — fine ground-supported terrazzo tile slab (0.95m)!
	_destruction.register_floor_slab(BUILDING_ID, Vector3(113.5, (LOBBY_Y + POND_FLOOR_Y) * 0.5, 21.8), 14.6, 29.0, LOBBY_Y - POND_FLOOR_Y, "terrazzo", 0.95, true)

	# Symmetrical Wide Flights of 10 Fine-Subdivided Grey Granite Steps ascending to Lobby Deck (Y=1.25)!
	for entry_z in [9.8, 32.0]:
		var step_w: float = 3.8 if entry_z < 20.0 else 4.4
		_destruction.register_destructible_stair_flight(
			BUILDING_ID,
			Vector3(103.2, DECK_Y, entry_z),
			Vector3(106.5, LOBBY_Y, entry_z),
			step_w,
			10,
			"granite_plaza",
			_decor_root,
			_static_root,
			false,
			true,
			2,
			1.45,
			0.0,
			false
		)

	var lobby_h: float = LOBBY_ROOF_Y - LOBBY_Y # 8.25m
	var lobby_cy: float = LOBBY_Y + lobby_h * 0.5

	# Smooth grey concrete East, North, South Lobby enclosure walls (ALL fine-grained destructible!)
	_destruction.register_wall_box(BUILDING_ID, Vector3(113.5, lobby_cy, 7.3), Vector3(14.6, lobby_h, 0.38), "concrete", 0.0, 0.48, 0.40)
	_destruction.register_wall_box(BUILDING_ID, Vector3(113.5, lobby_cy, 36.3), Vector3(14.6, lobby_h, 0.38), "concrete", 0.0, 0.48, 0.40)
	_destruction.register_wall_box(BUILDING_ID, Vector3(120.8, lobby_cy, 21.8), Vector3(29.0, lobby_h, 0.42), "concrete", PI * 0.5, 0.58, 0.48)

	# Upper Black-Mullion Glass Curtain Transom along West Lobby Face (starts at Y = LOBBY_Y + 3.2m = 4.45m,
	# leaving wide 3.2m-tall unobstructed entrance portals over BOTH Z=+9.8 North steps and Z=+32.0 South steps!)
	var curtain_spots: Array[Dictionary] = [
		{"z": 9.8, "w": 4.6},
		{"z": 33.8, "w": 4.8},
	]
	for cs in curtain_spots:
		var cw: float = float(cs["w"])
		var cz: float = float(cs["z"])
		var glass_h: float = 4.6
		var glass_cy: float = LOBBY_Y + 3.2 + glass_h * 0.5 # Y = 6.75m (base at Y = 4.45m, 3.2m clear doorway!)
		var g_pid: int = _destruction.register_wall_box(BUILDING_ID, Vector3(106.2, glass_cy, cz), Vector3(cw, glass_h, 0.10), "glass_window", -PI * 0.5, 0.62, 0.55)
		# Crisp destructible black aluminum transom mullions (only above Y = 4.45m so doorways stay 100% clear!)
		var m_parts: Array = []
		for mz in [-cw * 0.48, 0.0, cw * 0.48]:
			m_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, mz)), "size": Vector3(0.14, glass_h, 0.14)})
		for my in [-glass_h * 0.5, 0.0, glass_h * 0.5]:
			m_parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, my, 0.0)), "size": Vector3(0.14, 0.12, cw)})
		var m_mi := MeshInstance3D.new()
		m_mi.mesh = DestructionSystemScript.build_merged_box_array_mesh({"mullion_black": m_parts}, _al)
		m_mi.position = Vector3(106.18, glass_cy, cz)
		_decor_root.add_child(m_mi)
		var m_body := StaticBody3D.new()
		m_body.collision_mask = 0
		m_body.position = Vector3(106.18, glass_cy, cz)
		var m_cs := CollisionShape3D.new()
		var m_sh := BoxShape3D.new()
		m_sh.size = Vector3(0.14, 0.16, cw)
		m_cs.shape = m_sh
		m_body.add_child(m_cs)
		_static_root.add_child(m_body)
		_destruction.register_destructible_prop(BUILDING_ID, m_body, m_mi, 38.0, "mullion_black", Vector3(0.25, 1.4, cw * 0.5), 34.0, g_pid, Rect2(0.0, 0.0, cw, glass_h))

	# Lobby Flat Roof Slab (Y = 9.5m) — 100% DESTRUCTIBLE with open stairwell cutout at X[+114..+119.5], Z[+9..+21.7]!
	var lroof1: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(110.1, LOBBY_ROOF_Y - 0.16, 21.8), 7.8, 29.0, 0.32, "concrete", 0.78)
	var lroof2: int = _destruction.register_floor_slab(BUILDING_ID, Vector3(117.3, LOBBY_ROOF_Y - 0.16, 29.0), 7.0, 14.6, 0.32, "concrete", 0.78)
	if lroof1 >= 0:
		_destruction.set_panel_block_hp(lroof1, 58.0)
	if lroof2 >= 0:
		_destruction.set_panel_block_hp(lroof2, 58.0)
	# Destructible Lobby roof parapets
	_destruction.register_wall_box(BUILDING_ID, Vector3(120.65, LOBBY_ROOF_Y + 0.45, 21.8), Vector3(29.0, 0.90, 0.30), "concrete", PI * 0.5, 0.56, 0.42)
	_destruction.register_wall_box(BUILDING_ID, Vector3(113.5, LOBBY_ROOF_Y + 0.45, 7.45), Vector3(14.6, 0.90, 0.30), "concrete", 0.0, 0.56, 0.42)
	_destruction.register_wall_box(BUILDING_ID, Vector3(113.5, LOBBY_ROOF_Y + 0.45, 36.15), Vector3(14.6, 0.90, 0.30), "concrete", 0.0, 0.56, 0.42)


# ---------------------------------------------------------------------------
# Enterable Tiered Auditorium Hall + Smooth Interior Stairs to Roof (Y=9.5m & 11.5m!)
# ---------------------------------------------------------------------------
func _build_auditorium_interior_and_roof_stairs() -> void:
	# Auditorium interior floor at Y = 1.25m (West stage + East tiered lecture seating!)
	_add_static_box(Vector3(97.35, LOBBY_Y - 0.14, 21.6), Vector3(18.0, 0.28, 18.4), "terrazzo", true)

	# Stage & projection screen on West end (X = +89.5..+93.5)
	_add_static_box(Vector3(91.4, LOBBY_Y + 0.35, 21.6), Vector3(3.8, 0.70, 11.5), "wood", true)
	# Launchable speaker lectern (wing-bound to h2o_cantilever!)
	var lec_pos := Vector3(92.6, LOBBY_Y + 1.22, 21.6)
	var lec_mi := MeshInstance3D.new()
	var lec_bm := BoxMesh.new()
	lec_bm.size = Vector3(0.75, 1.05, 1.2)
	lec_mi.mesh = lec_bm
	lec_mi.material_override = _al.call("get_material", "wood")
	lec_mi.position = lec_pos
	_decor_root.add_child(lec_mi)
	var lec_body := _create_prop_body(lec_pos, Vector3(0.75, 1.05, 1.2), 0.0)
	_destruction.register_launchable_prop(BUILDING_ID, lec_body, lec_mi, 26.0, "wood", Vector3(0.75, 1.05, 1.2), 24.0, Vector3.ZERO, "wood")
	_destruction.register_wing_prop("h2o_cantilever", lec_body, 1, false, 0)
	# Crisp white cinema/lecture screen (bound to h2o_cantilever so it collapses with the auditorium!)
	var screen_mi := _add_decor_box_rotated(Vector3(89.1, LOBBY_Y + 3.8, 21.6), Vector3(0.12, 3.8, 8.8), 0.0, "mullion_white")
	var screen_lbl := Label3D.new()
	screen_lbl.font = _al.call("get_cjk_font")
	screen_lbl.text = "中国科学技术大学 · 水上报告厅\n学术报告会  H2O AUDITORIUM"
	screen_lbl.modulate = Color(0.12, 0.26, 0.52, 1.0)
	screen_lbl.font_size = 56
	screen_lbl.pixel_size = 0.0055
	screen_lbl.position = Vector3(89.22, LOBBY_Y + 3.9, 21.6)
	screen_lbl.rotation.y = PI * 0.5
	_decor_root.add_child(screen_lbl)
	_destruction.register_wing_static_node("h2o_cantilever", screen_mi, null, 1)
	_destruction.register_wing_static_node("h2o_cantilever", screen_lbl, null, 1)

	# 5 Tiered Auditorium Seating Rows ascending from X = +95.5 to X = +103.5!
	var seat_mat := StandardMaterial3D.new()
	seat_mat.albedo_color = Color(0.54, 0.15, 0.16, 1.0) # Classic auditorium crimson velvet
	seat_mat.roughness = 0.78
	for r in range(5):
		var rx: float = 95.8 + float(r) * 1.75
		var tier_h: float = 0.22 + float(r) * 0.28
		_add_static_box(Vector3(rx, LOBBY_Y + tier_h * 0.5, 21.6), Vector3(1.65, tier_h, 13.0), "wood", true)
		# Split physical destructible seating blocks left & right of central aisle (Z = 21.6)
		for side in [-1.0, 1.0]:
			var s_pos := Vector3(rx + 0.2, LOBBY_Y + tier_h + 0.36, 21.6 + side * 3.6)
			var bench := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.55, 0.72, 4.4)
			bench.mesh = bm
			bench.material_override = seat_mat
			bench.position = s_pos
			_decor_root.add_child(bench)
			var bench_body := _create_prop_body(s_pos, Vector3(0.55, 0.72, 4.4), 0.0)
			_destruction.register_destructible_prop(BUILDING_ID, bench_body, bench, 32.0, "wood", Vector3(0.55, 0.72, 2.2), 34.0)
			_destruction.register_wing_prop("h2o_cantilever", bench_body, 1, false, 0)

	# Fine-grained destructible auditorium-to-lobby dividing wall (with 2 wide side entry doors!)
	var div_openings: Array = [Rect2(1.0, 0.0, 2.6, 2.8), Rect2(14.8, 0.0, 2.6, 2.8)]
	_destruction.register_wall_box(BUILDING_ID, Vector3(106.4, LOBBY_Y + 3.6, 21.6), Vector3(18.4, 7.2, 0.28), "plaster_cream", -PI * 0.5, 0.62, 0.50, true, true, div_openings)

	# Smooth Interior Concrete Staircase in Lobby ascending to Lobby Roof (Y=9.5m) -> Main Roof (Y=11.5m) — 100% DESTRUCTIBLE!
	_add_static_box(Vector3(117.2, 5.3, 9.6), Vector3(6.2, 0.24, 3.2), "concrete", true)
	_build_destructible_stair_flight(Vector3(115.5, LOBBY_Y, 21.2), Vector3(115.5, 5.4, 11.2), 2.8, 16)
	_build_destructible_stair_flight(Vector3(118.6, 5.4, 11.2), Vector3(118.6, LOBBY_ROOF_Y, 21.7), 2.8, 16)
	_build_destructible_stair_flight(Vector3(110.2, LOBBY_ROOF_Y, 21.6), Vector3(106.2, MAIN_ROOF_Y, 21.6), 3.4, 8)


func _build_destructible_stair_flight(p_start: Vector3, p_end: Vector3, width: float, steps: int) -> void:
	_destruction.register_destructible_stair_flight(
		BUILDING_ID,
		p_start,
		p_end,
		width,
		steps,
		"concrete",
		_decor_root,
		_static_root,
		false,
		false,
		2,
		1.40,
		0.0,
		false
	)


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
func _add_destructible_louver_ribs(wall_base_center: Vector3, wall_w: float, wall_h: float, yaw_rad: float, support_panel_id: int) -> void:
	var b := Basis(Vector3.UP, yaw_rad)
	var origin := wall_base_center - b * Vector3(wall_w * 0.5, 0.0, 0.0)
	var seg_cols: int = 6
	var seg_w: float = wall_w / float(seg_cols)
	var bands: Array[Array] = [
		[0.5, 1.7, 2.9],       # Lower band (v in [0..3.6])
		[4.1, 5.3, 6.5, 7.4],  # Upper band (v in [3.6..7.5])
	]
	for band_idx in range(2):
		var ys: Array = bands[band_idx]
		var v0: float = 0.0 if band_idx == 0 else 3.6
		var vh: float = 3.6 if band_idx == 0 else (wall_h - 3.6)
		var v_mid: float = v0 + vh * 0.5
		for c in range(seg_cols):
			var u0: float = float(c) * seg_w
			var u_mid: float = u0 + seg_w * 0.5
			var pos := origin + b * Vector3(u_mid, v_mid, 0.0)
			var body := StaticBody3D.new()
			body.collision_mask = 0
			body.position = pos
			body.rotation.y = yaw_rad
			var cs := CollisionShape3D.new()
			var bsh := BoxShape3D.new()
			bsh.size = Vector3(seg_w, 0.25, 0.18)
			cs.shape = bsh
			body.add_child(cs)
			_static_root.add_child(body)
			_destruction.register_destructible_prop(
				BUILDING_ID,
				body,
				null,
				38.0,
				"h2o_slats",
				Vector3(seg_w * 0.45, 0.5, 0.22),
				26.0,
				support_panel_id,
				Rect2(u0, v0, seg_w, vh)
			)
			var lkey := "%d_%.3f" % [band_idx, seg_w]
			if not _queued_louver_batches.has(lkey):
				_queued_louver_batches[lkey] = {"seg_w": seg_w, "v_mid": v_mid, "ys": ys, "items": [] as Array[Dictionary]}
			var litems: Array = (_queued_louver_batches[lkey] as Dictionary)["items"]
			litems.append({"body": body, "xform": Transform3D(Basis(Vector3.UP, yaw_rad), pos)})


func _flush_batched_h2o_props() -> void:
	var l_idx: int = 0
	for lkey in _queued_louver_batches.keys():
		var spec: Dictionary = _queued_louver_batches[lkey]
		var seg_w: float = float(spec["seg_w"])
		var v_mid: float = float(spec["v_mid"])
		var ys: Array = spec["ys"]
		var items: Array = spec["items"]
		if items.is_empty():
			continue
		var parts: Array = []
		for ry_off in ys:
			parts.append({"xform": Transform3D(Basis.IDENTITY, Vector3(0.0, float(ry_off) - v_mid, 0.0)), "size": Vector3(seg_w + 0.04, 0.14, 0.16)})
		var mesh: ArrayMesh = DestructionSystemScript.build_merged_box_array_mesh({"h2o_slats": parts}, _al)
		var xforms: Array[Transform3D] = []
		xforms.resize(items.size())
		for i in range(items.size()):
			xforms[i] = items[i]["xform"] as Transform3D
		var mmi: MultiMeshInstance3D = DestructionSystemScript.create_batched_prop_mmi("H2OLouverRibs_%d" % l_idx, mesh, xforms, _decor_root, true, 2.5)
		if mmi != null:
			for i in range(items.size()):
				_destruction.bind_prop_multimesh(items[i]["body"] as StaticBody3D, mmi, i, xforms[i])
		l_idx += 1
	_queued_louver_batches.clear()


func _add_child_box(parent: Node3D, local_pos: Vector3, size: Vector3, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = local_pos
	parent.add_child(mi)
	return mi


func _create_prop_body(center: Vector3, size: Vector3, yaw_rad: float) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.collision_mask = 0
	sb.position = center
	sb.rotation.y = yaw_rad
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = size
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	return sb


func _add_wing_box(wing_id: String, floor_idx: int, center: Vector3, size: Vector3, mat_key: String, with_collider: bool) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	var sb: StaticBody3D = null
	if with_collider:
		sb = StaticBody3D.new()
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = center
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)

	if wing_id != "":
		_destruction.register_wing_static_node(wing_id, mi, sb, floor_idx)


func _add_static_box(center: Vector3, size: Vector3, mat_key: String, with_collider: bool, keep_static: bool = false) -> Node3D:
	if not keep_static and with_collider and _destruction != null and _destruction.has_method("register_destructible_box_auto"):
		var auto_pid: int = int(_destruction.call("register_destructible_box_auto", BUILDING_ID, center, size, 0.0, mat_key, 0.88, center.y <= LOBBY_Y + 1.8))
		if auto_pid >= 0:
			return null
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	_static_root.add_child(mi)

	if with_collider:
		var sb := StaticBody3D.new()
		sb.collision_layer = GameConfigScript.LAYER_WORLD
		sb.collision_mask = 0
		sb.position = center
		var cs := CollisionShape3D.new()
		var bsh := BoxShape3D.new()
		bsh.size = size
		cs.shape = bsh
		sb.add_child(cs)
		_static_root.add_child(sb)
		if not keep_static and _destruction != null:
			var hp_est: float = clampf(maxf(size.x, maxf(size.y, size.z)) * 10.0, 56.0, 115.0)
			_destruction.register_destructible_prop(BUILDING_ID, sb, mi, hp_est, mat_key, Vector3(minf(size.x, 1.0), minf(size.y, 0.9), minf(size.z, 1.0)), 62.0)
	return mi


func _add_decor_box_rotated(center: Vector3, size: Vector3, yaw_rad: float, mat_key: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _al.call("get_material", mat_key)
	mi.position = center
	mi.rotation.y = yaw_rad
	_decor_root.add_child(mi)
	return mi


func _add_stair_ramp(p_start: Vector3, p_end: Vector3, width: float, register_standalone: bool = true) -> StaticBody3D:
	var diff := p_end - p_start
	var horiz_len: float = Vector2(diff.x, diff.z).length()
	if horiz_len < 0.05:
		return null
	var ramp_len: float = diff.length()
	var yaw: float = atan2(diff.x, diff.z)
	var pitch: float = atan2(diff.y, horiz_len)

	var sb := StaticBody3D.new()
	sb.collision_layer = GameConfigScript.LAYER_DESTRUCTIBLE
	sb.collision_mask = 0
	sb.position = (p_start + p_end) * 0.5 - Vector3(0.0, 0.10, 0.0)
	sb.basis = Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	var cs := CollisionShape3D.new()
	var bsh := BoxShape3D.new()
	bsh.size = Vector3(width, 0.20, ramp_len + 0.18)
	cs.shape = bsh
	sb.add_child(cs)
	_static_root.add_child(sb)
	if register_standalone and _destruction != null:
		_destruction.register_destructible_prop(BUILDING_ID, sb, null, 58.0, "granite_plaza", Vector3(0.9, 0.28, 0.9), 42.0)
	return sb
