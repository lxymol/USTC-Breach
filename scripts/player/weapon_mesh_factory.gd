class_name WeaponMeshFactory
extends RefCounted
## Hard-Surface CNC-Machined Procedural 3D Firearm Builder for Campus Fight
## Produces crisp, high-craft military-grade geometry with matte gunmetal, Cerakote,
## anodized aluminum, brushed steel & polymer PBR finishes (zero melted low-poly scans!):
##   - build_tactical_rifle(): QBZ-191 / Modern Tactical Carbine (flat-top Picatinny rail,
##     M-LOK handguard, QD suppressor, angled foregrip, FDE PEQ-15 laser, curved 30rd PMAG,
##     telescoping buttstock — ready for low-profile curved-arch open reflex optic!)
##   - build_precision_sniper(): CS/LR4 Bolt-Action Precision Sniper Chassis (matte OD/graphite
##     chassis, exposed fluted bolt & oversized tactical bolt knob, heavy free-float barrel,
##     twin-baffle muzzle brake, folded carbon bipod & CNC 34mm variable sniper scope!)

static var _mat_gunmetal: StandardMaterial3D = null
static var _mat_receiver_dark: StandardMaterial3D = null
static var _mat_polymer: StandardMaterial3D = null
static var _mat_fde_tan: StandardMaterial3D = null
static var _mat_od_chassis: StandardMaterial3D = null
static var _mat_steel: StandardMaterial3D = null
static var _mat_rail_dark: StandardMaterial3D = null
static var _mat_lens: StandardMaterial3D = null
static var _mat_laser_led: StandardMaterial3D = null
static var _mat_scope_reticle: StandardMaterial3D = null


static func _ensure_mats() -> void:
	if _mat_gunmetal == null:
		_mat_gunmetal = StandardMaterial3D.new()
		_mat_gunmetal.albedo_color = Color(0.16, 0.175, 0.20, 1.0)
		_mat_gunmetal.metallic = 0.78
		_mat_gunmetal.roughness = 0.36
		_mat_gunmetal.metallic_specular = 0.55
	if _mat_receiver_dark == null:
		_mat_receiver_dark = StandardMaterial3D.new()
		_mat_receiver_dark.albedo_color = Color(0.11, 0.12, 0.14, 1.0)
		_mat_receiver_dark.metallic = 0.68
		_mat_receiver_dark.roughness = 0.42
	if _mat_polymer == null:
		_mat_polymer = StandardMaterial3D.new()
		_mat_polymer.albedo_color = Color(0.085, 0.09, 0.105, 1.0)
		_mat_polymer.metallic = 0.08
		_mat_polymer.roughness = 0.74
	if _mat_fde_tan == null:
		_mat_fde_tan = StandardMaterial3D.new()
		_mat_fde_tan.albedo_color = Color(0.46, 0.39, 0.29, 1.0)
		_mat_fde_tan.metallic = 0.14
		_mat_fde_tan.roughness = 0.68
	if _mat_od_chassis == null:
		_mat_od_chassis = StandardMaterial3D.new()
		_mat_od_chassis.albedo_color = Color(0.24, 0.27, 0.22, 1.0)
		_mat_od_chassis.metallic = 0.22
		_mat_od_chassis.roughness = 0.62
	if _mat_steel == null:
		_mat_steel = StandardMaterial3D.new()
		_mat_steel.albedo_color = Color(0.56, 0.60, 0.65, 1.0)
		_mat_steel.metallic = 0.90
		_mat_steel.roughness = 0.24
	if _mat_rail_dark == null:
		_mat_rail_dark = StandardMaterial3D.new()
		_mat_rail_dark.albedo_color = Color(0.13, 0.14, 0.16, 1.0)
		_mat_rail_dark.metallic = 0.72
		_mat_rail_dark.roughness = 0.38
	if _mat_lens == null:
		_mat_lens = StandardMaterial3D.new()
		_mat_lens.albedo_color = Color(0.06, 0.20, 0.24, 0.95)
		_mat_lens.metallic = 0.86
		_mat_lens.roughness = 0.06
		_mat_lens.emission_enabled = true
		_mat_lens.emission = Color(0.04, 0.18, 0.22)
		_mat_lens.emission_energy_multiplier = 0.35
	if _mat_laser_led == null:
		_mat_laser_led = StandardMaterial3D.new()
		_mat_laser_led.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_laser_led.albedo_color = Color(0.22, 1.0, 0.56)
		_mat_laser_led.emission_enabled = true
		_mat_laser_led.emission = Color(0.18, 1.0, 0.48)
		_mat_laser_led.emission_energy_multiplier = 3.2
	if _mat_scope_reticle == null:
		_mat_scope_reticle = StandardMaterial3D.new()
		_mat_scope_reticle.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_mat_scope_reticle.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_mat_scope_reticle.albedo_color = Color(0.24, 1.0, 0.68, 0.90)
		_mat_scope_reticle.emission_enabled = true
		_mat_scope_reticle.emission = Color(0.20, 1.0, 0.62)
		_mat_scope_reticle.emission_energy_multiplier = 3.6


