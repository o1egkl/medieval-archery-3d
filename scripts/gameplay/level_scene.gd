extends Node3D

const ArrowScript := preload("res://scripts/gameplay/arrow.gd")
const TargetScript := preload("res://scripts/gameplay/target.gd")
const BowControllerScript := preload("res://scripts/gameplay/bow_controller.gd")
const ProcTex := preload("res://scripts/gameplay/procedural_textures.gd")
const PbrAssets := preload("res://scripts/gameplay/pbr_assets.gd")
const ModelLoader := preload("res://scripts/gameplay/model_loader.gd")

signal hud_updated(state: Dictionary)
signal hit_feedback(kind: String, points: int, norm_pos: Vector2)
signal level_finished(result: Dictionary)

var camera: Camera3D
var _env_root: Node3D
var _targets_root: Node3D
var _arrows_root: Node3D
var _cloth_wind := 0.0
var _wave_phase := 0.0
var _flag_mats: Array[ShaderMaterial] = []
var _windmill_blades: Node3D
var is_paused: bool = false

var level_cfg: Dictionary = {}
var score: int = 0
var arrows_left: int = 0
var arrows_total: int = 0
var wind_speed: float = 0.0
var wind_dir: float = 1.0
var time_left: float = 0.0
var combo_streak: int = 0
var bullseye_streak: int = 0
var max_bullseye_streak: int = 0
var active_arrows: int = 0
var level_active: bool = false
var _knockable_targets_left: int = 0
var _barrels_left: int = 0
var _all_cleared_awarded: bool = false
var _wind_timer: float = 0.0

func _ready() -> void:
	camera = BowControllerScript.new()
	add_child(camera)
	camera.shot_fired.connect(_on_shot_fired)

	_env_root = Node3D.new()
	add_child(_env_root)
	_targets_root = Node3D.new()
	add_child(_targets_root)
	_arrows_root = Node3D.new()
	add_child(_arrows_root)

	# Show scenic tournament showcase behind the Main Menu right away
	show_menu_backdrop()

func show_menu_backdrop() -> void:
	stop_level()
	_clear_scene()
	wind_speed = 3.5
	_build_biome("tournament")
	for tcfg in [
		{"type": "static", "x": -4.2, "y": 1.6, "z": -16.0, "radius": 0.9, "speed": 0.0, "amplitude": 0.0},
		{"type": "rail", "x": 0.0, "y": 1.7, "z": -26.0, "radius": 0.85, "speed": 0.7, "amplitude": 2.4},
		{"type": "static", "x": 4.4, "y": 1.6, "z": -22.0, "radius": 0.85, "speed": 0.0, "amplitude": 0.0}
	]:
		var t := TargetScript.new()
		_targets_root.add_child(t)
		t.setup(tcfg)
	camera.reset_aim()

func start_level(level_id: int) -> void:
	_clear_scene()
	level_cfg = GameConfig.get_level(level_id)
	score = 0
	arrows_total = int(level_cfg.get("arrows", 6))
	arrows_left = arrows_total
	time_left = float(level_cfg.get("time_limit_sec", 0))
	combo_streak = 0
	bullseye_streak = 0
	max_bullseye_streak = 0
	active_arrows = 0
	level_active = true
	is_paused = false
	_knockable_targets_left = 0
	_barrels_left = 0
	_all_cleared_awarded = false

	wind_dir = -1.0 if randf() < 0.5 else 1.0
	wind_speed = randf_range(float(level_cfg.get("wind_min", 0.0)), float(level_cfg.get("wind_max", 0.0))) * wind_dir

	_build_biome(str(level_cfg.get("biome", "village")))
	for tcfg in level_cfg.get("targets", []):
		var t := TargetScript.new()
		_targets_root.add_child(t)
		t.setup(tcfg)
		if t.target_type == "barrel_bonus":
			_barrels_left += 1
		elif t.max_hits > 0:
			_knockable_targets_left += 1
			t.target_knocked_down.connect(_on_target_knocked_down)

	camera.reset_aim()
	camera.set_aim_active(true)
	_emit_hud()

