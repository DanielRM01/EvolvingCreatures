class_name Brain
extends RefCounted
## Phenotype "brain": the nested neural graphs of every instanced part, wired
## together (Sims 1994, sections 3.2-3.4). Sensors -> neurons -> effectors.
##
## Every input is resolved to (kind, ref, weight):
##   kind 0 = constant (value = weight), 1 = neuron output[ref], 2 = sensor[ref].
## References that do not exist in this particular phenotype (e.g. a parent of the
## root, or a child that was not instanced) read as the constant 0.

const K_CONST := 0
const K_NEURON := 1
const K_SENSOR := 2
const SLOTS := GeneParams.SENSOR_SLOTS

var n_neurons := 0
var fn := PackedInt32Array()
var arity := PackedInt32Array()
var in_kind := PackedInt32Array()   # 3 per neuron
var in_ref := PackedInt32Array()
var in_w := PackedFloat32Array()
var out := PackedFloat32Array()
var nxt := PackedFloat32Array()
var st := PackedFloat32Array()      # per-neuron state (integrators, oscillators...)

var sensors := PackedFloat32Array() # SLOTS per part, written by the Creature
# Effectors: one per degree of freedom of every non-root part.
var eff_part := PackedInt32Array()
var eff_dof := PackedInt32Array()
var eff_kind := PackedInt32Array()
var eff_ref := PackedInt32Array()
var eff_w := PackedFloat32Array()
var eff_out := PackedFloat32Array()  # in [-1, 1]

var _neuron_base := PackedInt32Array()
var _global_base := 0


static func compile(genome: Genome, ph) -> Brain:
	var b := Brain.new()
	var parts: Array = ph.parts
	b.sensors.resize(parts.size() * SLOTS)
	var base := 0
	for p in parts:
		b._neuron_base.append(base)
		base += genome.nodes[p.node].neurons.size()
	b._global_base = base
	b.n_neurons = base + genome.global_neurons.size()
	b.out.resize(b.n_neurons)
	b.nxt.resize(b.n_neurons)
	b.st.resize(b.n_neurons)
	for pi in parts.size():
		for g in genome.nodes[parts[pi].node].neurons:
			b._add_neuron(g, genome, parts, pi)
	for g in genome.global_neurons:
		b._add_neuron(g, genome, parts, -1)
	for pi in range(1, parts.size()):
		var node: MorphNode = genome.nodes[parts[pi].node]
		for k in node.dof_count():
			var r := b._resolve(node.effectors[k], genome, parts, pi)
			r[2] *= b._mirror_sign(genome, parts, pi, k)
			b.eff_part.append(pi)
			b.eff_dof.append(k)
			b.eff_kind.append(r[0])
			b.eff_ref.append(r[1])
			b.eff_w.append(r[2])
	b.eff_out.resize(b.eff_part.size())
	return b


func _add_neuron(g: NeuronGene, genome: Genome, parts: Array, pi: int) -> void:
	fn.append(g.fn)
	arity.append(g.inputs.size())
	for k in 3:
		if k < g.inputs.size():
			var r := _resolve(g.inputs[k], genome, parts, pi)
			in_kind.append(r[0])
			in_ref.append(r[1])
			in_w.append(r[2])
		else:
			in_kind.append(K_CONST)
			in_ref.append(0)
			in_w.append(0.0)


func _neuron_ref(genome: Genome, parts: Array, part: int, idx: int) -> int:
	if part < 0 or part >= parts.size():
		return -1
	if idx >= genome.nodes[parts[part].node].neurons.size():
		return -1
	return _neuron_base[part] + idx


func _resolve(inp: NeuralInput, genome: Genome, parts: Array, pi: int) -> Array:
	var w := inp.weight
	var ref := -1
	var kind := K_NEURON
	match inp.src:
		NeuralInput.Src.CONSTANT:
			return [K_CONST, 0, w]
		NeuralInput.Src.LOCAL_NEURON:
			ref = _neuron_ref(genome, parts, pi, inp.index)
		NeuralInput.Src.LOCAL_SENSOR:
			kind = K_SENSOR
			ref = pi * SLOTS + inp.index if pi >= 0 else -1
		NeuralInput.Src.PARENT_NEURON:
			ref = _neuron_ref(genome, parts, parts[pi].parent, inp.index) if pi >= 0 else -1
		NeuralInput.Src.PARENT_SENSOR:
			kind = K_SENSOR
			var q: int = parts[pi].parent if pi >= 0 else -1
			ref = q * SLOTS + inp.index if q >= 0 else -1
		NeuralInput.Src.CHILD_NEURON:
			var q: int = parts[pi].children.get(inp.conn, -1) if pi >= 0 else -1
			ref = _neuron_ref(genome, parts, q, inp.index)
		NeuralInput.Src.CHILD_SENSOR:
			kind = K_SENSOR
			var q: int = parts[pi].children.get(inp.conn, -1) if pi >= 0 else -1
			ref = q * SLOTS + inp.index if q >= 0 else -1
		NeuralInput.Src.GLOBAL_NEURON:
			ref = _global_base + inp.index if inp.index < genome.global_neurons.size() else -1
		NeuralInput.Src.PART_NEURON:
			ref = _neuron_ref(genome, parts, inp.conn, inp.index)
		NeuralInput.Src.PART_SENSOR:
			kind = K_SENSOR
			ref = inp.conn * SLOTS + inp.index if inp.conn < parts.size() else -1
	if ref < 0:
		return [K_CONST, 0, 0.0]
	if kind == K_SENSOR:
		w *= _mirror_sign(genome, parts, ref / SLOTS, ref % SLOTS)
	return [kind, ref, w]


