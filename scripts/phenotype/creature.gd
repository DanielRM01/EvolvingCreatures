class_name Creature
extends Node3D
## Physical instance of a phenotype: rigid boxes connected by 6-DOF joints, plus
## the brain that reads sensors and drives joint torques (Sims 1994 sections 3-4).

const STRENGTH_K := 120.0     # effector max torque per m^2 of cross-section
const DENSITY := 100.0        # kg / m^3
const MAX_SPEED := 30.0       # anything faster is treated as a physics blow-up
const MAX_JOINT_GAP := 0.3    # joint pulled apart -> blow-up
const JOINT_DAMPING := 0.02   # fraction of max torque per rad/s of joint speed
const MAX_JOINT_SPEED := 8.0  # rad/s at which a muscle can no longer add torque

## How an effector's output u in [-1, 1] drives its joint axis.
##   TORQUE: u sets the muscle torque directly (Sims 1994): torque = u * max strength.
##   SERVO:  u sets a target angle inside the joint's range, and a torque-limited
##           muscle drives the limb towards it (better-joints branch). The muscle and
##           the joint limits run on the physics engine's joint motors (see _drive_motors).
enum MuscleMode { TORQUE, SERVO }
const MUSCLE_MODE := MuscleMode.SERVO
const SERVO_TARGET_RANGE := 0.9   # target = u * this * joint limit (stays off the limit)
const SERVO_RESPONSE_HZ := 3.0    # how fast a limb follows its target, the same for every limb size
const LIMIT_RESPONSE_HZ := 3.0    # how fast a joint pushed past its limit is brought back
const LIMIT_STRENGTH_K := 5.0     # a joint limit can push back with this many times muscle strength
## Jolt turns joint motors the opposite way to Godot's angle convention (Godot's
## Jolt module notes it: "Jolt is CCW but Godot is CW"), so motor speeds are negated.
const MOTOR_SIGN := -1.0
## A real muscle needs time to switch on and off (activation dynamics): the brain's
## output u drives the muscle's activation through a first-order lag with this time
## constant (s). Without it, evolution finds brains whose outputs flip sign every step,
## so the limbs buzz at ~30 Hz and the creature vibrates itself along the ground
## instead of walking. 0.05 s keeps rhythms of a few Hz but cuts that buzz to ~1/10.
const MUSCLE_ACTIVATION_TIME := 0.05

var genome: Genome
var ph
var brain: Brain
var env
var parts: Array = []               # Array of CreaturePart
var joint_frames: Array = []        # Basis of the joint frame in the parent's local frame
var anchor_a := PackedVector3Array()  # joint anchor in parent-local coords
var anchor_b := PackedVector3Array()  # joint anchor in child-local coords
var max_strength := PackedFloat32Array()
var joints: Array = []                # Generic6DOFJoint3D per part (null for the root)
var total_mass := 0.0
var valid := true
var invalid_reason := ""
var effectors_enabled := false
var activation := PackedFloat32Array()  # SERVO: per effector, the muscle activation (lagged u)

static var _materials := {}


static func material_for(node_idx: int, root: bool) -> StandardMaterial3D:
	var key := node_idx * 2 + (1 if root else 0)
	if not _materials.has(key):
		var m := StandardMaterial3D.new()
		var h := fmod(0.08 + node_idx * 0.618034, 1.0)
		m.albedo_color = Color.from_hsv(h, 0.55 if not root else 0.7, 0.95)
		m.roughness = 0.6
		_materials[key] = m
	return _materials[key]


static func _cross_area(d: Vector3) -> float:
	var a := [d.x, d.y, d.z]
	a.sort()
	return a[1] * a[2]


