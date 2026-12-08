class_name Creature
extends Node3D

const STRENGTH_K := 120.0
const DENSITY := 100.0
const MAX_SPEED := 30.0
const MAX_JOINT_GAP := 0.3
const JOINT_DAMPING := 0.02
const MAX_JOINT_SPEED := 8.0

enum MuscleMode { TORQUE, SERVO }
const MUSCLE_MODE := MuscleMode.SERVO
const SERVO_TARGET_RANGE := 0.9
const SERVO_RESPONSE_HZ := 3.0
const LIMIT_RESPONSE_HZ := 3.0
const LIMIT_STRENGTH_K := 5.0
const MOTOR_SIGN := -1.0
const MUSCLE_ACTIVATION_TIME := 0.05
const MUSCLE_FULL_ERROR := 0.25
const MUSCLE_MIN_STRENGTH := 0.05
var genome: Genome
var ph
var brain: Brain
var env
var parts: Array = []
var joint_frames: Array = []
var anchor_a := PackedVector3Array()
var anchor_b := PackedVector3Array()
var max_strength := PackedFloat32Array()
var joints: Array = []
var total_mass := 0.0
var valid := true
var invalid_reason := ""
var effectors_enabled := false
var activation := PackedFloat32Array()
var prev_xform: Array = []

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
			var tq: Vector3 = axis * _muscle_torque(brain.eff_out[e], ang, rel_w, lim, max_strength[pi])
			parts[pi].apply_torque(tq)
			parent.apply_torque(-tq)
	if env.viscosity > 0.0:
		_apply_viscous_drag(dt)


func _muscle_torque(u: float, ang: float, rel_w: float, lim: float, strength: float) -> float:
	if u * ang > 0.0:
		u *= clampf((lim - absf(ang)) / (0.3 * lim), 0.0, 1.0)
	if u * rel_w > 0.0:
		u *= clampf(1.0 - absf(rel_w) / MAX_JOINT_SPEED, 0.0, 1.0)
	return u * strength - JOINT_DAMPING * strength * rel_w


func _drive_motors() -> void:
	var S := GeneParams.SENSOR_SLOTS
	var e0 := 0
	for i in range(1, parts.size()):
		var node: MorphNode = genome.nodes[ph.parts[i].node]
		var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
		if axes.is_empty():
			continue
		while e0 < brain.eff_part.size() and brain.eff_part[e0] < i:
			e0 += 1
		var active := effectors_enabled and e0 < brain.eff_part.size() and brain.eff_part[e0] == i
		var limited := Vector3.ZERO
		var over := false
		for k in axes.size():
			var ang: float = brain.sensors[i * S + k]
			var lim: float = node.joint_limits[k]
			limited[axes[k]] = clampf(ang, -lim, lim)
			over = over or absf(ang) > lim
		var speed := Vector3.ZERO
		var torque := 0.0
		if over or active:
			var target := servo_target(e0, node) if active else limited
			var err := _pose_error(target, i, parts[ph.parts[i].parent])
			speed = err * TAU * (LIMIT_RESPONSE_HZ if over else SERVO_RESPONSE_HZ)
			if over:
				torque = LIMIT_STRENGTH_K * max_strength[i]
			else:
				torque = max_strength[i] * clampf(err.length() / MUSCLE_FULL_ERROR, MUSCLE_MIN_STRENGTH, 1.0)
			speed = speed.limit_length(MAX_JOINT_SPEED)
		var j: Generic6DOFJoint3D = joints[i]
		for k in axes.size():
			var ax: int = axes[k]
			j.set("angular_motor_%s/target_velocity" % "xyz"[ax], MOTOR_SIGN * speed[ax])
			j.set("angular_motor_%s/force_limit" % "xyz"[ax], torque)


func _pose_error(target: Vector3, pi: int, parent: CreaturePart) -> Vector3:
	var current: Basis = joint_frames[pi].inverse() * parent.global_basis.orthonormalized().inverse() \
		* parts[pi].global_basis.orthonormalized()
	var q := (current.inverse() * Basis.from_euler(target)).get_rotation_quaternion()
	if q.w < 0.0:
		q = -q
	var v := Vector3(q.x, q.y, q.z)
	var s := v.length()
	if s < 1e-6:
		return v * 2.0
	return v / s * (2.0 * atan2(s, q.w))


func servo_target(e0: int, node: MorphNode) -> Vector3:
	var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
	var target := Vector3.ZERO
	for k in axes.size():
		target[axes[k]] = clampf(activation[e0 + k], -1.0, 1.0) * SERVO_TARGET_RANGE * node.joint_limits[k]
	return target


func _apply_viscous_drag(dt: float) -> void:
	var k: float = env.viscosity
	var first := prev_xform.size() != parts.size()
	if first:
		prev_xform.resize(parts.size())
	for pi in parts.size():
		var b: CreaturePart = parts[pi]
		var xf: Transform3D = b.global_transform
		if not first:
			var pxf: Transform3D = prev_xform[pi]
			var basis := xf.basis.orthonormalized()
			var d: Vector3 = b.half * 2.0
			for ax in 3:
				var area: float = d[(ax + 1) % 3] * d[(ax + 2) % 3]
				for sgn in [1.0, -1.0]:
					var face := Vector3.ZERO
					face[ax] = sgn * b.half[ax]
					var n: Vector3 = basis[ax] * sgn
					var vn: float = (xf * face - pxf * face).dot(n) / dt
					if vn > 0.0:
						b.apply_force(-k * area * vn * n, xf * face - xf.origin)
		prev_xform[pi] = xf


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