static func _make_barrel_heat_mat() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.125, 0.145, 1.0)
	mat.metallic = 0.74
	mat.roughness = 0.34
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.36, 0.08)
	mat.emission_energy_multiplier = 0.0
	return mat


static func _box(parent: Node3D, sz: Vector3, pos: Vector3, rot_deg: Vector3, mat: Material, shadows: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, pos: Vector3, rot_deg: Vector3, mat: Material, segs: int = 16, shadows: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	mi.mesh = cm
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


## Builds a razor-sharp hard-surface CNC Tactical Assault Rifle oriented along -Z (muzzle at z=-0.62, top rail y=0.236).
static func build_tactical_rifle(cast_shadows: bool = false) -> Node3D:
	_ensure_mats()
	var root := Node3D.new()
	root.name = "PrecisionTacticalRifle"

	# 1. Machined Upper Receiver (y=0.178..0.228, z=-0.06..+0.18)
	_box(root, Vector3(0.044, 0.048, 0.245), Vector3(0.0, 0.203, 0.055), Vector3.ZERO, _mat_gunmetal, cast_shadows)
	# Upper receiver angled top bevel shoulders
	_box(root, Vector3(0.036, 0.012, 0.240), Vector3(0.0, 0.228, 0.055), Vector3.ZERO, _mat_receiver_dark, cast_shadows)
	# Recessed ejection port & brushed-steel bolt carrier on right side (+X)
	_box(root, Vector3(0.008, 0.019, 0.068), Vector3(0.021, 0.206, 0.012), Vector3.ZERO, _mat_steel, cast_shadows)
	_box(root, Vector3(0.012, 0.016, 0.018), Vector3(0.026, 0.204, 0.064), Vector3(0.0, 22.0, 0.0), _mat_gunmetal, cast_shadows) # Brass deflector
	# Ambidextrous rear T-charging handle
	_box(root, Vector3(0.054, 0.012, 0.018), Vector3(0.0, 0.214, 0.186), Vector3.ZERO, _mat_steel, cast_shadows)

	# 2. Lower Receiver & Magazine Well (y=0.125..0.180, z=-0.05..+0.16)
	_box(root, Vector3(0.040, 0.052, 0.215), Vector3(0.0, 0.154, 0.052), Vector3.ZERO, _mat_polymer, cast_shadows)
	# Flared Magwell bevel
	_box(root, Vector3(0.046, 0.058, 0.072), Vector3(0.0, 0.145, -0.018), Vector3(5.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	# Fire selector & bolt catch steel accents
	_cyl(root, 0.005, 0.005, 0.046, Vector3(0.0, 0.152, 0.118), Vector3(0.0, 0.0, 90.0), _mat_steel, 10, cast_shadows)
	_box(root, Vector3(0.006, 0.024, 0.012), Vector3(-0.022, 0.172, 0.018), Vector3.ZERO, _mat_steel, cast_shadows)

	# 3. Full-Length Flat-Top Picatinny Rail (z=-0.38..+0.17, y=0.236) with crisp milled cross-slots!
	_box(root, Vector3(0.024, 0.008, 0.555), Vector3(0.0, 0.234, -0.102), Vector3.ZERO, _mat_rail_dark, cast_shadows)
	for i in range(18):
		var rz: float = 0.158 - float(i) * 0.030
		_box(root, Vector3(0.028, 0.006, 0.014), Vector3(0.0, 0.239, rz), Vector3.ZERO, _mat_gunmetal, cast_shadows)

	# 4. Octagonal Free-Float M-LOK Handguard (z=-0.40..-0.06, matte gunmetal + FDE rail panels!)
	_box(root, Vector3(0.042, 0.052, 0.340), Vector3(0.0, 0.198, -0.230), Vector3.ZERO, _mat_receiver_dark, cast_shadows)
	# Chamfered side rails with ventilated M-LOK accent bars
	for sx: float in [-1.0, 1.0]:
		_box(root, Vector3(0.007, 0.024, 0.315), Vector3(sx * 0.023, 0.198, -0.230), Vector3.ZERO, _mat_fde_tan, cast_shadows)
		for vi in range(5):
			var vz: float = -0.115 - float(vi) * 0.058
			_box(root, Vector3(0.009, 0.010, 0.036), Vector3(sx * 0.024, 0.198, vz), Vector3.ZERO, _mat_polymer, cast_shadows)
	# Lower rail bar
	_box(root, Vector3(0.022, 0.010, 0.320), Vector3(0.0, 0.168, -0.230), Vector3.ZERO, _mat_rail_dark, cast_shadows)

	# 5. Free-Float Match Barrel + Low-Profile Gas Block + Matte QD Tactical Suppressor (y=0.203, z=-0.40..-0.62)
	_cyl(root, 0.010, 0.011, 0.110, Vector3(0.0, 0.203, -0.440), Vector3(90.0, 0.0, 0.0), _mat_gunmetal, 14, cast_shadows)
	_box(root, Vector3(0.022, 0.028, 0.028), Vector3(0.0, 0.206, -0.415), Vector3.ZERO, _mat_steel, cast_shadows)
	# QD Suppressor with stepped chrome locking collar, subtle thermal barrel heat sleeve & matte muzzle endcap
	_cyl(root, 0.0185, 0.0185, 0.020, Vector3(0.0, 0.203, -0.494), Vector3(90.0, 0.0, 0.0), _mat_steel, 16, cast_shadows)
	var heat_mat := _make_barrel_heat_mat()
	var heat_sleeve := _cyl(root, 0.0170, 0.0170, 0.046, Vector3(0.0, 0.203, -0.526), Vector3(90.0, 0.0, 0.0), heat_mat, 16, false)
	heat_sleeve.name = "BarrelHeatGlow"
	root.set_meta("barrel_heat_mat", heat_mat)
	_cyl(root, 0.0165, 0.0165, 0.125, Vector3(0.0, 0.203, -0.562), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 18, cast_shadows)
	_cyl(root, 0.0175, 0.0175, 0.010, Vector3(0.0, 0.203, -0.622), Vector3(90.0, 0.0, 0.0), _mat_polymer, 16, cast_shadows)

	# 6. Ergonomic Raked Pistol Grip + Trigger Guard + Steel Trigger
	_box(root, Vector3(0.030, 0.105, 0.044), Vector3(0.0, 0.088, 0.132), Vector3(-22.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	_box(root, Vector3(0.032, 0.012, 0.048), Vector3(0.0, 0.038, 0.150), Vector3(-22.0, 0.0, 0.0), _mat_fde_tan, cast_shadows)
	_box(root, Vector3(0.016, 0.006, 0.056), Vector3(0.0, 0.118, 0.072), Vector3.ZERO, _mat_polymer, cast_shadows)
	_box(root, Vector3(0.006, 0.024, 0.008), Vector3(0.0, 0.136, 0.084), Vector3(18.0, 0.0, 0.0), _mat_steel, cast_shadows)

	# 7. Curved 30-Round Tactical Polymer Magazine (FDE-Tan PMAG with dark reinforcing ribs!)
	_box(root, Vector3(0.026, 0.085, 0.058), Vector3(0.0, 0.082, -0.026), Vector3(7.0, 0.0, 0.0), _mat_fde_tan, cast_shadows)
	_box(root, Vector3(0.025, 0.088, 0.056), Vector3(0.0, 0.006, -0.046), Vector3(19.0, 0.0, 0.0), _mat_fde_tan, cast_shadows)
	_box(root, Vector3(0.029, 0.014, 0.062), Vector3(0.0, -0.038, -0.062), Vector3(19.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	for ri in range(3):
		_box(root, Vector3(0.028, 0.006, 0.052), Vector3(0.0, 0.064 - float(ri) * 0.026, -0.030 - float(ri) * 0.005), Vector3(11.0, 0.0, 0.0), _mat_polymer, cast_shadows)

	# 8. Ergonomic Angled Foregrip + Right-Rail FDE PEQ-15 Tactical Laser Module
	_box(root, Vector3(0.026, 0.014, 0.095), Vector3(0.0, 0.158, -0.225), Vector3.ZERO, _mat_polymer, cast_shadows)
	_box(root, Vector3(0.025, 0.062, 0.032), Vector3(0.0, 0.128, -0.232), Vector3(-24.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	# PEQ-15 laser box on right handguard rail (+X)
	_box(root, Vector3(0.028, 0.022, 0.082), Vector3(0.034, 0.214, -0.290), Vector3.ZERO, _mat_fde_tan, cast_shadows)
	_cyl(root, 0.0045, 0.0045, 0.014, Vector3(0.040, 0.218, -0.332), Vector3(90.0, 0.0, 0.0), _mat_polymer, 10, cast_shadows)
	var led := MeshInstance3D.new()
	var lm := SphereMesh.new()
	lm.radius = 0.0032
	lm.height = 0.0064
	led.mesh = lm
	led.position = Vector3(0.040, 0.218, -0.339)
	led.material_override = _mat_laser_led
	led.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(led)

	# 9. Telescoping Tactical Buttstock (buffer tube + FDE cheek comb + dark recoil buttpad)
	_cyl(root, 0.016, 0.016, 0.195, Vector3(0.0, 0.198, 0.270), Vector3(90.0, 0.0, 0.0), _mat_gunmetal, 14, cast_shadows)
	_box(root, Vector3(0.038, 0.046, 0.165), Vector3(0.0, 0.196, 0.305), Vector3.ZERO, _mat_fde_tan, cast_shadows)
	_box(root, Vector3(0.034, 0.088, 0.075), Vector3(0.0, 0.156, 0.348), Vector3(12.0, 0.0, 0.0), _mat_fde_tan, cast_shadows)
	_box(root, Vector3(0.038, 0.122, 0.018), Vector3(0.0, 0.160, 0.392), Vector3.ZERO, _mat_polymer, cast_shadows)

	return root


## Builds a razor-sharp hard-surface CS/LR4 Precision Bolt-Action Sniper Rifle oriented along -Z
## (muzzle at z=-0.76, scope optical centerline at y=0.288 — ZERO double scopes, ZERO scan lumps!).
static func build_precision_sniper(cast_shadows: bool = false) -> Node3D:
	_ensure_mats()
	var root := Node3D.new()
	root.name = "PrecisionSniperRifle"

	# 1. Precision Cylindrical Bolt-Action Receiver & Machined Action Housing (y=0.195, z=-0.09..+0.16)
	_cyl(root, 0.021, 0.021, 0.245, Vector3(0.0, 0.204, 0.032), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 18, cast_shadows)
	_box(root, Vector3(0.044, 0.032, 0.250), Vector3(0.0, 0.184, 0.032), Vector3.ZERO, _mat_gunmetal, cast_shadows)
	# Exposed Stainless Fluted Bolt Body + Oversized Angled Tactical Bolt Handle & Knurled Knob (+X)
	var bolt_group := Node3D.new()
	bolt_group.name = "SniperBoltGroup"
	bolt_group.position = Vector3(0.010, 0.206, 0.045)
	root.add_child(bolt_group)
	root.set_meta("bolt_group", bolt_group)
	_cyl(bolt_group, 0.0115, 0.0115, 0.120, Vector3.ZERO, Vector3(90.0, 0.0, 0.0), _mat_steel, 12, cast_shadows)
	_box(bolt_group, Vector3(0.042, 0.009, 0.010), Vector3(0.024, -0.012, 0.073), Vector3(0.0, -14.0, -24.0), _mat_steel, cast_shadows)
	_cyl(bolt_group, 0.011, 0.0085, 0.028, Vector3(0.046, -0.026, 0.079), Vector3(0.0, 0.0, 68.0), _mat_polymer, 12, cast_shadows)

	# 2. Matte Military OD-Green Precision Sniper Chassis Forend & Bedding Block (z=-0.42..+0.17)
	_box(root, Vector3(0.046, 0.046, 0.560), Vector3(0.0, 0.158, -0.125), Vector3.ZERO, _mat_od_chassis, cast_shadows)
	# Ventilated Sniper Chassis Side Cuts & Upper Thermal Shroud
	for sx: float in [-1.0, 1.0]:
		for vi in range(4):
			var vz: float = -0.155 - float(vi) * 0.064
			_box(root, Vector3(0.008, 0.016, 0.040), Vector3(sx * 0.024, 0.164, vz), Vector3.ZERO, _mat_polymer, cast_shadows)
	# Full-Length 20-MOA Picatinny Scope Rail (y=0.228)
	_box(root, Vector3(0.024, 0.010, 0.420), Vector3(0.0, 0.227, -0.095), Vector3.ZERO, _mat_rail_dark, cast_shadows)
	for i in range(13):
		var rz: float = 0.095 - float(i) * 0.030
		_box(root, Vector3(0.028, 0.005, 0.013), Vector3(0.0, 0.233, rz), Vector3.ZERO, _mat_gunmetal, cast_shadows)

	# 3. Heavy Free-Float Fluted Match Barrel (z=-0.09..-0.69) + Twin-Chamber Machined Muzzle Brake!
	_cyl(root, 0.0125, 0.0155, 0.600, Vector3(0.0, 0.204, -0.390), Vector3(90.0, 0.0, 0.0), _mat_gunmetal, 18, cast_shadows)
	var sniper_heat_mat := _make_barrel_heat_mat()
	var sniper_heat := _cyl(root, 0.0132, 0.0135, 0.055, Vector3(0.0, 0.204, -0.662), Vector3(90.0, 0.0, 0.0), sniper_heat_mat, 16, false)
	sniper_heat.name = "BarrelHeatGlow"
	root.set_meta("barrel_heat_mat", sniper_heat_mat)
	# Twin-baffle heavy sniper muzzle brake (z=-0.69..-0.765)
	_box(root, Vector3(0.038, 0.026, 0.078), Vector3(0.0, 0.204, -0.725), Vector3.ZERO, _mat_receiver_dark, cast_shadows)
	_box(root, Vector3(0.041, 0.008, 0.015), Vector3(0.0, 0.204, -0.708), Vector3.ZERO, _mat_steel, cast_shadows)
	_box(root, Vector3(0.041, 0.008, 0.015), Vector3(0.0, 0.204, -0.742), Vector3.ZERO, _mat_steel, cast_shadows)

	# 4. Detachable 5-Round Steel Sniper Box Magazine + Precision Grip + Trigger Guard
	_box(root, Vector3(0.028, 0.088, 0.078), Vector3(0.0, 0.102, -0.022), Vector3(4.0, 0.0, 0.0), _mat_receiver_dark, cast_shadows)
	_box(root, Vector3(0.032, 0.012, 0.082), Vector3(0.0, 0.056, -0.024), Vector3(4.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	_box(root, Vector3(0.030, 0.104, 0.044), Vector3(0.0, 0.090, 0.138), Vector3(-16.0, 0.0, 0.0), _mat_polymer, cast_shadows)
	_box(root, Vector3(0.018, 0.006, 0.064), Vector3(0.0, 0.118, 0.078), Vector3.ZERO, _mat_gunmetal, cast_shadows)
	_box(root, Vector3(0.005, 0.024, 0.007), Vector3(0.0, 0.134, 0.088), Vector3(16.0, 0.0, 0.0), _mat_steel, cast_shadows)

	# 5. Skeletonized Precision Sniper Buttstock + Elevated Adjustable Cheek Comb + Rear Monopod Rail
	_box(root, Vector3(0.036, 0.032, 0.245), Vector3(0.0, 0.174, 0.285), Vector3.ZERO, _mat_od_chassis, cast_shadows)
	_box(root, Vector3(0.032, 0.022, 0.220), Vector3(0.0, 0.104, 0.295), Vector3(10.0, 0.0, 0.0), _mat_od_chassis, cast_shadows)
	# Elevated Matte-Black Adjustable Cheek Rest on twin steel risers
	_box(root, Vector3(0.042, 0.026, 0.125), Vector3(0.0, 0.214, 0.290), Vector3.ZERO, _mat_polymer, cast_shadows)
	for cz: float in [0.255, 0.325]:
		_cyl(root, 0.005, 0.005, 0.032, Vector3(0.0, 0.196, cz), Vector3.ZERO, _mat_steel, 8, cast_shadows)
	# Heavy Rubber Recoil Buttpad & Rear Monopod Knob
	_box(root, Vector3(0.040, 0.132, 0.024), Vector3(0.0, 0.156, 0.412), Vector3.ZERO, _mat_polymer, cast_shadows)
	_cyl(root, 0.011, 0.011, 0.044, Vector3(0.0, 0.080, 0.382), Vector3.ZERO, _mat_gunmetal, 10, cast_shadows)

	# 6. Folded Twin-Leg Carbon-Fiber Tactical Bipod tucked cleanly beneath forend
	_box(root, Vector3(0.038, 0.020, 0.046), Vector3(0.0, 0.128, -0.370), Vector3.ZERO, _mat_gunmetal, cast_shadows)
	for sx: float in [-1.0, 1.0]:
		_cyl(root, 0.0072, 0.0085, 0.210, Vector3(sx * 0.026, 0.120, -0.470), Vector3(88.0, 0.0, sx * 5.0), _mat_polymer, 10, cast_shadows)
		_cyl(root, 0.011, 0.011, 0.016, Vector3(sx * 0.030, 0.116, -0.576), Vector3(90.0, 0.0, 0.0), _mat_steel, 10, cast_shadows)

	# 7. SINGLE Precision CNC 34mm Variable Sniper Scope (optical axis y=0.288 — crisp anodized finish!)
	_box(root, Vector3(0.028, 0.014, 0.175), Vector3(0.0, 0.240, -0.025), Vector3.ZERO, _mat_gunmetal, cast_shadows)
	for rz: float in [-0.086, 0.034]:
		_box(root, Vector3(0.036, 0.042, 0.024), Vector3(0.0, 0.266, rz), Vector3.ZERO, _mat_gunmetal, cast_shadows)
		_cyl(root, 0.022, 0.022, 0.026, Vector3(0.0, 0.288, rz), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 16, cast_shadows)
	# 34mm Main Scope Tube + Flared 56mm Front Objective Bell + Rear Ocular Bell & Throw Lever
	_cyl(root, 0.018, 0.018, 0.215, Vector3(0.0, 0.288, -0.025), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 20, cast_shadows)
	_cyl(root, 0.028, 0.0185, 0.105, Vector3(0.0, 0.288, -0.180), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 20, cast_shadows)
	_cyl(root, 0.0285, 0.0285, 0.035, Vector3(0.0, 0.288, -0.248), Vector3(90.0, 0.0, 0.0), _mat_gunmetal, 20, cast_shadows) # Sunshade hood
	_cyl(root, 0.019, 0.024, 0.068, Vector3(0.0, 0.288, 0.112), Vector3(90.0, 0.0, 0.0), _mat_receiver_dark, 20, cast_shadows)
	_cyl(root, 0.025, 0.025, 0.004, Vector3(0.0, 0.288, -0.264), Vector3(90.0, 0.0, 0.0), _mat_lens, 18, false)
	_cyl(root, 0.0205, 0.0205, 0.004, Vector3(0.0, 0.288, 0.145), Vector3(90.0, 0.0, 0.0), _mat_lens, 18, false)
	# Emissive illuminated scope reticle micro-crosshair inside rear ocular bell
	_box(root, Vector3(0.018, 0.0008, 0.001), Vector3(0.0, 0.288, 0.1475), Vector3.ZERO, _mat_scope_reticle, false)
	_box(root, Vector3(0.0008, 0.018, 0.001), Vector3(0.0, 0.288, 0.1475), Vector3.ZERO, _mat_scope_reticle, false)
	# Knurled Metallic Elevation, Windage & Side-Parallax Turrets
	_cyl(root, 0.0125, 0.0125, 0.026, Vector3(0.0, 0.314, -0.026), Vector3.ZERO, _mat_steel, 14, cast_shadows)
	_cyl(root, 0.0110, 0.0110, 0.024, Vector3(0.027, 0.288, -0.026), Vector3(0.0, 0.0, 90.0), _mat_steel, 14, cast_shadows)
	_cyl(root, 0.0105, 0.0105, 0.022, Vector3(-0.026, 0.288, -0.026), Vector3(0.0, 0.0, 90.0), _mat_polymer, 14, cast_shadows)

	return root