## Must be called after the Creature node is inside the scene tree.
func build(p_genome: Genome, p_ph, p_env, layer_bit: int) -> void:
	genome = p_genome
	ph = p_ph
	env = p_env
	brain = Brain.compile(genome, ph)
	var layer := 1 << layer_bit
	var shared_phys := PhysicsMaterial.new()
	shared_phys.friction = 1.0
	shared_phys.bounce = 0.0
	for i in ph.parts.size():
		var spec = ph.parts[i]
		var b := CreaturePart.new()
		b.name = "Part%d" % i
		b.part_index = i
		b.node_index = spec.node
		b.half = spec.dims * 0.5
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = spec.dims
		cs.shape = box
		b.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = spec.dims
		mi.mesh = bm
		mi.material_override = material_for(spec.node, i == 0)
		b.add_child(mi)
		b.mass = maxf(DENSITY * spec.dims.x * spec.dims.y * spec.dims.z, 0.05)
		total_mass += b.mass
		b.collision_layer = layer
		b.collision_mask = layer | (1 if env.has_ground else 0)
		b.physics_material_override = shared_phys
		b.gravity_scale = env.gravity_scale
		b.can_sleep = false
		b.track_contacts = env.contact_sensors
		b.contact_monitor = env.contact_sensors
		b.max_contacts_reported = 6 if env.contact_sensors else 0
		b.transform = spec.xform
		add_child(b)
		parts.append(b)
	joint_frames.resize(parts.size())
	joints.resize(parts.size())
	anchor_a.resize(parts.size())
	anchor_b.resize(parts.size())
	max_strength.resize(parts.size())
	joint_frames[0] = Basis.IDENTITY
	for i in range(1, parts.size()):
		var spec = ph.parts[i]
		var pspec = ph.parts[spec.parent]
		var node: MorphNode = genome.nodes[spec.node]
		var j := Generic6DOFJoint3D.new()
		j.name = "Joint%d" % i
		j.transform = spec.joint_xform
		j.node_a = NodePath("../Part%d" % spec.parent)
		j.node_b = NodePath("../Part%d" % i)
		j.exclude_nodes_from_collision = true
		var free := [false, false, false]
		var lim := [0.0, 0.0, 0.0]
		var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
		for k in axes.size():
			free[axes[k]] = true
			lim[axes[k]] = node.joint_limits[k]
		_set_axis_limit(j, 0, free[0], lim[0])
		_set_axis_limit(j, 1, free[1], lim[1])
		_set_axis_limit(j, 2, free[2], lim[2])
		add_child(j)
		joints[i] = j
		joint_frames[i] = spec.joint_local
		anchor_a[i] = pspec.xform.affine_inverse() * spec.joint_xform.origin
		anchor_b[i] = spec.xform.affine_inverse() * spec.joint_xform.origin
		max_strength[i] = STRENGTH_K * maxf(_cross_area(spec.dims), _cross_area(pspec.dims))


## Locks a joint axis, or frees it within +/- lim.
## TORQUE mode uses the physics engine's own angular limits. SERVO mode instead puts a
## velocity motor on each free axis and enforces the limit with it (_drive_motors): with
## Jolt, a joint held against its built-in limit on several axes at once keeps a large
## "phantom" velocity (the solver lets it through, then snaps it back every step), and
## parts touching the ground turn that into sliding.
func _set_axis_limit(j: Generic6DOFJoint3D, axis: int, free: bool, lim: float) -> void:
	var a: String = "xyz"[axis]
	if free and MUSCLE_MODE == MuscleMode.SERVO:
		j.set("angular_limit_%s/enabled" % a, false)
		j.set("angular_motor_%s/enabled" % a, true)
		j.set("angular_motor_%s/target_velocity" % a, 0.0)
		j.set("angular_motor_%s/force_limit" % a, 0.0)
		return
	j.set("angular_limit_%s/enabled" % a, true)
	j.set("angular_limit_%s/lower_angle" % a, -lim if free else 0.0)
	j.set("angular_limit_%s/upper_angle" % a, lim if free else 0.0)


## Lowest point of the rest pose (used to put land creatures on the ground).
static func rest_min_y(p_ph) -> float:
	var m := INF
	for spec in p_ph.parts:
		var h: Vector3 = spec.dims * 0.5
		for sx in [-1, 1]:
			for sy in [-1, 1]:
				for sz in [-1, 1]:
					m = minf(m, (spec.xform * Vector3(h.x * sx, h.y * sy, h.z * sz)).y)
	return m


func center_of_mass() -> Vector3:
	var c := Vector3.ZERO
	for b in parts:
		c += b.global_position * b.mass
	return c / total_mass


