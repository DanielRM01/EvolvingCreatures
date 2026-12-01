extends Node3D
## Entry point. Two modes:
##  * interactive (default): pick an environment in the panel and watch evolution
##  * headless batch run, e.g.
##      Godot --headless --path <project> -- --run --env=water --pop=100 --gens=50 --seed=1
##    results go to user://runs/<env>_<time>/ (evolution_log.csv + best genomes)

var env: SimEnvironment
var manager: EvolutionManager
var hud: Hud
var cam: OrbitCamera
var speed := 4.0
var headless_run := false
var _last_status_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # so Space can un-pause
	var args := _parse_args()
	headless_run = args.has("run")
	if headless_run:
		_start_headless(args)
		return
	cam = OrbitCamera.new()
	add_child(cam)
	cam.target_provider = func(): return manager.leader_position() if manager else Vector3.ZERO
	hud = Hud.new()
	add_child(hud)
	hud.start_requested.connect(_start_run)
	hud.pause_toggled.connect(_toggle_pause)
	hud.speed_changed.connect(_set_speed)
	hud.replay_requested.connect(_toggle_replay)
	hud.save_requested.connect(_save_best)
	hud.load_requested.connect(_load_genome)
	hud.speed_slider.value = float(args.get("speed", speed))
	_set_speed(hud.speed_slider.value)
	var kind := SimEnvironment.Kind.WATER if str(args.get("env", "land")) == "water" else SimEnvironment.Kind.LAND
	if kind == SimEnvironment.Kind.WATER:
		hud.env_option.select(1)
	hud.sym_check.button_pressed = args.has("symmetry")
	_start_run(kind, int(args.get("pop", "100")), int(args.get("seed", "-1")), 10.0)
	if args.has("screenshot"):  # e.g. -- --screenshot=user://shot.png --shot_after=20
		await get_tree().create_timer(float(args.get("shot_after", "10")), true, false, true).timeout
		get_viewport().get_texture().get_image().save_png(str(args.screenshot))
		get_tree().quit()


func _parse_args() -> Dictionary:
	var d := {}
	for a in OS.get_cmdline_user_args():
		var s := a.trim_prefix("--")
		var kv := s.split("=", true, 1)
		d[kv[0]] = kv[1] if kv.size() > 1 else "true"
	return d


func _make_world(kind: int, visuals: bool) -> void:
	if manager:
		manager.queue_free()
	if env:
		env.queue_free()
	env = SimEnvironment.new()
	env.process_mode = Node.PROCESS_MODE_PAUSABLE
	env.name = "Environment"
	add_child(env)
	env.setup(kind, visuals)
	manager = EvolutionManager.new()
	manager.process_mode = Node.PROCESS_MODE_PAUSABLE
	manager.name = "Evolution"
	add_child(manager)


func _start_run(kind: int, pop: int, seed_value: int, trial_time: float) -> void:
	get_tree().paused = false
	if hud:
		hud.pause_btn.text = "Pause"
		hud.replay_btn.text = "Watch best"
	_make_world(kind, true)
	GeneParams.symmetry_enabled = hud.sym_check.button_pressed if hud else false
	manager.population_size = pop
	manager.trial_time = trial_time
	var env_name := ("land" if kind == SimEnvironment.Kind.LAND else "water") + ("_sym" if GeneParams.symmetry_enabled else "")
	manager.log_dir = "user://runs/%s_%s" % [env_name, Time.get_datetime_string_from_system().replace(":", "-")]
	manager.generation_done.connect(_on_generation_done)
	manager.start(env, seed_value)
	if cam:
		cam.follow = true


