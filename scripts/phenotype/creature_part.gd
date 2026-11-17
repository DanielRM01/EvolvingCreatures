class_name CreaturePart
extends RigidBody3D
## One rigid box of a creature. Records per-face contact for the contact sensors
## (Sims 3.1: "contact sensors are made available for each face of each part ...
## activate (1.0) if a contact is made, and negatively activate (-1.0) if not").

var half := Vector3.ONE * 0.5
var track_contacts := false
var contacts := PackedFloat32Array([-1, -1, -1, -1, -1, -1])
var part_index := 0
var node_index := 0


func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	if not track_contacts:
		return
	for f in 6:
		contacts[f] = -1.0
	var inv := state.transform.affine_inverse()
	for i in state.get_contact_count():
		var lp: Vector3 = inv * state.get_contact_local_position(i)  # returned in global space
		var rel := Vector3(lp.x / half.x, lp.y / half.y, lp.z / half.z)
		var ax := 0
		if absf(rel.y) > absf(rel[ax]):
			ax = 1
		if absf(rel.z) > absf(rel[ax]):
			ax = 2
		contacts[ax * 2 + (0 if rel[ax] >= 0.0 else 1)] = 1.0
