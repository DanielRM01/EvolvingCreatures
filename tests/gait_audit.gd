extends Node3D

const TRIAL_TIME := 10.0
const SETTLE_MAX := 3.0
const TOUCH_HEIGHT := 0.015
const REVERSAL_MIN := 0.02

var env: SimEnvironment
var cr: Creature
var args := {}
var steps := 0
var trial_start := -1
var settle_t := 0.0
var still_t := 0.0
var start := Vector3.ZERO
var mark := Vector3.ZERO
var prev_com := Vector3.ZERO
var com_speed_sum := 0.0
var touch_speed_sum := 0.0
var touch_n := 0
var root_touch := 0
var phantom_sum := 0.0
var prev_pose := []
var prev_ang := PackedFloat32Array()
var last_dir := PackedFloat32Array()
var last_turn := PackedFloat32Array()
var reversals := 0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	env = SimEnvironment.new()
	add_child(env)
	var water := str(args.get("env", "land")) == "water"
	env.setup(SimEnvironment.Kind.WATER if water else SimEnvironment.Kind.LAND, false)
	var g := Genome.load_json(args.genome)
	var ph := PhenotypeBuilder.develop(g, 20)
	cr = Creature.new()
	add_child(cr)
	cr.position.y = env.spawn_height() - (Creature.rest_min_y(ph) if env.has_ground else 0.0)
	cr.build(g, ph, env, 1)
	if env.needs_settling:
		env.set_ground_friction(false)
	else:
		_start_trial()


func _start_trial() -> void:
	env.set_ground_friction(true)
	trial_start = steps
	start = cr.center_of_mass()
	prev_com = start
	cr.effectors_enabled = true


func _touching(i: int) -> bool:
	var p: CreaturePart = cr.parts[i]
	var h: Vector3 = cr.ph.parts[i].dims * 0.5
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			for sz in [-1, 1]:
				if (p.global_transform * Vector3(h.x * sx, h.y * sy, h.z * sz)).y < TOUCH_HEIGHT:
					return true
	return false


func _pose(i: int) -> Basis:
	var pa: CreaturePart = cr.parts[cr.ph.parts[i].parent]
	return cr.joint_frames[i].inverse() * pa.global_basis.orthonormalized().inverse() \
		* cr.parts[i].global_basis.orthonormalized()


func _angle(e: int) -> float:
	return cr.brain.sensors[cr.brain.eff_part[e] * GeneParams.SENSOR_SLOTS + cr.brain.eff_dof[e]]


func _physics_process(delta: float) -> void:
	cr.check_validity()
	cr.control_step(delta)
	steps += 1
	if trial_start < 0:
		settle_t += delta
		var max_v := 0.0
		if cr.valid:
			for p in cr.parts:
				max_v = maxf(max_v, absf(p.linear_velocity.y))
		still_t = still_t + delta if max_v < 0.05 else 0.0
		if (still_t > 0.3 and settle_t > 0.5) or settle_t > SETTLE_MAX:
			_start_trial()
		_remember()
		return
	var t := steps - trial_start
	var com := cr.center_of_mass()
	if t == int(TRIAL_TIME * 0.7 * Engine.physics_ticks_per_second):
		mark = com
	com_speed_sum += Vector2(com.x - prev_com.x, com.z - prev_com.z).length() / delta
	if env.has_ground:
		for i in cr.parts.size():
			if _touching(i):
				var v: Vector3 = cr.parts[i].linear_velocity
				touch_speed_sum += Vector2(v.x, v.z).length()
				touch_n += 1
				if i == 0:
					root_touch += 1
	if prev_pose.size() == cr.parts.size() - 1:
		var worst := 0.0
		for i in range(1, cr.parts.size()):
			var pb: Basis = prev_pose[i - 1]
			var d: Quaternion = (_pose(i) * pb.inverse()).get_rotation_quaternion()
			if d.w < 0.0:
				d = -d
			var v := Vector3(d.x, d.y, d.z)
			var s := v.length()
			var actual := Vector3.ZERO if s < 1e-7 else v / s * 2.0 * atan2(s, d.w) / delta
			var pa: CreaturePart = cr.parts[cr.ph.parts[i].parent]
			var reported: Vector3 = (pa.global_basis.orthonormalized() * cr.joint_frames[i]).inverse() \
				* (cr.parts[i].angular_velocity - pa.angular_velocity)
			worst = maxf(worst, (reported - actual).length())
		phantom_sum += worst
	var nd: int = cr.brain.eff_part.size()
	if prev_ang.size() == nd:
		for e in nd:
			var a := _angle(e)
			var dir := signf(a - prev_ang[e])
			if dir != 0.0 and dir != last_dir[e] and absf(a - last_turn[e]) > REVERSAL_MIN:
				if last_dir[e] != 0.0:
					reversals += 1
				last_turn[e] = a
				last_dir[e] = dir
	prev_com = com
	_remember()
	if t >= int(TRIAL_TIME * Engine.physics_ticks_per_second):
		var n := float(t)
		var dist := Vector2(com.x - start.x, com.z - start.z).length() if env.has_ground else com.distance_to(start)
		var land := ""
		if env.has_ground:
			land = "slip=%.2f drag=%.2f " % [(touch_speed_sum / maxf(touch_n, 1)) / maxf(com_speed_sum / n, 1e-4),
				root_touch / n]
		print("fitness=%.2f dist=%.2f %srev_hz=%.1f phantom=%.2f parts=%d muscles=%d valid=%s" % [
			env.fitness(start, mark, com) if cr.valid else 0.0, dist, land,
			reversals / (TRIAL_TIME * maxf(nd, 1)), phantom_sum / n, cr.parts.size(), nd, cr.valid])
		get_tree().quit()


func _remember() -> void:
	prev_pose = []
	for i in range(1, cr.parts.size()):
		prev_pose.append(_pose(i))
	var nd: int = cr.brain.eff_part.size()
	if prev_ang.size() != nd:
		prev_ang.resize(nd)
		last_dir.resize(nd)
		last_dir.fill(0.0)
		last_turn.resize(nd)
		for e in nd:
			last_turn[e] = _angle(e)
	for e in nd:
		prev_ang[e] = _angle(e)
