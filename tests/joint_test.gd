extends Node3D
## Sanity test: a root box with one child on a revolute joint whose effectors get a
## constant maximal input. The joint angle must stay inside its limit and the creature
## must not travel. With SERVO muscles the limb must also settle on its target angle
## (u * SERVO_TARGET_RANGE * limit): each line prints target vs angle per joint DOF.
## Run: Godot --headless --path . res://tests/joint_test.tscn [-- twist | spherical]

var env: SimEnvironment
var cr: Creature
var steps := 0
var leg_e0 := -1      # the leg's first effector
var worst_err := 0.0  # largest |target - angle| over the last second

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
	leg_e0 = cr.brain.eff_part.find(1)

func _physics_process(delta: float) -> void:
	cr.check_validity()
	cr.control_step(delta)
	steps += 1
	var node: MorphNode = cr.genome.nodes[cr.ph.parts[1].node]
	var axes: Array = MorphNode.JOINT_AXES[node.joint_type]
	var servo := Creature.MUSCLE_MODE == Creature.MuscleMode.SERVO
	var target: Vector3 = cr.servo_target(leg_e0, node) if servo else Vector3.ZERO
	var S := GeneParams.SENSOR_SLOTS
	var line := ""
	for k in 3:
		var ang: float = cr.brain.sensors[S + k]
		if k < axes.size():
			if servo:
				line += "  dof%d target=%+.3f angle=%+.3f" % [k, target[axes[k]], ang]
				if steps > 540:
					worst_err = maxf(worst_err, absf(target[axes[k]] - ang))
			else:
				line += "  dof%d angle=%+.3f" % [k, ang]
	if steps % 60 == 0:
		print("t=%2.0f%s  com=%s valid=%s" % [steps/60.0, line, cr.center_of_mass(), cr.valid])
	if steps >= 600:
		if servo:
			print("max |target - angle| over the last second: %.3f rad" % worst_err)
		get_tree().quit()