func stop_level() -> void:
	level_active = false
	is_paused = false
	camera.set_aim_active(false)
	camera.cancel_draw()

func set_paused(paused: bool) -> void:
	if not level_active:
		return
	is_paused = paused
	camera.set_aim_active(not paused)
	if paused:
		camera.cancel_draw()
	for ch in _targets_root.get_children():
		ch.set_process(not paused)
	for arr in _arrows_root.get_children():
		arr.set_physics_process(not paused)

func _clear_scene() -> void:
	_wind_timer = 0.0
	_wave_phase = 0.0
	_flag_mats.clear()
	_windmill_blades = null
	for n in _env_root.get_children():
		n.queue_free()
	for n in _targets_root.get_children():
		n.queue_free()
	for n in _arrows_root.get_children():
		n.queue_free()

func _build_biome(biome: String) -> void:
	var world_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_tex := PbrAssets.get_sky_texture(biome)
	var sky_mat := PanoramaSkyMaterial.new()
	if sky_tex != null:
		sky_mat.panorama = sky_tex
		sky_mat.energy_multiplier = 0.82 if biome != "fortress" else 0.55

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-34.0, 32.0, 0.0)
	var quality := str(SaveManager.get_setting("graphics_quality", "medium"))
	var mobile := GameConfig.android_ui
	var lightweight := mobile and quality != "high"
	light.shadow_enabled = quality != "low" and not lightweight
	if mobile and light.shadow_enabled:
		light.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		light.directional_shadow_max_distance = 45.0

	var ground_tint := Color(1.0, 1.0, 1.0)
	match biome:
		"village":
			light.light_color = Color(1.0, 0.96, 0.86)
			light.light_energy = 0.90
		"tournament":
			light.light_color = Color(1.0, 0.95, 0.82)
			light.light_energy = 0.94
		"forest":
			env.fog_enabled = true
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_light_color = Color(0.72, 0.48, 0.36)
			env.fog_depth_begin = 78.0
			env.fog_depth_end = 160.0
			env.fog_density = 0.42
			light.light_color = Color(1.0, 0.72, 0.48)
			light.light_energy = 0.96
			ground_tint = Color(0.72, 0.74, 0.62)
		"fortress":
			env.fog_enabled = true
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_light_color = Color(0.12, 0.15, 0.26)
			env.fog_depth_begin = 78.0
			env.fog_depth_end = 160.0
			env.fog_density = 0.45
			light.light_color = Color(0.74, 0.84, 1.0)
			light.light_energy = 0.78
			ground_tint = Color(0.45, 0.48, 0.52)

	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.30 if biome != "fortress" else 0.26
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.94
	env.glow_enabled = biome == "fortress" and quality != "low" and not lightweight
	env.glow_intensity = 0.14
	env.glow_bloom = 0.0
	env.glow_hdr_threshold = 1.4
	if not env.fog_enabled:
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = Color(0.68, 0.78, 0.88)
		env.fog_depth_begin = 82.0
		env.fog_depth_end = 170.0
		env.fog_density = 0.18
	world_env.environment = env
	_env_root.add_child(world_env)
	_env_root.add_child(light)

	# Organic PBR grass + dirt lane blend shader (1K Albedo + Normal + Roughness)
	var ground := StaticBody3D.new()
	var gmesh := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(140.0, 180.0)
	gmesh.mesh = pm
	gmesh.material_override = PbrAssets.make_ground_shader_material(ground_tint, lightweight)
	ground.add_child(gmesh)
	var gcol := CollisionShape3D.new()
	var gshape := BoxShape3D.new()
	gshape.size = Vector3(140.0, 0.5, 180.0)
	gcol.shape = gshape
	gcol.position.y = -0.25
	ground.add_child(gcol)
	ground.position = Vector3(0.0, 0.0, -55.0)
	_env_root.add_child(ground)

	# 3D grass tufts scattered via MultiMeshInstance3D (lightweight & lush)
	if quality != "low":
		var tufts := 1400 if quality == "high" else 850
		if mobile:
			tufts = 700 if quality == "high" else 350
		_build_grass_tufts(tufts, ground_tint)

	# Rolling medieval green hills on the horizon
	var hill_mat := PbrAssets.get_pbr_material("grass", Vector3(8.0, 4.0, 1.0), Color(0.46, 0.64, 0.34) * ground_tint)
	for hspec in [
		{"pos": Vector3(-36.0, -4.0, -98.0), "scale": Vector3(48.0, 14.0, 24.0)},
		{"pos": Vector3(34.0, -4.5, -104.0), "scale": Vector3(52.0, 16.0, 26.0)},
		{"pos": Vector3(0.0, -6.0, -118.0), "scale": Vector3(72.0, 18.0, 28.0)}
	]:
		var hill := MeshInstance3D.new()
		var sm := SphereMesh.new()
		if mobile:
			sm.radial_segments = 32
			sm.rings = 12
		sm.radius = 1.0
		sm.height = 2.0
		hill.mesh = sm
		hill.position = hspec["pos"]
		hill.scale = hspec["scale"]
		hill.material_override = hill_mat
		_env_root.add_child(hill)

	# Wooden medieval fences enclosing the left & right sides
	_build_fences()
	# Heraldic wind flags along both edges
	_build_wind_flags()

	# Biome-specific medieval landmarks
	match biome:
		"tournament":
			_build_castle(Vector3(6.0, 0.0, -86.0))
			_place_glb("res://assets/models/stall.glb", Vector3(-11.2, 0.0, -10.5), 65.0, 3.2)
			_place_glb("res://assets/models/cart.glb", Vector3(11.4, 0.0, -12.0), -110.0, 3.0)
			_build_trees(10, ground_tint)
			_build_pavilion(Vector3(-12.5, 0.0, -18.0), Color(0.84, 0.20, 0.18), Color(0.95, 0.92, 0.85), "tent_rw")
			_build_pavilion(Vector3(-14.5, 0.0, -34.0), Color(0.18, 0.42, 0.82), Color(0.95, 0.82, 0.22), "tent_by")
			_build_pavilion(Vector3(12.5, 0.0, -20.0), Color(0.18, 0.42, 0.82), Color(0.95, 0.82, 0.22), "tent_by")
			_build_pavilion(Vector3(14.0, 0.0, -38.0), Color(0.84, 0.20, 0.18), Color(0.95, 0.92, 0.85), "tent_rw")
		"village":
			_build_windmill(Vector3(-14.0, 0.0, -48.0))
			_place_glb("res://assets/models/cart.glb", Vector3(-11.8, 0.0, -14.0), 40.0, 3.2)
			_place_glb("res://assets/models/stall.glb", Vector3(11.8, 0.0, -16.0), -70.0, 3.2)
			_place_glb("res://assets/models/barrel.glb", Vector3(-10.5, 0.0, -11.5), 0.0, 2.2)
			_build_castle(Vector3(16.0, 0.0, -96.0))
			_build_trees(10, ground_tint)
		"forest":
			_build_trees(26, ground_tint)
			_place_glb("res://assets/models/campfire.glb", Vector3(-7.0, 0.0, -15.0), 0.0, 2.4)
			_place_glb("res://assets/models/campfire.glb", Vector3(7.2, 0.0, -21.0), 0.0, 2.4)
			_build_torch(Vector3(-6.0, 0.0, -18.0))
			_build_torch(Vector3(6.0, 0.0, -22.0))
		"fortress":
			_build_castle(Vector3(0.0, 0.0, -78.0))
			_place_glb("res://assets/models/siege_catapult.glb", Vector3(-12.5, 0.0, -24.0), 25.0, 3.6)
			_place_glb("res://assets/models/siege_catapult.glb", Vector3(13.0, 0.0, -34.0), -30.0, 3.6)
			for tx: float in [-7.0, 7.0]:
				for tz: float in [-18.0, -38.0, -56.0]:
					_build_torch(Vector3(tx, 0.0, tz))
			if quality != "low":
				var rain := CPUParticles3D.new()
				rain.amount = 140 if quality == "high" else 70
				if mobile:
					rain.amount = 70 if quality == "high" else 35
				rain.lifetime = 1.4
				rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
				rain.emission_box_extents = Vector3(18.0, 1.0, 28.0)
				rain.direction = Vector3(0.15 * signf(wind_speed), -1.0, 0.0)
				rain.initial_velocity_min = 14.0
				rain.initial_velocity_max = 18.0
				rain.position = Vector3(0.0, 12.0, -28.0)
				var rmesh := BoxMesh.new()
				rmesh.size = Vector3(0.02, 0.35, 0.02)
				rain.mesh = rmesh
				_env_root.add_child(rain)