func _start_headless(args: Dictionary) -> void:
	var kind := SimEnvironment.Kind.WATER if str(args.get("env", "land")) == "water" else SimEnvironment.Kind.LAND
	_make_world(kind, false)
	GeneParams.symmetry_enabled = args.has("symmetry")
	manager.population_size = int(args.get("pop", "100"))
	manager.max_generations = int(args.get("gens", "30"))
	manager.trial_time = float(args.get("trial", "10"))
	manager.batch_size = mini(31, int(args.get("batch", "30")))
	var env_name := ("land" if kind == SimEnvironment.Kind.LAND else "water") + ("_sym" if GeneParams.symmetry_enabled else "")
	manager.log_dir = str(args.get("out", "user://runs/%s_%s" % [env_name, Time.get_datetime_string_from_system().replace(":", "-")]))
	manager.generation_done.connect(_on_generation_done)
	set_sim_speed(1000.0)  # as fast as the CPU allows
	print("Headless evolution: env=%s pop=%d gens=%d -> %s" % [env_name, manager.population_size,
		manager.max_generations, ProjectSettings.globalize_path(manager.log_dir)])
	manager.start(env, int(args.get("seed", "-1")))


func _on_generation_done(s: Dictionary) -> void:
	if headless_run:
		print("gen %3d  best %.3f  mean %.3f  median %.3f  viable %d  best_parts %d  (%.0fs)  discarded %s" % [
			s.generation, s.best, s.mean, s.median, s.viable, s.best_parts, s.elapsed, s.discarded])
		if manager.max_generations > 0 and s.generation + 1 >= manager.max_generations:
			print("done. best ever %.3f (gen %d)" % [manager.best_ever.fitness, manager.best_ever.generation])
			get_tree().quit()
		return
	hud.plot.set_history(manager.history)
	hud.genome_text.text = manager.population[0].genome.describe()


func _process(_delta: float) -> void:
	if headless_run or hud == null or manager == null:
		return
	var phase_names := ["idle", "settling", "evaluating", "replay"]
	var st := "Generation %d · %s" % [manager.generation, phase_names[manager.phase]]
	if manager.phase != EvolutionManager.Phase.REPLAY:
		st += " · %d/%d creatures" % [manager._evaluated_this_gen, manager._to_evaluate_this_gen]
	st += " · t=%.1fs" % manager.t
	if get_tree().paused:
		st += " · PAUSED"
	hud.status_label.text = st
	if not manager.history.is_empty():
		var s: Dictionary = manager.history[-1]
		hud.stats_label.text = "Last gen: best %.2f m · mean %.2f m · viable %d\nBest ever: %.2f m (gen %d)" % [
			s.best, s.mean, s.viable, manager.best_ever.fitness, manager.best_ever.generation]
	else:
		hud.stats_label.text = "Evaluating initial random population…"


func _unhandled_input(event: InputEvent) -> void:
	if headless_run:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				_toggle_pause()
			KEY_F:
				cam.follow = not cam.follow
			KEY_R:
				_toggle_replay()


func _toggle_pause() -> void:
	get_tree().paused = not get_tree().paused
	hud.pause_btn.text = "Resume" if get_tree().paused else "Pause"


func _set_speed(v: float) -> void:
	speed = v
	set_sim_speed(v)


## Speed up simulation without changing the physics time step: Godot scales the
## physics step by time_scale, so we raise the tick rate by the same factor and the
## simulated dt stays exactly 1/60 s (results are independent of the speed setting).
static func set_sim_speed(v: float) -> void:
	Engine.time_scale = v
	Engine.physics_ticks_per_second = int(60 * v)
	Engine.max_physics_steps_per_frame = clampi(int(ceil(v)) + 2, 8, 64)


func _toggle_replay() -> void:
	if manager.is_replaying():
		manager.resume_evolution()
		hud.replay_btn.text = "Watch best"
	elif not manager.best_ever.is_empty():
		manager.replay(manager.best_ever.genome)
		hud.replay_btn.text = "Back to evolution"
		cam.follow = true


func _save_best() -> void:
	if manager.best_ever.is_empty():
		return
	DirAccess.make_dir_recursive_absolute("user://saved_genomes")
	var p := "user://saved_genomes/best_%s.json" % Time.get_datetime_string_from_system().replace(":", "-")
	manager.best_ever.genome.save_json(p)
	hud.status_label.text = "Saved to " + ProjectSettings.globalize_path(p)


func _load_genome(path: String) -> void:
	var g := Genome.load_json(path)
	if g:
		manager.replay(g)
		hud.replay_btn.text = "Back to evolution"
		hud.genome_text.text = g.describe()
