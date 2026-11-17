class_name EvolutionManager
extends Node3D
## Runs the genetic algorithm of Sims (1994) section 6:
##  * a population of genotypes is grown into creatures and evaluated (distance travelled)
##  * the best `survival_ratio` survive and stay in the population
##  * survivors fill the remaining slots with offspring, the number of offspring
##    proportional to fitness
##  * each child is made 40% asexually (mutation), 30% by crossover, 30% by grafting
##
## Evaluation is done in batches: up to 30 creatures simulate at the same time,
## each on its own physics collision layer so they never touch each other.

signal generation_done(stats: Dictionary)
signal batch_started(done: int, total: int)

enum Phase { IDLE, SETTLE, TRIAL, REPLAY }

# --- Configuration ---------------------------------------------------------------
var population_size := 100
var survival_ratio := 0.2
var trial_time := 10.0          # simulated seconds per fitness test (Sims: ~10 s)
var settle_max := 3.0
var batch_size := 30            # <= 31 (one collision layer each)
var max_parts := 20             # Sims: creatures with too many parts are removed
var expected_mutations := 1.5   # average number of mutations per asexual child
var max_generations := 0        # 0 = run until stopped
var spacing := 5.0
var log_dir := ""

# --- State -----------------------------------------------------------------------
var env: SimEnvironment
var population: Array = []      # Array of Dictionary {genome, fitness, evaluated, parts, note}
var generation := 0
var history: Array = []         # one stats Dictionary per generation
var best_ever := {}
var phase: int = Phase.IDLE
var batch: Array = []           # Array of Dictionary {ind, creature, start, mark}
var t := 0.0
var _queue: Array = []
var _evaluated_this_gen := 0
var _to_evaluate_this_gen := 0
var _still_time := 0.0
var _reseed_rounds := 0
var _replay_genome: Genome
var _start_msec := 0
var _creature_root: Node3D


func _ready() -> void:
	_creature_root = Node3D.new()
	_creature_root.name = "Creatures"
	add_child(_creature_root)


func start(p_env: SimEnvironment, seed_value: int = -1) -> void:
	env = p_env
	if seed_value >= 0:
		GeneParams.rng.seed = seed_value
	else:
		GeneParams.rng.randomize()
	population.clear()
	history.clear()
	best_ever = {}
	generation = 0
	_reseed_rounds = 0
	_start_msec = Time.get_ticks_msec()
	for i in population_size:
		population.append(_individual(Genome.random()))
	if log_dir != "":
		DirAccess.make_dir_recursive_absolute(log_dir)
		var f := FileAccess.open(log_dir.path_join("evolution_log.csv"), FileAccess.WRITE)
		f.store_line("generation,best,mean,median,viable,best_parts,best_nodes,best_complexity,mean_complexity,elapsed_s")
	_begin_generation()


func _individual(g: Genome) -> Dictionary:
	return {"genome": g, "fitness": 0.0, "evaluated": false, "parts": 0, "note": ""}


func _begin_generation() -> void:
	_queue.clear()
	for i in population.size():
		if not population[i].evaluated:
			_queue.append(i)
	_to_evaluate_this_gen = _queue.size()
	_evaluated_this_gen = 0
	_next_batch()


func _clear_creatures() -> void:
	for c in _creature_root.get_children():
		_creature_root.remove_child(c)
		c.queue_free()


func _next_batch() -> void:
	_clear_creatures()
	batch.clear()
	# Keep pulling genomes until at least one viable creature is in the batch.
	while batch.is_empty():
		if _queue.is_empty():
			phase = Phase.IDLE
			_finish_generation()
			return
		var n := mini(batch_size, _queue.size())
		var cols := int(ceil(sqrt(float(n))))
		for k in n:
			var idx: int = _queue.pop_front()
			var ind: Dictionary = population[idx]
			var ph := PhenotypeBuilder.develop(ind.genome, max_parts)
			ind.parts = ph.parts.size()
			_evaluated_this_gen += 1
			if ph.overflow or ph.interpenetrating:
				# Viability check (Sims sec. 5): removed by giving them zero fitness.
				ind.fitness = 0.0
				ind.evaluated = true
				ind.note = "too many parts" if ph.overflow else "interpenetrating"
				continue
			var pos := Vector3((k % cols - (cols - 1) * 0.5) * spacing, 0.0, (k / cols - (cols - 1) * 0.5) * spacing)
			var cr := _spawn(ind.genome, ph, pos, 1 + batch.size())
			batch.append({"ind": idx, "creature": cr, "start": Vector3.ZERO, "mark": Vector3.ZERO})
	batch_started.emit(_evaluated_this_gen, _to_evaluate_this_gen)
	t = 0.0
	_still_time = 0.0
	if env.needs_settling:
		phase = Phase.SETTLE
		env.set_ground_friction(false)
	else:
		_start_trial()


