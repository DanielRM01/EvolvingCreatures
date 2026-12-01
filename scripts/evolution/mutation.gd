class_name Mutation
extends RefCounted
## Mutation of nested directed graphs, following Sims (1994) section 6.1:
##  1. node parameters may be altered
##  2. a new random node is added (garbage-collected later if left unconnected)
##  3. connection parameters may be altered; connection pointers may be moved
##  4. new random connections are added / existing ones removed (morphology only)
##  5. unconnected elements are garbage collected
## Mutation frequencies are scaled inversely to the graph size so that on average
## `expected` mutations happen per genome. The outer (morphology) graph is mutated
## first, then the inner (neural) graphs, since legal neural sources depend on the
## outer topology.


static func mutate(g: Genome, expected: float = 1.5) -> void:
	var p: float = minf(1.0, expected / float(g.param_count()))
	var p_struct: float = minf(1.0, expected * 0.5 / float(g.nodes.size() + _conn_count(g)))
	_mutate_outer(g, p, p_struct)
	_mutate_inner(g, p)
	g.sanitize()


static func _conn_count(g: Genome) -> int:
	var c := 0
	for n in g.nodes:
		c += n.connections.size()
	return c


static func _mutate_outer(g: Genome, p: float, p_struct: float) -> void:
	# 1. Node parameters.
	for n: MorphNode in g.nodes:
		for a in 3:
			if GeneParams.chance(p):
				n.dims[a] = GeneParams.mutate_scalar(n.dims[a], GeneParams.DIM_MIN, GeneParams.DIM_MAX)
			if GeneParams.chance(p):
				n.joint_limits[a] = GeneParams.mutate_scalar(n.joint_limits[a], GeneParams.JOINT_LIMIT_MIN, GeneParams.JOINT_LIMIT_MAX)
		if GeneParams.chance(p):  # limited set of legal values -> pick at random
			n.joint_type = GeneParams.randi_range(0, MorphNode.Joint.size() - 1)
		if GeneParams.chance(p):
			n.recursive_limit = clampi(n.recursive_limit + (1 if GeneParams.chance(0.5) else -1),
				GeneParams.RECURSIVE_LIMIT_MIN, GeneParams.RECURSIVE_LIMIT_MAX)
	# 2. A new random node is always added; step 5 removes it if nothing points to it.
	if g.nodes.size() < GeneParams.MAX_NODES:
		var nn := MorphNode.random_for(g, g.nodes.size())
		g.nodes.append(nn)
		nn.randomize_brain(g, g.nodes.size() - 1)
	# 3. Connection parameters, and occasionally move the pointer.
	for n: MorphNode in g.nodes:
		for c: MorphConnection in n.connections:
			if GeneParams.chance(p):
				c.face = GeneParams.randi_range(0, 5)
			if GeneParams.chance(p):
				c.pos.x = GeneParams.mutate_scalar(c.pos.x, -1, 1, true)
			if GeneParams.chance(p):
				c.pos.y = GeneParams.mutate_scalar(c.pos.y, -1, 1, true)
			for a in 3:
				if GeneParams.chance(p):
					var lim: float = PI if a == 2 else GeneParams.ORIENT_TILT_MAX
					c.orientation[a] = GeneParams.mutate_scalar(c.orientation[a], -lim, lim, true)
			if GeneParams.chance(p):
				c.scale = GeneParams.mutate_scalar(c.scale, GeneParams.CONN_SCALE_MIN, GeneParams.CONN_SCALE_MAX)
			if GeneParams.chance(p):
				c.reflect = not c.reflect
			if GeneParams.chance(p):
				c.terminal_only = not c.terminal_only
			if GeneParams.symmetry_enabled and GeneParams.chance(p):
				c.symmetric = not c.symmetric
			if GeneParams.chance(p_struct):
				c.to = GeneParams.randi_range(0, g.nodes.size() - 1)
	# 4. Add / remove connections.
	for n: MorphNode in g.nodes:
		if n.connections.size() < GeneParams.MAX_CONNECTIONS and GeneParams.chance(p_struct):
			n.connections.append(MorphConnection.random(GeneParams.randi_range(0, g.nodes.size() - 1)))
		var keep := []
		for c in n.connections:
			if not GeneParams.chance(p_struct):
				keep.append(c)
		n.connections = keep
	# Keep the root growing something - a lone box cannot move.
	if g.nodes[0].connections.is_empty() and GeneParams.chance(0.5):
		g.nodes[0].connections.append(MorphConnection.random(GeneParams.randi_range(0, g.nodes.size() - 1)))
	# 5. Garbage collection.
	g.garbage_collect()


