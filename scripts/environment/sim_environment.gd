class_name SimEnvironment
extends Node3D
## The world creatures are evaluated in. Following Kavousanos (2020, sec. 2.3) the
## fitness function belongs to the environment, so environments are self-contained.
##
## LAND  (Sims 5.2): gravity, static ground plane with friction, no viscosity.
##       Creatures first settle with no friction and no effector forces, so they
##       cannot gain distance by simply falling over. Fitness ignores vertical motion.
## WATER (Sims 5.1): gravity off + viscous drag on every moving face.

enum Kind { LAND, WATER }

var kind: int = Kind.LAND
var has_ground := true
var gravity_scale := 1.0
var viscosity := 0.0
var contact_sensors := true
var needs_settling := true
var ground_friction := 1.0
## Optional Sims-style bonus for distance covered in the last part of the trial
## ("continuing movement is rewarded over that from a single initial push").
var final_phase_weight := 0.0

var _ground_mat: PhysicsMaterial


func setup(p_kind: int, visuals: bool) -> void:
	kind = p_kind
	if kind == Kind.LAND:
		has_ground = true
		gravity_scale = 1.0
		viscosity = 0.0
		contact_sensors = true
		needs_settling = true
	else:
		has_ground = false
		gravity_scale = 0.0
		viscosity = 25.0
		contact_sensors = false
		needs_settling = false
	if has_ground:
		_make_ground()
	if visuals:
		_make_visuals()


func _make_ground() -> void:
	var body := StaticBody3D.new()
	body.name = "Ground"
	body.collision_layer = 1
	body.collision_mask = 0
	_ground_mat = PhysicsMaterial.new()
	_ground_mat.friction = ground_friction
	body.physics_material_override = _ground_mat
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	body.add_child(cs)
	add_child(body)


## Toggled off during the land settling phase.
func set_ground_friction(enabled: bool) -> void:
	if _ground_mat:
		_ground_mat.friction = ground_friction if enabled else 0.0


## Fitness = distance travelled by the creature's centre of mass.
func fitness(start: Vector3, phase_mark: Vector3, end: Vector3) -> float:
	var d := end - start
	var dp := end - phase_mark
	if kind == Kind.LAND:  # vertical component ignored
		d.y = 0.0
		dp.y = 0.0
	return d.length() + final_phase_weight * dp.length()


func spawn_height() -> float:
	return 0.02 if kind == Kind.LAND else 3.0


# --- Visuals -------------------------------------------------------------------

func _make_visuals() -> void:
	var we := WorldEnvironment.new()
	var e := Environment.new()
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 80.0
	add_child(sun)
	if kind == Kind.LAND:
		var sky := Sky.new()
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.35, 0.55, 0.85)
		sm.sky_horizon_color = Color(0.75, 0.82, 0.9)
		sm.ground_horizon_color = Color(0.6, 0.6, 0.55)
		sky.sky_material = sm
		e.background_mode = Environment.BG_SKY
		e.sky = sky
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.6, 0.65, 0.72)
		e.ambient_light_energy = 0.45
		e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
		sun.light_energy = 0.9
		e.fog_enabled = true
		e.fog_light_color = Color(0.75, 0.82, 0.9)
		e.fog_density = 0.004
		var mi := MeshInstance3D.new()
		var pm := PlaneMesh.new()
		pm.size = Vector2(1000, 1000)
		mi.mesh = pm
		var mat := StandardMaterial3D.new()
		mat.albedo_texture = _checker_texture(Color(0.62, 0.6, 0.52), Color(0.45, 0.43, 0.37))
		mat.uv1_scale = Vector3(500, 500, 1)  # 1 m checker squares
		mat.roughness = 1.0
		mat.metallic_specular = 0.1
		mi.material_override = mat
		add_child(mi)
	else:
		e.background_mode = Environment.BG_COLOR
		e.background_color = Color(0.03, 0.18, 0.3)
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		e.ambient_light_color = Color(0.4, 0.6, 0.75)
		e.ambient_light_energy = 0.8
		e.fog_enabled = true
		e.fog_light_color = Color(0.05, 0.25, 0.38)
		e.fog_density = 0.025
		sun.light_color = Color(0.75, 0.9, 1.0)
		# Floating plankton markers so motion is visible without a ground plane.
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var sphere := SphereMesh.new()
		sphere.radius = 0.04
		sphere.height = 0.08
		var smat := StandardMaterial3D.new()
		smat.albedo_color = Color(0.7, 0.9, 1.0)
		smat.emission_enabled = true
		smat.emission = Color(0.3, 0.5, 0.6)
		sphere.material = smat
		mm.mesh = sphere
		mm.instance_count = 3000
		var r := RandomNumberGenerator.new()
		r.seed = 7
		for i in mm.instance_count:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY,
				Vector3(r.randf_range(-60, 60), r.randf_range(-10, 16), r.randf_range(-60, 60))))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		add_child(mmi)
		var floor_mi := MeshInstance3D.new()  # visual seabed only, no collision
		var pm := PlaneMesh.new()
		pm.size = Vector2(400, 400)
		floor_mi.mesh = pm
		floor_mi.position.y = -12.0
		var fm := StandardMaterial3D.new()
		fm.albedo_texture = _checker_texture(Color(0.55, 0.5, 0.35), Color(0.45, 0.4, 0.3))
		fm.uv1_scale = Vector3(100, 100, 1)
		floor_mi.material_override = fm
		add_child(floor_mi)
	we.environment = e
	add_child(we)


static func _checker_texture(a: Color, b: Color) -> ImageTexture:
	var img := Image.create(64, 64, true, Image.FORMAT_RGB8)
	for y in 64:
		for x in 64:
			img.set_pixel(x, y, a if ((x / 32) + (y / 32)) % 2 == 0 else b)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
