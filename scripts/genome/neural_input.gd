class_name NeuralInput
extends RefCounted

enum Src {
	CONSTANT,
	LOCAL_NEURON,
	LOCAL_SENSOR,
	PARENT_NEURON,
	PARENT_SENSOR,
	CHILD_NEURON,
	CHILD_SENSOR,
	GLOBAL_NEURON,
	PART_NEURON,
	PART_SENSOR,
}
const SRC_NAMES := ["const", "neuron", "sensor", "parent.neuron", "parent.sensor",
	"child.neuron", "child.sensor", "global", "part.neuron", "part.sensor"]

var src: int = Src.CONSTANT
var conn: int = 0
var index: int = 0
var weight: float = 1.0


func copy() -> NeuralInput:
	var n := NeuralInput.new()
	n.src = src
	n.conn = conn
	n.index = index
	n.weight = weight
	return n


func to_dict() -> Dictionary:
	return {"src": src, "conn": conn, "index": index, "weight": weight}


static func from_dict(d: Dictionary) -> NeuralInput:
	var n := NeuralInput.new()
	n.src = int(d.src)
	n.conn = int(d.conn)
	n.index = int(d.index)
	n.weight = float(d.weight)
	return n


func describe() -> String:
	match src:
		Src.CONSTANT:
			return "%.2f" % weight
		Src.CHILD_NEURON, Src.CHILD_SENSOR, Src.PART_NEURON, Src.PART_SENSOR:
			return "%.2f*%s[%d][%d]" % [weight, SRC_NAMES[src], conn, index]
		_:
			return "%.2f*%s[%d]" % [weight, SRC_NAMES[src], index]


static func random_for(genome, node_idx: int) -> NeuralInput:
	var n := NeuralInput.new()
	n.weight = GeneParams.randf_range(GeneParams.WEIGHT_MIN, GeneParams.WEIGHT_MAX)
	var options: Array[int] = [Src.CONSTANT]
	var n_glob: int = genome.global_neurons.size()
	if n_glob > 0:
		options.append(Src.GLOBAL_NEURON)
	if node_idx < 0:
		options.append_array([Src.PART_NEURON, Src.PART_SENSOR, Src.PART_SENSOR])
	else:
		var node = genome.nodes[node_idx]
		options.append_array([Src.LOCAL_SENSOR, Src.LOCAL_SENSOR, Src.PARENT_SENSOR])
		if node.neurons.size() > 0:
			options.append_array([Src.LOCAL_NEURON, Src.LOCAL_NEURON])
		options.append(Src.PARENT_NEURON)
		if node.connections.size() > 0:
			options.append_array([Src.CHILD_SENSOR, Src.CHILD_NEURON])
	n.src = options[GeneParams.rng.randi() % options.size()]
	match n.src:
		Src.LOCAL_NEURON:
			n.index = GeneParams.randi_range(0, genome.nodes[node_idx].neurons.size() - 1)
		Src.LOCAL_SENSOR, Src.PARENT_SENSOR:
			n.index = GeneParams.randi_range(0, GeneParams.SENSOR_SLOTS - 1)
		Src.PARENT_NEURON:
			n.index = GeneParams.randi_range(0, GeneParams.MAX_NEURONS_PER_NODE - 1)
		Src.CHILD_NEURON, Src.CHILD_SENSOR:
			var node = genome.nodes[node_idx]
			n.conn = GeneParams.randi_range(0, node.connections.size() - 1)
			var target = genome.nodes[node.connections[n.conn].to]
			if n.src == Src.CHILD_NEURON:
				if target.neurons.is_empty():
					n.src = Src.CHILD_SENSOR
					n.index = GeneParams.randi_range(0, GeneParams.SENSOR_SLOTS - 1)
				else:
					n.index = GeneParams.randi_range(0, target.neurons.size() - 1)
			else:
				n.index = GeneParams.randi_range(0, GeneParams.SENSOR_SLOTS - 1)
		Src.GLOBAL_NEURON:
			n.index = GeneParams.randi_range(0, n_glob - 1)
		Src.PART_NEURON:
			n.conn = GeneParams.randi_range(0, 3)
			n.index = GeneParams.randi_range(0, GeneParams.MAX_NEURONS_PER_NODE - 1)
		Src.PART_SENSOR:
			n.conn = GeneParams.randi_range(0, 3)
			n.index = GeneParams.randi_range(0, GeneParams.SENSOR_SLOTS - 1)
	return n
