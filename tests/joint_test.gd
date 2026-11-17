extends Node3D
## Sanity test: a root box with one child on a revolute joint driven by a constant
## maximal torque. The joint angle must stay inside its limit and the creature must
## not travel. Run: Godot --headless --path . res://tests/joint_test.tscn

var env: SimEnvironment
var cr: Creature
var steps := 0

func _ready() -> void:
	env = SimEnvironment.new()
	add_child(env)
	env.setup(SimEnvironment.Kind.LAND, false)
	var g := Genome.new()
	var root := MorphNode.new()
	root.dims = Vector3(0.6, 0.3, 0.6)
	var leg := MorphNode.new()
	leg.dims = Vector3(0.15, 0.15, 0.5)
	leg.joint_type = MorphNode.Joint.REVOLUTE
	leg.joint_limits = Vector3(0.5, 0.5, 0.5)
	var c := MorphConnection.new()
	c.to = 1
	c.face = 0
	root.connections.append(c)
	for n in [root, leg]:
		for k in 3:
			var e := NeuralInput.new()
			e.src = NeuralInput.Src.CONSTANT
			e.weight = 3.0
			n.effectors.append(e)
	g.nodes = [root, leg]
	if OS.get_cmdline_user_args().has("twist"):
		leg.joint_type = MorphNode.Joint.TWIST
	if OS.get_cmdline_user_args().has("spherical"):
		leg.joint_type = MorphNode.Joint.SPHERICAL
	var ph := PhenotypeBuilder.develop(g, 20)
	cr = Creature.new()
	add_child(cr)
	cr.position.y = 0.02 - Creature.rest_min_y(ph)
	cr.build(g, ph, env, 1)
	cr.effectors_enabled = true

func _physics_process(delta: float) -> void:
	cr.check_validity()
	cr.control_step(delta)
	steps += 1
	if steps % 60 == 0:
		print("t=%.0f angle(sensor0..2)=%.3f %.3f %.3f  com=%s valid=%s" % [steps/60.0,
			cr.brain.sensors[9], cr.brain.sensors[10], cr.brain.sensors[11], cr.center_of_mass(), cr.valid])
	if steps >= 600:
		get_tree().quit()