func _spawn(g: Genome, ph, pos: Vector3, layer_bit: int) -> Creature:
	var cr := Creature.new()
	_creature_root.add_child(cr)
	var y := env.spawn_height()
	if env.has_ground:
		y -= Creature.rest_min_y(ph)
	cr.position = pos + Vector3(0, y, 0)
	cr.build(g, ph, env, layer_bit)
	return cr


func _start_trial() -> void:
	env.set_ground_friction(true)
	phase = Phase.TRIAL
	t = 0.0
	for b in batch:
		b.start = b.creature.center_of_mass()
		b.mark = b.start
		b.creature.effectors_enabled = true


func _physics_process(delta: float) -> void:
	match phase:
		Phase.SETTLE:
			# Sims 5.2: simulate with no friction and no effector forces until the
			# height of the centre of mass reaches a stable minimum.
			t += delta
			var max_v := 0.0
			for b in batch:
				var cr: Creature = b.creature
				cr.check_validity()
				cr.control_step(delta)
				if cr.valid:
					for p in cr.parts:
						max_v = maxf(max_v, absf(p.linear_velocity.y))
			_still_time = _still_time + delta if max_v < 0.05 else 0.0
			if (_still_time > 0.3 and t > 0.5) or t > settle_max:
				_start_trial()
		Phase.TRIAL:
			t += delta
			for b in batch:
				b.creature.check_validity()
				b.creature.control_step(delta)
			if t >= trial_time * 0.7 and t - delta < trial_time * 0.7:
				for b in batch:
					b.mark = b.creature.center_of_mass()
			if t >= trial_time:
				_end_batch()
		Phase.REPLAY:
			t += delta
			for b in batch:
				b.creature.check_validity()
				b.creature.control_step(delta)
				if t > 0.8 and not b.creature.effectors_enabled:
					env.set_ground_friction(true)
					b.creature.effectors_enabled = true
			if t > trial_time * 1.5:
				replay(_replay_genome)  # loop the replay


func _end_batch() -> void:
	for b in batch:
		var cr: Creature = b.creature
		var ind: Dictionary = population[b.ind]
		ind.evaluated = true
		if cr.valid:
			ind.fitness = env.fitness(b.start, b.mark, cr.center_of_mass())
			ind.note = ""
		else:
			ind.fitness = 0.0
			ind.note = cr.invalid_reason
	_next_batch()


func _finish_generation() -> void:
	phase = Phase.IDLE
	var n_surv := maxi(2, int(round(population_size * survival_ratio)))
	var positive := 0
	for ind in population:
		if ind.fitness > 1e-3:
			positive += 1
	# Sims: "If the initially generated population has fewer individuals with
	# positive fitness than the number that should survive, another round of seed
	# genotypes is generated to replace those with zero fitness."
	if generation == 0 and positive < n_surv and _reseed_rounds < 5:
		_reseed_rounds += 1
		for i in population.size():
			if population[i].fitness <= 1e-3:
				population[i] = _individual(Genome.random())
		_begin_generation()
		return
	population.sort_custom(func(a, b): return a.fitness > b.fitness)
	var stats := _stats()
	history.append(stats)
	if best_ever.is_empty() or population[0].fitness > best_ever.fitness:
		best_ever = {"genome": population[0].genome.copy(), "fitness": population[0].fitness, "generation": generation}
	_log(stats)
	generation_done.emit(stats)
	if max_generations > 0 and generation + 1 >= max_generations:
		return
	_reproduce(n_surv)
	generation += 1
	_begin_generation()


func _stats() -> Dictionary:
	var fits := []
	var viable := 0
	var comp := 0.0
	var notes := {}
	for ind in population:
		if ind.note != "":
			notes[ind.note] = notes.get(ind.note, 0) + 1
		fits.append(ind.fitness)
		comp += ind.genome.complexity()
		if ind.fitness > 1e-3:
			viable += 1
	var mean := 0.0
	for f in fits:
		mean += f
	mean /= fits.size()
	var sorted := fits.duplicate()
	sorted.sort()
	var best: Dictionary = population[0]
	return {"generation": generation, "best": best.fitness, "mean": mean,
		"median": sorted[sorted.size() / 2], "viable": viable, "best_parts": best.parts,
		"best_nodes": best.genome.nodes.size(), "best_complexity": best.genome.complexity(),
		"mean_complexity": comp / population.size(), "discarded": notes,
		"elapsed": (Time.get_ticks_msec() - _start_msec) / 1000.0}