func _build_grass_tufts(count: int, tint: Color) -> void:
	var mm_inst := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.instance_count = count

	# Tapered 3-blade pointed grass tuft (ArrayMesh, no rectangular cards)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ang_deg: float in [0.0, 60.0, 120.0]:
		var rad := deg_to_rad(ang_deg)
		var c := cos(rad) * 0.075
		var s := sin(rad) * 0.075
		st.set_normal(Vector3(-sin(rad), 0.3, cos(rad)).normalized())
		st.add_vertex(Vector3(-c, 0.0, -s))
		st.add_vertex(Vector3(c, 0.0, s))
		st.add_vertex(Vector3(0.0, 0.34, 0.0))
	var tuft_mesh := st.commit()
	var gmat := StandardMaterial3D.new()
	gmat.albedo_color = Color(0.28, 0.50, 0.16) * tint
	gmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	gmat.roughness = 0.92
	tuft_mesh.surface_set_material(0, gmat)
	mm.mesh = tuft_mesh

	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in range(count):
		var x: float = rng.randf_range(-24.0, 24.0)
		var z: float = rng.randf_range(-68.0, -4.0)
		# Keep the entire dirt shooting lane (~7.3m half-width) clear of grass tufts
		if absf(x) < 7.5:
			x = rng.randf_range(7.8, 24.0) * (-1.0 if x < 0.0 else 1.0)
		var h_scale: float = rng.randf_range(0.65, 1.45)
		var rot_y: float = rng.randf_range(0.0, TAU)
		var tilt_x: float = rng.randf_range(-0.22, 0.22)
		var basis := Basis.from_euler(Vector3(tilt_x, rot_y, 0.0)).scaled(Vector3(1.0, h_scale, 1.0))
		mm.set_instance_transform(i, Transform3D(basis, Vector3(x, 0.0, z)))

	mm_inst.multimesh = mm
	_env_root.add_child(mm_inst)