## One control step: read sensors, run two brain steps, apply effector torques and
## (in water) viscous drag.
func control_step(dt: float) -> void:
	if not valid:
		return
	var S := GeneParams.SENSOR_SLOTS
	for i in parts.size():
		var base := i * S
		if i > 0:
			var node: MorphNode = genome.nodes[ph.parts[i].node]
			var pb: Basis = parts[ph.parts[i].parent].global_basis
			var cb: Basis = parts[i].global_basis
			var frame: Basis = joint_frames[i]
			# At rest parent^-1 * child == frame, so delta is the joint rotation
			# expressed in the joint frame (identity at rest).
			var delta: Basis = frame.inverse() * pb.inverse() * cb
			var e := delta.get_euler()
			var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
			for k in 3:
				brain.sensors[base + k] = e[axes[k]] if k < axes.size() else 0.0
		else:
			brain.sensors[base] = 0.0
			brain.sensors[base + 1] = 0.0
			brain.sensors[base + 2] = 0.0
		var pc: PackedFloat32Array = parts[i].contacts
		for f in 6:
			brain.sensors[base + 3 + f] = pc[f] if env.contact_sensors else 0.0
	brain.step(dt * 0.5)
	brain.step(dt * 0.5)
	# Muscle activation follows the brain's output with a lag (starts relaxed, at 0).
	if activation.size() != brain.eff_out.size():
		activation.resize(brain.eff_out.size())
		activation.fill(0.0)
	var follow := 1.0 - exp(-dt / MUSCLE_ACTIVATION_TIME)
	for e in brain.eff_out.size():
		activation[e] += (brain.eff_out[e] - activation[e]) * follow
	if MUSCLE_MODE == MuscleMode.SERVO:
		_drive_motors()
	elif effectors_enabled:
		for e in brain.eff_part.size():
			var pi: int = brain.eff_part[e]
			var spec = ph.parts[pi]
			var node: MorphNode = genome.nodes[spec.node]
			var ax: int = MorphNode.JOINT_AXES[node.joint_type][brain.eff_dof[e]]
			var parent: CreaturePart = parts[spec.parent]
			var axis: Vector3 = (parent.global_basis * joint_frames[pi])[ax]
			var lim: float = node.joint_limits[brain.eff_dof[e]]
			var ang: float = brain.sensors[pi * GeneParams.SENSOR_SLOTS + brain.eff_dof[e]]
			var rel_w: float = (parts[pi].angular_velocity - parent.angular_velocity).dot(axis)
			# Internal torque: equal and opposite on the two parts, like a real muscle.
			var tq: Vector3 = axis * _muscle_torque(brain.eff_out[e], ang, rel_w, lim, max_strength[pi])
			parts[pi].apply_torque(tq)
			parent.apply_torque(-tq)
	if env.viscosity > 0.0:
		_apply_viscous_drag()


## TORQUE mode (Sims 1994): torque (N·m, along the joint axis) one muscle applies for
## effector output u. ang = current joint angle on this axis (rad), rel_w = joint speed
## on this axis (rad/s), lim = the joint's +/- limit on this axis, strength = max torque.
func _muscle_torque(u: float, ang: float, rel_w: float, lim: float, strength: float) -> float:
	# A muscle cannot keep pushing a joint past its limit: fade the torque
	# out near the limit (pushing against a hard limit pumps energy into
	# the physics solver, which evolution would happily exploit).
	if u * ang > 0.0:
		u *= clampf((lim - absf(ang)) / (0.3 * lim), 0.0, 1.0)
	# Muscle force-velocity relation (Hill-type): a muscle cannot produce
	# force while it already shortens at its maximum speed. Stops tiny,
	# over-strong limbs from spinning up and slamming into their limits.
	if u * rel_w > 0.0:
		u *= clampf(1.0 - absf(rel_w) / MAX_JOINT_SPEED, 0.0, 1.0)
	# Viscous joint damping (internal, so it can only remove energy).
	return u * strength - JOINT_DAMPING * strength * rel_w


## SERVO mode. Every free joint axis has a velocity motor: a target joint speed and a
## torque cap. The physics engine solves it inside its constraint solver, together with
## contacts and the other joints, so the torque it applies is equal and opposite on the
## two parts (like a real muscle) and stays stable for any limb size, unlike a spring
## computed in script from an estimate of the limb's inertia. Each step, per axis:
##  - Past the joint limit: turn back at LIMIT_RESPONSE_HZ * overshoot, with up to
##    LIMIT_STRENGTH_K x muscle strength (Sims 1994 enforced limits with spring forces).
##  - Muscle active: turn toward the target at SERVO_RESPONSE_HZ * error, at most
##    MAX_JOINT_SPEED (a muscle's maximum contraction speed) and with at most the muscle's
##    strength (Sims: proportional to cross-section area), so a limb that is too heavy
##    for its muscle cannot reach its target.
##  - Otherwise the motor is off (zero torque) and the joint swings freely.
func _drive_motors() -> void:
	var S := GeneParams.SENSOR_SLOTS
	var e0 := 0  # the joint's first effector (a part's effectors are consecutive, DOF 0 first)
	for i in range(1, parts.size()):
		var node: MorphNode = genome.nodes[ph.parts[i].node]
		var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
		if axes.is_empty():
			continue
		while e0 < brain.eff_part.size() and brain.eff_part[e0] < i:
			e0 += 1
		var active := effectors_enabled and e0 < brain.eff_part.size() and brain.eff_part[e0] == i
		var err := _servo_error(e0, i, node, parts[ph.parts[i].parent]) if active else Vector3.ZERO
		var j: Generic6DOFJoint3D = joints[i]
		for k in axes.size():
			var ax: int = axes[k]
			var ang: float = brain.sensors[i * S + k]
			var lim: float = node.joint_limits[k]
			var over := ang - clampf(ang, -lim, lim)
			var speed := 0.0
			var torque := 0.0
			if over != 0.0:
				speed = -TAU * LIMIT_RESPONSE_HZ * over
				torque = LIMIT_STRENGTH_K * max_strength[i]
			elif active:
				speed = clampf(TAU * SERVO_RESPONSE_HZ * err[ax], -MAX_JOINT_SPEED, MAX_JOINT_SPEED)
				torque = max_strength[i]
			j.set("angular_motor_%s/target_velocity" % "xyz"[ax], MOTOR_SIGN * speed)
			j.set("angular_motor_%s/force_limit" % "xyz"[ax], torque)