func _log(s: Dictionary) -> void:
	if log_dir == "":
		return
	var f := FileAccess.open(log_dir.path_join("evolution_log.csv"), FileAccess.READ_WRITE)
	if f:
		f.seek_end()
		f.store_line("%d,%.4f,%.4f,%.4f,%d,%d,%d,%d,%.2f,%.1f" % [s.generation, s.best, s.mean, s.median,
			s.viable, s.best_parts, s.best_nodes, s.best_complexity, s.mean_complexity, s.elapsed])
	population[0].genome.save_json(log_dir.path_join("best_gen_%03d.json" % generation))
	best_ever.genome.save_json(log_dir.path_join("best_ever.json"))


## Sims 6: survivors are kept; their offspring fill the other slots, with the
## number of offspring proportional to fitness.
func _reproduce(n_surv: int) -> void:
	var survivors := population.slice(0, n_surv)
	var n_children := population_size - n_surv
	var total := 0.0
	for s in survivors:
		total += s.fitness
	var counts := []
	var remainders := []
	var assigned := 0
	for s in survivors:
		var share: float = (s.fitness / total) * n_children if total > 0.0 else float(n_children) / n_surv
		counts.append(int(floor(share)))
		remainders.append(share - floor(share))
		assigned += int(floor(share))
	while assigned < n_children:  # largest remainder
		var best_i := 0
		for i in remainders.size():
			if remainders[i] > remainders[best_i]:
				best_i = i
		counts[best_i] += 1
		remainders[best_i] = -1.0
		assigned += 1
	var next := []
	for s in survivors:
		next.append(s)  # survivors keep their measured fitness
	for i in survivors.size():
		for c in counts[i]:
			next.append(_individual(_make_child(survivors[i], survivors)))
	population = next


func _make_child(parent: Dictionary, survivors: Array) -> Genome:
	var r := GeneParams.rng.randf()
	var p1: Genome = parent.genome
	var child: Genome
	if r < 0.4 or survivors.size() < 2:
		child = p1.copy()
		Mutation.mutate(child, expected_mutations)
		child.origin = "asexual"
		child.parent_ids = [p1.id]
	else:
		var other: Dictionary = survivors[GeneParams.rng.randi() % survivors.size()]
		while is_same(other, parent):
			other = survivors[GeneParams.rng.randi() % survivors.size()]
		var p2: Genome = other.genome
		if r < 0.7:
			child = Mating.crossover(p1, p2)
			child.origin = "crossover"
		else:
			child = Mating.graft(p1, p2)
			child.origin = "graft"
		# "Offspring from matings are sometimes subjected to mutations afterwards,
		# but with reduced mutation frequencies."
		if GeneParams.chance(0.5):
			Mutation.mutate(child, expected_mutations * 0.5)
		child.parent_ids = [p1.id, p2.id]
		if child.nodes.size() > GeneParams.MAX_NODES:
			child = p1.copy()
			Mutation.mutate(child, expected_mutations)
			child.origin = "asexual"
			child.parent_ids = [p1.id]
	child.id = Genome.new_id()
	return child


# --- Viewing helpers ---------------------------------------------------------------

## Show one genome on its own (evolution is suspended until resume_evolution()).
func replay(g: Genome) -> void:
	if g == null:
		return
	if phase == Phase.SETTLE or phase == Phase.TRIAL:
		_abort_batch()
	_replay_genome = g
	_clear_creatures()
	batch.clear()
	var ph := PhenotypeBuilder.develop(g, max_parts)
	if ph.overflow:
		return
	var cr := _spawn(g, ph, Vector3.ZERO, 1)
	batch.append({"ind": -1, "creature": cr, "start": Vector3.ZERO, "mark": Vector3.ZERO})
	env.set_ground_friction(not env.needs_settling)
	t = 0.0
	phase = Phase.REPLAY
	if not env.needs_settling:
		cr.effectors_enabled = true


func resume_evolution() -> void:
	if phase == Phase.REPLAY:
		_clear_creatures()
		batch.clear()
		phase = Phase.IDLE
		_next_batch()


func is_replaying() -> bool:
	return phase == Phase.REPLAY


func _abort_batch() -> void:
	for i in range(batch.size() - 1, -1, -1):
		_queue.push_front(batch[i].ind)
		_evaluated_this_gen -= 1
	# also re-queue non-viable ones are already evaluated; nothing else to do
	batch.clear()


## Point the camera should look at: the creature that has travelled furthest.
func leader_position() -> Vector3:
	var best := Vector3.ZERO
	var best_d := -1.0
	for b in batch:
		var cr: Creature = b.creature
		if not is_instance_valid(cr) or not cr.valid:
			continue
		var c := cr.center_of_mass()
		var d: float = (c - b.start).length() if phase != Phase.SETTLE else 0.0
		if d > best_d:
			best_d = d
			best = c
	return best