func _place_glb(res_path: String, pos: Vector3, rot_y_deg: float = 0.0, scl: float = 1.0, parent: Node3D = null) -> Node3D:
	var node := ModelLoader.instantiate_glb(res_path)
	if node == null:
		return null
	node.position = pos
	node.rotation_degrees.y = rot_y_deg
	node.scale = Vector3.ONE * scl
	var target_parent: Node3D = parent if parent != null else _env_root
	target_parent.add_child(node)
	return node

func _build_fences() -> void:
	# The fence GLB has a single mesh. Batch each side independently for culling.
	var source: Node3D
	var section: MeshInstance3D
	if GameConfig.android_ui:
		source = ModelLoader.instantiate_glb("res://assets/models/fence.glb")
		if source != null:
			section = source as MeshInstance3D
			if section == null:
				section = source.find_child("fence", true, false) as MeshInstance3D
	for side: float in [-1.0, 1.0]:
		var x: float = side * 9.5
		var batch: MultiMesh
		if section != null:
			batch = MultiMesh.new()
			batch.transform_format = MultiMesh.TRANSFORM_3D
			batch.mesh = section.mesh
			batch.instance_count = 18
			var row := MultiMeshInstance3D.new()
			row.multimesh = batch
			row.material_override = section.material_override
			_env_root.add_child(row)
		for i in range(18):
			var z: float = -6.0 - float(i) * 3.6
			if batch != null:
				var basis := Basis(Vector3.UP, PI / 2.0).scaled(Vector3.ONE * 3.6)
				batch.set_instance_transform(i, Transform3D(basis, Vector3(x, 0.0, z)))
			else:
				_place_glb("res://assets/models/fence.glb", Vector3(x, 0.0, z), 90.0, 3.6)
	if source != null:
		source.free()