## Twins of a symmetric gene must move as mirror images of the original. Mirroring
## a pose keeps the bend about the joint's X axis but reverses rotations about Y
## (bend) and Z (twist). So for twin parts the joint-angle sensors and the muscle
## commands on Y/Z degrees of freedom change sign: the twin's brain sees a mirrored
## world and produces mirrored motion, in sync with the original.
func _mirror_sign(genome: Genome, parts: Array, part: int, dof: int) -> float:
	if part < 0 or part >= parts.size() or not parts[part].twin or dof > 2:
		return 1.0
	var axes: Array = MorphNode.JOINT_AXES[genome.nodes[parts[part].node].joint_type]
	if dof >= axes.size() or axes[dof] == 0:
		return 1.0
	return -1.0


func _val(kind: int, ref: int, w: float) -> float:
	if kind == K_CONST:
		return w
	if kind == K_NEURON:
		return w * out[ref]
	return w * sensors[ref]


## One brain time step. Sims runs two brain steps per physics step.
func step(dt: float) -> void:
	for i in n_neurons:
		var j := i * 3
		var a := _val(in_kind[j], in_ref[j], in_w[j])
		var b := _val(in_kind[j + 1], in_ref[j + 1], in_w[j + 1]) if arity[i] > 1 else 0.0
		var c := _val(in_kind[j + 2], in_ref[j + 2], in_w[j + 2]) if arity[i] > 2 else 0.0
		var v := 0.0
		match fn[i]:
			NeuronGene.Fn.SUM: v = a + b
			NeuronGene.Fn.PRODUCT: v = a * b
			NeuronGene.Fn.DIVIDE: v = a / (b if absf(b) > 1e-3 else (1e-3 if b >= 0.0 else -1e-3))
			NeuronGene.Fn.SUM_THRESHOLD: v = 1.0 if a + b > c else -1.0
			NeuronGene.Fn.GREATER_THAN: v = 1.0 if a > b else -1.0
			NeuronGene.Fn.SIGN_OF: v = 1.0 if a >= 0.0 else -1.0
			NeuronGene.Fn.MIN: v = minf(a, b)
			NeuronGene.Fn.MAX: v = maxf(a, b)
			NeuronGene.Fn.ABS: v = absf(a)
			NeuronGene.Fn.IF: v = b if a > 0.0 else c
			NeuronGene.Fn.INTERPOLATE: v = lerpf(b, c, clampf((a + 1.0) * 0.5, 0.0, 1.0))
			NeuronGene.Fn.SIN: v = sin(a)
			NeuronGene.Fn.COS: v = cos(a)
			NeuronGene.Fn.ATAN: v = atan(a)
			NeuronGene.Fn.LOG: v = log(absf(a) + 1e-3)
			NeuronGene.Fn.EXPT: v = exp(clampf(a, -5.0, 2.3))
			NeuronGene.Fn.SIGMOID: v = 2.0 / (1.0 + exp(-clampf(a, -20.0, 20.0))) - 1.0
			NeuronGene.Fn.INTEGRATE:
				st[i] = clampf(st[i] + a * dt, -5.0, 5.0)
				v = st[i]
			NeuronGene.Fn.DIFFERENTIATE:
				v = (a - st[i]) / dt
				st[i] = a
			NeuronGene.Fn.SMOOTH:
				st[i] += (a - st[i]) * clampf((absf(b) + 0.1) * dt * 5.0, 0.0, 1.0)
				v = st[i]
			NeuronGene.Fn.MEMORY:
				if b > 0.0:
					st[i] = a
				v = st[i]
			NeuronGene.Fn.OSC_WAVE:
				st[i] = fmod(st[i] + dt * (0.3 + minf(absf(a), 3.0)), 1.0)
				v = sin(TAU * st[i])
			NeuronGene.Fn.OSC_SAW:
				st[i] = fmod(st[i] + dt * (0.3 + minf(absf(a), 3.0)), 1.0)
				v = 2.0 * st[i] - 1.0
		if is_nan(v) or is_inf(v):
			v = 0.0
		nxt[i] = clampf(v, -10.0, 10.0)
	var tmp := out
	out = nxt
	nxt = tmp
	for e in eff_kind.size():
		eff_out[e] = clampf(_val(eff_kind[e], eff_ref[e], eff_w[e]), -1.0, 1.0)


func neuron_count() -> int:
	return n_neurons
