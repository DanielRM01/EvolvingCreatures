extends Node3D

const SETTLE_TIME := 8.0
const END_TIME := 15.0
const MOVE_TOL := 0.02

var env: SimEnvironment
var crs: Array = []
var prev_pose: Array = []
var phantom: Array = []
var start_com: Array = []
var steps := 0
var args := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	var seed := int(args.get("seed", "1"))
	var n := int(args.get("n", "30"))
	env = SimEnvironment.new()
	add_child(env)
	var water := str(args.get("env", "land")) == "water"
	env.setup(SimEnvironment.Kind.WATER if water else SimEnvironment.Kind.LAND, false)
	GeneParams.rng.seed = seed
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 7 + 3
	while crs.size() < n:
		var g := Genome.random()
		for node in g.nodes:
			for e in node.effectors:
				e.src = NeuralInput.Src.CONSTANT
				e.weight = rng.randf_range(-1.0, 1.0)
		var ph := PhenotypeBuilder.develop(g, 20)
		if ph.parts.size() < 2 or ph.interpenetrating or ph.overflow:
			continue
		var k := crs.size()
		var cr := Creature.new()
		add_child(cr)
		var y := env.spawn_height() - (Creature.rest_min_y(ph) if env.has_ground else 0.0)
		cr.position = Vector3((k % 6) * 8.0, y, (k / 6) * 8.0)
		cr.build(g, ph, env, 1 + k)
		cr.effectors_enabled = true
		crs.append(cr)
		prev_pose.append([])
		phantom.append(0.0)
		start_com.append(Vector3.ZERO)


func _pose(cr: Creature, i: int) -> Basis:
	var pa: CreaturePart = cr.parts[cr.ph.parts[i].parent]
	return cr.joint_frames[i].inverse() * pa.global_basis.orthonormalized().inverse() \
		* cr.parts[i].global_basis.orthonormalized()


func _physics_process(delta: float) -> void:
	steps += 1
	var settle_step := int(SETTLE_TIME * Engine.physics_ticks_per_second)
	var end_step := int(END_TIME * Engine.physics_ticks_per_second)
	for c in crs.size():
		var cr: Creature = crs[c]
		cr.check_validity()
		cr.control_step(delta)
		var poses := []
		var worst := 0.0
		for i in range(1, cr.parts.size()):
			var b := _pose(cr, i)
			poses.append(b)
			if prev_pose[c].size() == cr.parts.size() - 1:
				var pb: Basis = prev_pose[c][i - 1]
				var d: Quaternion = (b * pb.inverse()).get_rotation_quaternion()
				if d.w < 0.0:
					d = -d
				var v := Vector3(d.x, d.y, d.z)
				var s := v.length()
				var actual := Vector3.ZERO if s < 1e-7 else v / s * 2.0 * atan2(s, d.w) / delta
				var pa: CreaturePart = cr.parts[cr.ph.parts[i].parent]
				var reported: Vector3 = (pa.global_basis.orthonormalized() * cr.joint_frames[i]).inverse() \
					* (cr.parts[i].angular_velocity - pa.angular_velocity)
				worst = maxf(worst, (reported - actual).length())
		prev_pose[c] = poses
		if steps == settle_step:
			start_com[c] = cr.center_of_mass()
		if steps > settle_step:
			phantom[c] += worst / float(end_step - settle_step)
	if steps < end_step:
		return
	var moved := 0
	for c in crs.size():
		var cr: Creature = crs[c]
		var d: Vector3 = cr.center_of_mass() - start_com[c]
		if env.has_ground:
			d.y = 0.0
		if d.length() > MOVE_TOL:
			moved += 1
		var joints := []
		for i in range(1, cr.parts.size()):
			joints.append(MorphNode.Joint.keys()[cr.genome.nodes[cr.ph.parts[i].node].joint_type])
		print("c%02d parts=%2d valid=%s travel=%.3f m phantom=%.2f rad/s joints=%s" % [c,
			cr.parts.size(), cr.valid, d.length(), phantom[c], ",".join(joints)])
	print("moved more than %.0f cm after settling: %d/%d" % [MOVE_TOL * 100.0, moved, crs.size()])
	get_tree().quit()