## Where should the limb be, and how far is it from there? Each effector u of the joint
## chooses a target angle on its axis inside the joint's range (servo_target). The error
## is the rotation that takes the limb from its current pose to the target pose, as a
## rotation vector in the joint frame (axis * angle). Unlike subtracting Euler angles,
## this stays correct when a joint is bent about several axes at once; for a one-axis
## joint it is simply target - angle. e0 = index of the joint's first effector.
func _servo_error(e0: int, pi: int, node: MorphNode, parent: CreaturePart) -> Vector3:
	var target := servo_target(e0, node)
	var current: Basis = joint_frames[pi].inverse() * parent.global_basis.orthonormalized().inverse() \
		* parts[pi].global_basis.orthonormalized()
	var q := (Basis.from_euler(target) * current.inverse()).get_rotation_quaternion()
	if q.w < 0.0:
		q = -q  # take the short way round
	var v := Vector3(q.x, q.y, q.z)
	var s := v.length()
	if s < 1e-6:
		return v * 2.0
	return v / s * (2.0 * atan2(s, q.w))


## The joint pose the brain currently asks for, as Euler angles in the joint frame
## (same convention as the joint-angle sensors and the limits). Each effector u of the
## joint chooses a target on its axis: a * SERVO_TARGET_RANGE * limit, where a is the
## muscle's activation (u after the activation lag). e0 = the joint's first effector.
func servo_target(e0: int, node: MorphNode) -> Vector3:
	var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
	var target := Vector3.ZERO
	for k in axes.size():
		target[axes[k]] = clampf(activation[e0 + k], -1.0, 1.0) * SERVO_TARGET_RANGE * node.joint_limits[k]
	return target


## Sims 4: "For each exposed moving surface, a viscous force resists the normal
## component of its velocity, proportional to its surface area and normal
## velocity magnitude."
func _apply_viscous_drag() -> void:
	var k: float = env.viscosity
	for b in parts:
		var basis: Basis = b.global_basis
		var lv: Vector3 = b.linear_velocity
		var av: Vector3 = b.angular_velocity
		var d: Vector3 = b.half * 2.0
		for ax in 3:
			var area: float = d[(ax + 1) % 3] * d[(ax + 2) % 3]
			for sgn in [1.0, -1.0]:
				var n: Vector3 = basis[ax] * sgn
				var r: Vector3 = n * b.half[ax]
				var vn: float = (lv + av.cross(r)).dot(n)
				if vn > 0.0:
					b.apply_force(-k * area * vn * n, r)


## Detect physics blow-ups (energy leaks would otherwise be exploited by evolution).
func check_validity() -> void:
	if not valid:
		return
	for i in parts.size():
		var b: CreaturePart = parts[i]
		var v: Vector3 = b.linear_velocity
		if not v.is_finite() or v.length() > MAX_SPEED or not b.global_position.is_finite():
			invalidate("blow-up (speed)")
			return
		if i > 0:
			var pa: Vector3 = parts[ph.parts[i].parent].global_transform * anchor_a[i]
			var pb: Vector3 = b.global_transform * anchor_b[i]
			if pa.distance_to(pb) > MAX_JOINT_GAP:
				invalidate("blow-up (joint)")
				return


func invalidate(reason: String) -> void:
	valid = false
	invalid_reason = reason
	for b in parts:
		b.freeze = true