static func _mutate_inner(g: Genome, p: float) -> void:
	for i in g.nodes.size():
		var n: MorphNode = g.nodes[i]
		# 2. Add a new neuron (kept only if something ends up reading from it).
		var new_idx := -1
		if n.neurons.size() < GeneParams.MAX_NEURONS_PER_NODE:
			n.neurons.append(NeuronGene.random_for(g, i))
			new_idx = n.neurons.size() - 1
		for ng: NeuronGene in n.neurons:
			_mutate_neuron(g, ng, i, p)
		for k in n.effectors.size():
			_mutate_input(g, n.effectors, k, i, p)
		# 5. Garbage-collect the new neuron if it stayed unconnected.
		if new_idx >= 0 and not _neuron_referenced(g, i, new_idx):
			n.neurons.remove_at(new_idx)
	var new_g := -1
	if g.global_neurons.size() < GeneParams.MAX_GLOBAL_NEURONS:
		g.global_neurons.append(NeuronGene.random_for(g, -1))
		new_g = g.global_neurons.size() - 1
	for ng: NeuronGene in g.global_neurons:
		_mutate_neuron(g, ng, -1, p)
	if new_g >= 0 and not _global_referenced(g, new_g):
		g.global_neurons.remove_at(new_g)


static func _mutate_neuron(g: Genome, ng: NeuronGene, node_idx: int, p: float) -> void:
	if GeneParams.chance(p):
		ng.fn = GeneParams.rng.randi() % NeuronGene.Fn.size()
		ng.fit_inputs(g, node_idx)
	for k in ng.inputs.size():
		_mutate_input(g, ng.inputs, k, node_idx, p)


static func _mutate_input(g: Genome, arr: Array, k: int, node_idx: int, p: float) -> void:
	var inp: NeuralInput = arr[k]
	if GeneParams.chance(p):
		inp.weight = GeneParams.mutate_scalar(inp.weight, GeneParams.WEIGHT_MIN, GeneParams.WEIGHT_MAX, true)
	if GeneParams.chance(p):  # 3. move the pointer to a random (legal) source
		var w := inp.weight
		arr[k] = NeuralInput.random_for(g, node_idx)
		arr[k].weight = w


static func _uses(inp: NeuralInput, src: int, conn: int, idx: int) -> bool:
	return inp.src == src and inp.index == idx and (conn < 0 or inp.conn == conn)


static func _neuron_referenced(g: Genome, node_idx: int, idx: int) -> bool:
	for j in g.nodes.size():
		var n: MorphNode = g.nodes[j]
		var ins := n.effectors.duplicate()
		for ng in n.neurons:
			ins.append_array(ng.inputs)
		for inp: NeuralInput in ins:
			if j == node_idx and _uses(inp, NeuralInput.Src.LOCAL_NEURON, -1, idx):
				return true
			if inp.src == NeuralInput.Src.CHILD_NEURON and inp.index == idx \
					and inp.conn < n.connections.size() and n.connections[inp.conn].to == node_idx:
				return true
			if inp.src == NeuralInput.Src.PARENT_NEURON and inp.index == idx:
				for c in g.nodes[node_idx].connections:
					if c.to == j:
						return true
	for ng in g.global_neurons:
		for inp: NeuralInput in ng.inputs:
			if inp.src == NeuralInput.Src.PART_NEURON and inp.index == idx:
				return true
	return false


static func _global_referenced(g: Genome, idx: int) -> bool:
	var all := []
	for n in g.nodes:
		all.append_array(n.effectors)
		for ng in n.neurons:
			all.append_array(ng.inputs)
	for ng in g.global_neurons:
		all.append_array(ng.inputs)
	for inp: NeuralInput in all:
		if _uses(inp, NeuralInput.Src.GLOBAL_NEURON, -1, idx):
			return true
	return false
