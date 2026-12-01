class_name Genome
extends RefCounted
## The genotype: a (possibly recurrent) directed graph of MorphNodes whose root is
## nodes[0], each node holding its own neural sub-graph, plus a set of global
## neurons "not associated with a specific part, copied only once into the
## phenotype" (Sims 1994, sections 2-3).

var nodes: Array = []           # Array of MorphNode; nodes[0] is the root
var global_neurons: Array = []  # Array of NeuronGene
var id: int = 0                 # bookkeeping only
var parent_ids: Array = []
var origin: String = "random"   # random | asexual | crossover | graft

static var _next_id: int = 1


static func new_id() -> int:
	_next_id += 1
	return _next_id - 1


## Random genotype "from scratch": random sets of nodes and connections (Sims sec. 6).
static func random() -> Genome:
	var g := Genome.new()
	g.id = new_id()
	var n_nodes := GeneParams.randi_range(1, 4)
	for i in n_nodes:
		g.nodes.append(MorphNode.random_for(g, i))
	var root: MorphNode = g.nodes[0]
	root.dims = Vector3(GeneParams.randf_range(0.3, 1.8), GeneParams.randf_range(0.2, 1.5), GeneParams.randf_range(0.3, 1.8))
	for i in n_nodes:
		var n_conn := GeneParams.randi_range(1, 3) if i == 0 else GeneParams.randi_range(0, 2)
		for k in n_conn:
			var to := GeneParams.randi_range(1, n_nodes - 1) if n_nodes > 1 else 0
			if i > 0 and GeneParams.chance(0.5):
				to = GeneParams.randi_range(0, n_nodes - 1)
			g.nodes[i].connections.append(MorphConnection.random(to))
	g.garbage_collect()
	for i in GeneParams.randi_range(0, 2):
		g.global_neurons.append(NeuronGene.new())  # placeholder so indices exist
	for i in g.nodes.size():
		g.nodes[i].randomize_brain(g, i)
	for i in g.global_neurons.size():
		g.global_neurons[i] = NeuronGene.random_for(g, -1)
	g.sanitize()
	return g


func copy() -> Genome:
	var g := Genome.new()
	g.id = id
	g.parent_ids = parent_ids.duplicate()
	g.origin = origin
	for n in nodes:
		g.nodes.append(n.copy())
	for n in global_neurons:
		g.global_neurons.append(n.copy())
	return g


## Number of mutable parameters - used to scale mutation frequencies inversely to
## graph size so that on average a fixed number of mutations happen (Sims 6.1).
func param_count() -> int:
	var c := 0
	for n in nodes:
		c += 3 + 1 + 3 + 1          # dims, joint type, limits, recursive limit
		c += 3 * 2                  # effector source + weight
		c += n.connections.size() * (8 if GeneParams.symmetry_enabled else 7)
		for g in n.neurons:
			c += 1 + g.inputs.size() * 2
	for g in global_neurons:
		c += 1 + g.inputs.size() * 2
	return maxi(c, 1)


## Remove morph nodes that cannot be reached from the root (Sims 6.1, step 5).
## Node order is preserved so crossover alignment stays meaningful.
func garbage_collect() -> void:
	var reachable := {0: true}
	var stack := [0]
	while not stack.is_empty():
		var i: int = stack.pop_back()
		for c in nodes[i].connections:
			if c.to < nodes.size() and not reachable.has(c.to):
				reachable[c.to] = true
				stack.append(c.to)
	if reachable.size() == nodes.size():
		return
	var remap := {}
	var kept := []
	for i in nodes.size():
		if reachable.has(i):
			remap[i] = kept.size()
			kept.append(nodes[i])
	for n in kept:
		var conns := []
		for c in n.connections:
			if remap.has(c.to):
				c.to = remap[c.to]
				conns.append(c)
		n.connections = conns
	nodes = kept


