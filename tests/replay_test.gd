extends Node3D
## Replays a saved genome headless and prints its trajectory each second.
## Run: Godot --headless --path . res://tests/replay_test.tscn -- --genome=<path> [--env=water] [--noeff]
var env: SimEnvironment
var cr: Creature
var steps := 0
var args := {}

func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	env = SimEnvironment.new()
	add_child(env)
	env.setup(SimEnvironment.Kind.WATER if args.get("env", "land") == "water" else SimEnvironment.Kind.LAND, false)
	var g := Genome.load_json(args.genome)
	print(g.describe())
	var ph := PhenotypeBuilder.develop(g, 20)
	cr = Creature.new()
	add_child(cr)
	cr.position.y = env.spawn_height() - (Creature.rest_min_y(ph) if env.has_ground else 0.0)
	cr.build(g, ph, env, 1)
	print("mass %.2f kg, parts %d" % [cr.total_mass, cr.parts.size()])
	for i in cr.parts.size():
		print("  part %d dims %s mass %.2f maxtorque %.1f" % [i, ph.parts[i].dims, cr.parts[i].mass, cr.max_strength[i]])

func _physics_process(delta: float) -> void:
	cr.check_validity()
	cr.effectors_enabled = steps > 60 and not args.has("noeff")
	cr.control_step(delta)
	steps += 1
	if steps % 60 == 0:
		var maxw := 0.0
		for p in cr.parts: maxw = maxf(maxw, p.angular_velocity.length())
		print("t=%2d com=%s  root_v=%.2f  max_w=%.1f valid=%s" % [steps / 60, cr.center_of_mass(), cr.parts[0].linear_velocity.length(), maxw, cr.valid])
	if steps >= 60 * 12:
		get_tree().quit()