func _build_wind_flags() -> void:
	_cloth_wind = wind_speed
	var wood_mat := PbrAssets.get_pbr_material("wood", Vector3(1.0, 2.0, 1.0), Color(0.86, 0.76, 0.64))
	var colors := [Color(0.82, 0.18, 0.16), Color(0.16, 0.40, 0.82), Color(0.92, 0.76, 0.18)]
	var idx := 0
	for side: float in [-1.0, 1.0]:
		for dist: float in [16.0, 32.0, 48.0]:
			var pole := MeshInstance3D.new()
			var pcyl := CylinderMesh.new()
			if GameConfig.android_ui:
				pcyl.radial_segments = 8
				pcyl.rings = 0
			pcyl.top_radius = 0.06
			pcyl.bottom_radius = 0.08
			pcyl.height = 5.4
			pole.mesh = pcyl
			pole.position = Vector3(side * 9.0, 2.7, -dist)
			pole.material_override = wood_mat
			_env_root.add_child(pole)

			var fcol: Color = colors[idx % colors.size()]
			var scol: Color = Color(0.96, 0.82, 0.22) if fcol.r > 0.5 else Color(0.95, 0.94, 0.90)
			_add_flag(_env_root, Vector3(side * 9.0, 4.95, -dist), Vector2(2.4, 0.72), fcol, scol)
			idx += 1

func _add_flag(parent: Node3D, anchor: Vector3, size: Vector2, color: Color, stripe: Color) -> void:
	var cloth := PlaneMesh.new()
	cloth.size = size
	cloth.subdivide_width = 20
	cloth.subdivide_depth = 4
	var flag := MeshInstance3D.new()
	flag.mesh = cloth
	flag.rotation_degrees.x = 90.0
	flag.position = anchor
	# Include both wind directions and the hanging cloth in the culling bounds.
	flag.extra_cull_margin = size.x
	var mat := PbrAssets.make_flag_shader_material(color, stripe, size, _cloth_wind)
	flag.material_override = mat
	_flag_mats.append(mat)
	parent.add_child(flag)

func _build_pavilion(pos: Vector3, col_a: Color, col_b: Color, tex_key: String) -> void:
	var root := Node3D.new()
	root.position = pos
	_env_root.add_child(root)

	var tent_mat := StandardMaterial3D.new()
	tent_mat.albedo_texture = ProcTex.get_tent_stripes(col_a, col_b, tex_key)
	tent_mat.roughness = 0.85

	var base := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 2.6
	bm.bottom_radius = 2.9
	bm.height = 3.2
	bm.radial_segments = 16
	base.mesh = bm
	base.position.y = 1.6
	base.material_override = tent_mat
	root.add_child(base)

	var roof := MeshInstance3D.new()
	var rm := CylinderMesh.new()
	rm.top_radius = 0.08
	rm.bottom_radius = 3.1
	rm.height = 2.6
	rm.radial_segments = 16
	roof.mesh = rm
	roof.position.y = 4.45
	roof.material_override = tent_mat
	root.add_child(roof)

	var mast := MeshInstance3D.new()
	var pole := CylinderMesh.new()
	pole.height = 1.7
	pole.top_radius = 0.035
	pole.bottom_radius = 0.05
	mast.mesh = pole
	mast.position.y = 6.5
	root.add_child(mast)
	_add_flag(root, Vector3(0.0, 7.14, 0.0), Vector2(1.4, 0.32), col_a, col_a)