## Repair any references made illegal by mating or mutation. Sims: "If the copied
## connections now point out of bounds ... they are randomly reassigned."
func sanitize() -> void:
	for i in nodes.size():
		var n: MorphNode = nodes[i]
		for c in n.connections:
			if c.to < 0 or c.to >= nodes.size():
				c.to = GeneParams.randi_range(0, nodes.size() - 1)
		while n.connections.size() > GeneParams.MAX_CONNECTIONS:
			n.connections.pop_back()
		while n.neurons.size() > GeneParams.MAX_NEURONS_PER_NODE:
			n.neurons.pop_back()
		while n.effectors.size() < 3:
			n.effectors.append(NeuralInput.random_for(self, i))
		for g in n.neurons:
			g.fit_inputs(self, i)
			for k in g.inputs.size():
				if not _input_legal(g.inputs[k], i):
					g.inputs[k] = NeuralInput.random_for(self, i)
		for k in n.effectors.size():
			if not _input_legal(n.effectors[k], i):
				n.effectors[k] = NeuralInput.random_for(self, i)
	while global_neurons.size() > GeneParams.MAX_GLOBAL_NEURONS:
		global_neurons.pop_back()
	for g in global_neurons:
		g.fit_inputs(self, -1)
		for k in g.inputs.size():
			if not _input_legal(g.inputs[k], -1):
				g.inputs[k] = NeuralInput.random_for(self, -1)


func _input_legal(inp: NeuralInput, node_idx: int) -> bool:
	match inp.src:
		NeuralInput.Src.CONSTANT:
			return true
		NeuralInput.Src.GLOBAL_NEURON:
			return inp.index < global_neurons.size()
		NeuralInput.Src.PART_NEURON, NeuralInput.Src.PART_SENSOR:
			return node_idx < 0
	if node_idx < 0:
		return false
	var n: MorphNode = nodes[node_idx]
	match inp.src:
		NeuralInput.Src.LOCAL_NEURON:
			return inp.index < n.neurons.size()
		NeuralInput.Src.LOCAL_SENSOR, NeuralInput.Src.PARENT_SENSOR:
			return inp.index < GeneParams.SENSOR_SLOTS
		NeuralInput.Src.PARENT_NEURON:
			return inp.index < GeneParams.MAX_NEURONS_PER_NODE
		NeuralInput.Src.CHILD_NEURON:
			return inp.conn < n.connections.size() and inp.index < nodes[n.connections[inp.conn].to].neurons.size()
		NeuralInput.Src.CHILD_SENSOR:
			return inp.conn < n.connections.size() and inp.index < GeneParams.SENSOR_SLOTS
	return false


func complexity() -> int:
	var c := nodes.size()
	for n in nodes:
		c += n.neurons.size() + n.connections.size()
	return c + global_neurons.size()


# --- Serialisation --------------------------------------------------------------

func to_dict() -> Dictionary:
	var ns := []
	for n in nodes:
		ns.append(n.to_dict())
	var gs := []
	for g in global_neurons:
		gs.append(g.to_dict())
	return {"id": id, "origin": origin, "parents": parent_ids, "nodes": ns, "global_neurons": gs}


static func from_dict(d: Dictionary) -> Genome:
	var g := Genome.new()
	g.id = int(d.get("id", 0))
	g.origin = str(d.get("origin", "loaded"))
	for n in d.nodes:
		g.nodes.append(MorphNode.from_dict(n))
	for n in d.global_neurons:
		g.global_neurons.append(NeuronGene.from_dict(n))
	g.sanitize()
	return g


func save_json(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict(), "  "))


static func load_json(path: String) -> Genome:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var d = JSON.parse_string(f.get_as_text())
	return Genome.from_dict(d) if d is Dictionary else null


## Human-readable listing of the graph (handy for the report).
func describe() -> String:
	var s := "Genome #%d (%s) - %d nodes\n" % [id, origin, nodes.size()]
	for i in nodes.size():
		var n: MorphNode = nodes[i]
		s += "N%d box(%.2f,%.2f,%.2f) %s rec=%d\n" % [i, n.dims.x, n.dims.y, n.dims.z,
			MorphNode.JOINT_NAMES[n.joint_type], n.recursive_limit]
		for c in n.connections:
			s += "   -> N%d face%d scale%.2f%s%s%s\n" % [c.to, c.face, c.scale,
				" reflect" if c.reflect else "", " terminal" if c.terminal_only else "",
				" symmetric" if c.symmetric else ""]
		for k in n.neurons.size():
			s += "   n%d = %s\n" % [k, n.neurons[k].describe()]
		for k in n.dof_count():
			s += "   E%d <- %s\n" % [k, n.effectors[k].describe()]
	for k in global_neurons.size():
		s += "G%d = %s\n" % [k, global_neurons[k].describe()]
	return s
