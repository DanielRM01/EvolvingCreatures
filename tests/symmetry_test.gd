extends Node3D
## Symmetric-gene check: a body with ONE leg gene marked symmetric, driven by two
## different oscillators (one per joint axis). The twin must move as an exact mirror
## image: same bend angle about X, opposite angle about Y/Z, and the body must not
## drift sideways. Run: Godot --headless --path . res://tests/symmetry_test.tscn [-- --joint=universal|spherical|twist|revolute]
var cr: Creature
var env: SimEnvironment
var steps := 0
var start := Vector3.ZERO
var max_err := 0.0
var max_ang := 0.0

func _ready() -> void:
	var joint := "universal"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--joint="): joint = a.trim_prefix("--joint=")
	GeneParams.symmetry_enabled = true
	var g := Genome.new()
	var body := MorphNode.new(); body.dims = Vector3(0.7, 0.25, 0.5)
	var leg := MorphNode.new(); leg.dims = Vector3(0.14, 0.14, 0.45)
	leg.joint_type = MorphNode.JOINT_NAMES.find(joint)
	leg.joint_limits = Vector3(0.8, 0.8, 0.8)
	var c := MorphConnection.new(); c.to = 1; c.face = 0; c.pos = Vector2(-0.4, 0.3); c.orientation = Vector3(0.3, 0.2, 0.0)
	c.symmetric = true
	body.connections = [c]
	for k in 2:  # two oscillators with different speeds
		var n := NeuronGene.new(); n.fn = NeuronGene.Fn.OSC_WAVE
		var i := NeuralInput.new(); i.weight = 0.4 + 0.9 * k
		n.inputs = [i]; leg.neurons.append(n)
	for k in 3:
		var e := NeuralInput.new(); e.src = NeuralInput.Src.LOCAL_NEURON; e.index = k % 2; e.weight = 1.0
		leg.effectors.append(e)
		body.effectors.append(NeuralInput.new())
	g.nodes = [body, leg]
	var ph := PhenotypeBuilder.develop(g, 20)
	print("parts=%d (expect 3)  twin flags=%s" % [ph.parts.size(), ph.parts.map(func(p): return p.twin)])
	env = SimEnvironment.new(); add_child(env); env.setup(SimEnvironment.Kind.WATER, false)  # no gravity: only the legs act
	cr = Creature.new(); add_child(cr); cr.position.y = 3.0
	cr.build(g, ph, env, 1)
	cr.effectors_enabled = true
	start = cr.center_of_mass()

func _physics_process(delta: float) -> void:
	cr.check_validity(); cr.control_step(delta); steps += 1
	var S := GeneParams.SENSOR_SLOTS
	var axes: Array = MorphNode.JOINT_AXES[cr.genome.nodes[1].joint_type]
	for k in axes.size():
		var a: float = cr.brain.sensors[1 * S + k]        # original leg (raw angle)
		var b: float = cr.brain.sensors[2 * S + k]        # twin leg (raw angle)
		var expect: float = a if axes[k] == 0 else -a    # mirror: same about X, opposite about Y/Z
		max_err = maxf(max_err, absf(b - expect))
		max_ang = maxf(max_ang, absf(a))
	if steps == 600:
		var root_x: Vector3 = cr.parts[0].global_basis.x
		var drift := (cr.center_of_mass() - start).dot(root_x)
		print("joint=%s  max angle %.2f rad  max mirror error %.4f rad  sideways drift %.4f m  valid=%s" % [
			MorphNode.JOINT_NAMES[cr.genome.nodes[1].joint_type], max_ang, max_err, drift, cr.valid])
		get_tree().quit()
