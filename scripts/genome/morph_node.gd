class_name MorphNode
extends RefCounted

enum Joint { RIGID, REVOLUTE, TWIST, UNIVERSAL, BEND_TWIST, TWIST_BEND, SPHERICAL }
const JOINT_NAMES := ["rigid", "revolute", "twist", "universal", "bend-twist", "twist-bend", "spherical"]
const JOINT_AXES := [[], [0], [2], [0, 1], [0, 2], [2, 0], [0, 1, 2]]

var dims := Vector3(0.4, 0.3, 0.3)
var joint_type: int = Joint.REVOLUTE
var joint_limits := Vector3(0.8, 0.8, 0.8)
var recursive_limit: int = 1
var neurons: Array = []
var effectors: Array = []
var connections: Array = []


func dof_count() -> int:
	return JOINT_AXES[joint_type].size()


static func random_for(genome, node_idx: int) -> MorphNode:
	var n := MorphNode.new()
	n.dims = GeneParams.random_dims()
	n.joint_type = GeneParams.randi_range(1, Joint.size() - 1)
	n.joint_limits = Vector3(
		GeneParams.randf_range(0.3, 1.2), GeneParams.randf_range(0.3, 1.2), GeneParams.randf_range(0.3, 1.2))
	n.recursive_limit = GeneParams.randi_range(1, 3)
	return n


func randomize_brain(genome, node_idx: int) -> void:
	neurons.clear()
	for i in GeneParams.randi_range(0, 3):
		neurons.append(NeuronGene.random_for(genome, node_idx))
	effectors.clear()
	for i in 3:
		effectors.append(NeuralInput.random_for(genome, node_idx))


func copy() -> MorphNode:
	var n := MorphNode.new()
	n.dims = dims
	n.joint_type = joint_type
	n.joint_limits = joint_limits
	n.recursive_limit = recursive_limit
	for g in neurons:
		n.neurons.append(g.copy())
	for e in effectors:
		n.effectors.append(e.copy())
	for c in connections:
		n.connections.append(c.copy())
	return n


func to_dict() -> Dictionary:
	var ns := []
	for g in neurons:
		ns.append(g.to_dict())
	var es := []
	for e in effectors:
		es.append(e.to_dict())
	var cs := []
	for c in connections:
		cs.append(c.to_dict())
	return {"dims": [dims.x, dims.y, dims.z], "joint": JOINT_NAMES[joint_type],
		"limits": [joint_limits.x, joint_limits.y, joint_limits.z],
		"recursive_limit": recursive_limit, "neurons": ns, "effectors": es, "connections": cs}


static func from_dict(d: Dictionary) -> MorphNode:
	var n := MorphNode.new()
	n.dims = Vector3(d.dims[0], d.dims[1], d.dims[2])
	n.joint_type = maxi(0, JOINT_NAMES.find(d.joint))
	n.joint_limits = Vector3(d.limits[0], d.limits[1], d.limits[2])
	n.recursive_limit = int(d.recursive_limit)
	for g in d.neurons:
		n.neurons.append(NeuronGene.from_dict(g))
	for e in d.effectors:
		n.effectors.append(NeuralInput.from_dict(e))
	for c in d.connections:
		n.connections.append(MorphConnection.from_dict(c))
	return n
