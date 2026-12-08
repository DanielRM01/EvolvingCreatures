class_name MorphConnection
extends RefCounted

var to: int = 0
var face: int = 0
var pos := Vector2.ZERO
var orientation := Vector3.ZERO
var scale: float = 1.0
var reflect: bool = false
var terminal_only: bool = false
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
	c.symmetric = bool(d.get("symmetric", false))
	return c
