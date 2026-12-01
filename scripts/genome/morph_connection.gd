class_name MorphConnection
extends RefCounted
## A directed edge of the morphology graph (Sims 1994, section 2):
## "The placement of a child part relative to its parent is decomposed into
## position, orientation, scale, and reflection, so each can be mutated
## independently. The position of attachment is constrained to be on the surface
## of the parent part ... A terminal-only flag can cause a connection to be applied
## only when the recursive limit is reached."

var to: int = 0                       # index of the child node in Genome.nodes
var face: int = 0                     # 0:+X 1:-X 2:+Y 3:-Y 4:+Z 5:-Z of the parent box
var pos := Vector2.ZERO               # position on that face, each in [-1, 1]
var orientation := Vector3.ZERO       # euler (pitch, yaw, roll) relative to the face normal
var scale: float = 1.0                # applied to the whole child sub-tree
var reflect: bool = false             # mirror the attachment across the parent's local X
var terminal_only: bool = false
## Our addition (not in Sims): grow the child twice, once as written and once as a
## mirror image across the parent's local YZ-plane. One gene -> a mirrored pair of
## limbs that always mutate together. Only used when GeneParams.symmetry_enabled.
var symmetric: bool = false


static func random(to_idx: int) -> MorphConnection:
	var c := MorphConnection.new()
	c.to = to_idx
	c.face = GeneParams.randi_range(0, 5)
	c.pos = Vector2(GeneParams.randf_range(-1, 1), GeneParams.randf_range(-1, 1))
	c.orientation = Vector3(
		GeneParams.randf_range(-GeneParams.ORIENT_TILT_MAX, GeneParams.ORIENT_TILT_MAX),
		GeneParams.randf_range(-GeneParams.ORIENT_TILT_MAX, GeneParams.ORIENT_TILT_MAX),
		GeneParams.randf_range(-PI, PI))
	c.scale = GeneParams.randf_range(0.8, 1.2)
	c.reflect = GeneParams.chance(0.3)
	c.terminal_only = GeneParams.chance(0.15)
	# Short-circuit: with the switch off no random number is drawn, so Sims-mode
	# runs with the same seed stay exactly as before.
	c.symmetric = GeneParams.symmetry_enabled and GeneParams.chance(0.5)
	return c


func copy() -> MorphConnection:
	var c := MorphConnection.new()
	c.to = to
	c.face = face
	c.pos = pos
	c.orientation = orientation
	c.scale = scale
	c.reflect = reflect
	c.terminal_only = terminal_only
	c.symmetric = symmetric
	return c


func to_dict() -> Dictionary:
	return {"to": to, "face": face, "pos": [pos.x, pos.y],
		"orientation": [orientation.x, orientation.y, orientation.z],
		"scale": scale, "reflect": reflect, "terminal_only": terminal_only,
		"symmetric": symmetric}


static func from_dict(d: Dictionary) -> MorphConnection:
	var c := MorphConnection.new()
	c.to = int(d.to)
	c.face = int(d.face)
	c.pos = Vector2(d.pos[0], d.pos[1])
	c.orientation = Vector3(d.orientation[0], d.orientation[1], d.orientation[2])
	c.scale = float(d.scale)
	c.reflect = bool(d.reflect)
	c.terminal_only = bool(d.terminal_only)
	c.symmetric = bool(d.get("symmetric", false))  # older saved genomes have no such key
	return c