func _build_castle(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	_env_root.add_child(root)
	var s := 6.5

	# Central medieval stone gatehouse
	_place_glb("res://assets/models/castle_gate.glb", Vector3(0.0, 0.0, 0.0), 0.0, s, root)

	# Flanking curtain walls
	for wx: float in [-1.0, 1.0, -2.0, 2.0, -3.0, 3.0]:
		_place_glb("res://assets/models/castle_wall.glb", Vector3(wx * s, 0.0, 0.0), 0.0, s, root)

	# 2 tall inner square towers with high medieval roofs
	for tx: float in [-1.25 * s, 1.25 * s]:
		_place_glb("res://assets/models/castle_tower_base.glb", Vector3(tx, 0.0, 0.4), 0.0, s, root)
		_place_glb("res://assets/models/castle_sq_mid.glb", Vector3(tx, s * 0.95, 0.4), 0.0, s, root)
		_place_glb("res://assets/models/castle_sq_mid.glb", Vector3(tx, s * 1.90, 0.4), 0.0, s, root)
		_place_glb("res://assets/models/castle_sq_roof.glb", Vector3(tx, s * 2.85, 0.4), 0.0, s, root)

	# 2 outer hexagonal stone towers with pointed roofs (base height 1.31, mid height 0.46)
	for tx: float in [-3.3 * s, 3.3 * s]:
		_place_glb("res://assets/models/castle_tower_base.glb", Vector3(tx, 0.0, 0.5), 0.0, s, root)
		_place_glb("res://assets/models/castle_tower_mid.glb", Vector3(tx, s * 1.25, 0.5), 0.0, s, root)
		_place_glb("res://assets/models/castle_tower_roof.glb", Vector3(tx, s * 1.68, 0.5), 0.0, s, root)

func _build_windmill(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	_env_root.add_child(root)
	var stone_mat := PbrAssets.get_pbr_material("stone", Vector3(3.0, 3.0, 1.0), Color(0.90, 0.87, 0.82))
	var body := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 2.0
	bm.bottom_radius = 3.0
	bm.height = 10.0
	body.mesh = bm
	body.position.y = 5.0
	body.material_override = stone_mat
	root.add_child(body)

	_windmill_blades = Node3D.new()
	_windmill_blades.position = Vector3(0.0, 8.2, 2.3)
	root.add_child(_windmill_blades)
	var wood_mat := PbrAssets.get_pbr_material("wood", Vector3(1.0, 2.0, 1.0), Color(0.86, 0.76, 0.64))
	for ang: float in [0.0, 90.0]:
		var blade := MeshInstance3D.new()
		var blm := BoxMesh.new()
		blm.size = Vector3(0.65, 9.2, 0.14)
		blade.mesh = blm
		blade.rotation_degrees.z = ang
		blade.material_override = wood_mat
		_windmill_blades.add_child(blade)

func _build_trees(count: int, _tint: Color) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in range(count):
		var side: float = -1.0 if (i % 2 == 0) else 1.0
		var tx: float = side * rng.randf_range(11.5, 28.0)
		var tz: float = -rng.randf_range(12.0, 74.0)
		var model_path := "res://assets/models/tree_pine.glb" if (i % 3 != 0) else "res://assets/models/tree_oak.glb"
		var scl: float = rng.randf_range(3.2, 5.2)
		_place_glb(model_path, Vector3(tx, 0.0, tz), rng.randf_range(0.0, 360.0), scl)
		if i % 4 == 0:
			_place_glb("res://assets/models/rock_large.glb", Vector3(tx + side * 2.2, 0.0, tz + 1.8), rng.randf_range(0.0, 360.0), 2.2)
func _build_torch(pos: Vector3) -> void:
	var pole := MeshInstance3D.new()
	var pm := CylinderMesh.new()
	pm.top_radius = 0.08
	pm.bottom_radius = 0.10
	pm.height = 2.6
	pole.mesh = pm
	pole.position = pos + Vector3(0.0, 1.3, 0.0)
	var wood_mat := PbrAssets.get_pbr_material("wood", Vector3(1.0, 2.0, 1.0), Color(0.86, 0.76, 0.64))
	pole.material_override = wood_mat
	_env_root.add_child(pole)

	var flame := MeshInstance3D.new()
	var fm := SphereMesh.new()
	if GameConfig.android_ui:
		fm.radial_segments = 12
		fm.rings = 6
	fm.radius = 0.22
	fm.height = 0.44
	flame.mesh = fm
	flame.position = pos + Vector3(0.0, 2.75, 0.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_color = Color(1.0, 0.62, 0.12)
	fmat.emission_enabled = true
	fmat.emission = Color(1.0, 0.55, 0.10)
	fmat.emission_energy_multiplier = 3.0
	flame.material_override = fmat
	_env_root.add_child(flame)

	var omni := OmniLight3D.new()
	omni.position = pos + Vector3(0.0, 2.9, 0.0)
	omni.light_color = Color(1.0, 0.64, 0.24)
	omni.light_energy = 2.5
	omni.omni_range = 16.0
	_env_root.add_child(omni)

func _on_shot_fired(origin: Vector3, velocity: Vector3) -> void:
	if not level_active or arrows_left <= 0:
		return
	arrows_left -= 1
	active_arrows += 1
	var arrow := ArrowScript.new()
	_arrows_root.add_child(arrow)
	arrow.arrow_resolved.connect(_on_arrow_resolved)
	arrow.launch(origin, velocity, wind_speed)
	_emit_hud()

func _on_arrow_resolved(hit_info: Dictionary) -> void:
	active_arrows = maxi(0, active_arrows - 1)
	var pts := int(hit_info.get("points", 0))
	var kind := str(hit_info.get("kind", "miss"))
	var norm_pos: Vector2 = hit_info.get("norm_pos", Vector2.ZERO)

	if bool(hit_info.get("hit", false)) and pts > 0:
		combo_streak += 1
		var mult := 1.0
		if combo_streak >= 4:
			mult = 3.0
		elif combo_streak >= 2:
			mult = 1.5
		var final_pts := int(round(pts * mult))
		score += final_pts
		if kind == "barrel":
			_barrels_left = maxi(0, _barrels_left - 1)
		if bool(hit_info.get("bullseye", false)):
			bullseye_streak += 1
			max_bullseye_streak = maxi(max_bullseye_streak, bullseye_streak)
			AudioManager.play_sfx("hit_bullseye")
			AudioManager.vibrate(45)
		else:
			bullseye_streak = 0
			AudioManager.play_sfx("hit_target")
			AudioManager.vibrate(25)
		emit_signal("hit_feedback", kind, final_pts, norm_pos)
	else:
		combo_streak = 0
		bullseye_streak = 0
		if pts < 0:
			score = maxi(0, score + pts)
			AudioManager.play_sfx("hit_penalty")
			emit_signal("hit_feedback", kind, pts, norm_pos)

	_emit_hud()
	_check_end_condition()

func _update_flags(delta: float) -> void:
	if _cloth_wind == 0.0 and wind_speed == 0.0:
		return
	# Keep the wave continuous as gusts pick up or subside.
	_cloth_wind = move_toward(_cloth_wind, wind_speed, delta * 14.0)
	_wave_phase += delta * (1.1 + absf(_cloth_wind) * 0.75)
	for i in _flag_mats.size():
		_flag_mats[i].set_shader_parameter("wind_speed", _cloth_wind)
		_flag_mats[i].set_shader_parameter("wave_phase", _wave_phase + i * 1.73)

func _process(delta: float) -> void:
	if not is_paused:
		_update_flags(delta)
	if _windmill_blades != null:
		_windmill_blades.rotation.z -= delta * 0.8

	if not level_active or is_paused:
		return

	if bool(level_cfg.get("wind_gusty", false)):
		_wind_timer += delta
		if _wind_timer >= 7.0:
			_wind_timer = 0.0
			wind_speed = randf_range(float(level_cfg.get("wind_min", 0.0)), float(level_cfg.get("wind_max", 0.0))) * wind_dir
			_emit_hud()

	if float(level_cfg.get("time_limit_sec", 0)) > 0.0:
		var previous_second := ceili(time_left)
		time_left = maxf(0.0, time_left - delta)
		if ceili(time_left) != previous_second:
			_emit_hud()
		if time_left <= 0.0:
			_finish_level()

func _on_target_knocked_down(_t: Node3D) -> void:
	_knockable_targets_left = maxi(0, _knockable_targets_left - 1)
	if _knockable_targets_left == 0 and not _all_cleared_awarded and level_active:
		_all_cleared_awarded = true
		score += 100
		emit_signal("hit_feedback", "all_cleared", 100, Vector2.ZERO)
		_emit_hud()

func _check_end_condition() -> void:
	if not level_active:
		return
	var target_score := int(level_cfg.get("target_score", 150))
	if arrows_left <= 0 and active_arrows <= 0:
		_finish_level()
	elif _all_cleared_awarded and active_arrows <= 0:
		_finish_level()
	elif score >= int(level_cfg.get("star3_score", target_score * 2)) and active_arrows <= 0:
		_finish_level()

func _finish_level() -> void:
	level_active = false
	is_paused = false
	camera.set_aim_active(false)
	camera.cancel_draw()

	var target_score := int(level_cfg.get("target_score", 150))
	if _all_cleared_awarded and arrows_left > 0:
		score += arrows_left * 50
	var won := score >= target_score
	if won and not _all_cleared_awarded and arrows_left > 0:
		score += arrows_left * 25

	var stars := 0
	if won:
		stars = 1
		if score >= int(level_cfg.get("star2_score", target_score + 100)):
			stars = 2
		if score >= int(level_cfg.get("star3_score", target_score + 200)):
			stars = 3

	var level_id := int(level_cfg.get("id", 1))
	var bonuses: Array[String] = []
	if won:
		SaveManager.record_level_win(level_id, score, stars)
		bonuses = AttemptsManager.evaluate_win_bonuses(
			level_id, stars, max_bullseye_streak, arrows_left, bool(level_cfg.get("is_biome_boss", false))
		)
		AudioManager.play_sfx("win")
	else:
		AttemptsManager.consume_on_fail()
		AudioManager.play_sfx("fail")

	emit_signal("level_finished", {
		"level_id": level_id,
		"won": won,
		"score": score,
		"target_score": target_score,
		"stars": stars,
		"bonuses": bonuses
	})

func _emit_hud() -> void:
	emit_signal("hud_updated", {
		"level_id": int(level_cfg.get("id", 1)),
		"score": score,
		"target_score": int(level_cfg.get("target_score", 150)),
		"arrows_left": arrows_left,
		"arrows_total": arrows_total,
		"wind_speed": wind_speed,
		"time_left": int(ceil(time_left)),
		"has_timer": float(level_cfg.get("time_limit_sec", 0)) > 0.0,
		"combo": combo_streak,
		"barrels_left": _barrels_left
	})
