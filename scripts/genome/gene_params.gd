class_name GeneParams
extends RefCounted
## Legal bounds for every gene plus the shared random number generator and the
## scalar-mutation rule from Sims (1994), section 6.1, step 1.

static var rng := RandomNumberGenerator.new()

## SYMMETRY SWITCH. false = Sims (1994): no symmetric gene is ever created or
## mutated, and runs are identical to before. true = new connections may carry the
## `symmetric` gene and mutation can flip it (see MorphConnection.symmetric).
static var symmetry_enabled := false

# --- Morphology (outer graph) -------------------------------------------------
const DIM_MIN := 0.12          # box side length bounds (metres)
const DIM_MAX := 2.0
const JOINT_LIMIT_MIN := 0.15  # radians, per degree of freedom (+/- limit)
const JOINT_LIMIT_MAX := 1.5
const RECURSIVE_LIMIT_MIN := 1
const RECURSIVE_LIMIT_MAX := 4
const CONN_SCALE_MIN := 0.6    # scale applied to a child sub-tree
const CONN_SCALE_MAX := 1.4
const ORIENT_TILT_MAX := 0.8   # max pitch/yaw of a child relative to the face normal
const MAX_NODES := 10          # genotype size caps (keeps graphs bounded)
const MAX_CONNECTIONS := 4
const MAX_NEURONS_PER_NODE := 6
const MAX_GLOBAL_NEURONS := 4

# --- Brain (inner graphs) -----------------------------------------------------
const WEIGHT_MIN := -3.0
const WEIGHT_MAX := 3.0
const SENSOR_SLOTS := 9        # per part: 3 joint-angle slots + 6 contact faces
const PART_REF_MAX := 16       # global neurons may read from part instance 0..15


static func randf_range(a: float, b: float) -> float:
	return rng.randf_range(a, b)


static func randi_range(a: int, b: int) -> int:
	return rng.randi_range(a, b)


static func chance(p: float) -> bool:
	return rng.randf() < p


## Sims: "Scalar values are mutated by adding several random numbers to them for
## a Gaussian-like distribution so small adjustments are more likely than drastic
## ones. The scale of an adjustment is relative to the original value ... A scalar
## can also be negated. After a mutation occurs, values are clamped to their legal
## bounds."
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
