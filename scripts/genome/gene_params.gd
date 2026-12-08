class_name GeneParams
extends RefCounted

static var rng := RandomNumberGenerator.new()

static var symmetry_enabled := false

const DIM_MIN := 0.12
const DIM_MAX := 2.0
const JOINT_LIMIT_MIN := 0.15
const JOINT_LIMIT_MAX := 1.5
const RECURSIVE_LIMIT_MIN := 1
const RECURSIVE_LIMIT_MAX := 4
const CONN_SCALE_MIN := 0.6
const CONN_SCALE_MAX := 1.4
const ORIENT_TILT_MAX := 0.8
const MAX_NODES := 10
const MAX_CONNECTIONS := 4
const MAX_NEURONS_PER_NODE := 6
const MAX_GLOBAL_NEURONS := 4

const WEIGHT_MIN := -3.0
const WEIGHT_MAX := 3.0
const SENSOR_SLOTS := 9
const PART_REF_MAX := 16


static func randf_range(a: float, b: float) -> float:
	return rng.randf_range(a, b)


static func randi_range(a: int, b: int) -> int:
	return rng.randi_range(a, b)


static func chance(p: float) -> bool:
	return rng.randf() < p


static func mutate_scalar(v: float, lo: float, hi: float, allow_negate := false) -> float:
	if allow_negate and rng.randf() < 0.1:
		v = -v
	else:
		var g := (rng.randf_range(-1, 1) + rng.randf_range(-1, 1) + rng.randf_range(-1, 1)) / 3.0
		var scale: float = maxf(absf(v), (hi - lo) * 0.05)
		v += g * scale
	return clampf(v, lo, hi)


static func random_dims() -> Vector3:
	return Vector3(rng.randf_range(DIM_MIN, 0.6), rng.randf_range(DIM_MIN, 0.6), rng.randf_range(DIM_MIN, 0.6))
