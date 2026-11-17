class_name NeuronGene
extends RefCounted
## A neuron in the genotype. Sims (1994) section 3.2: neurons can perform diverse
## functions; the number of inputs depends on the function and is at most three.

enum Fn {
	SUM, PRODUCT, DIVIDE, SUM_THRESHOLD, GREATER_THAN, SIGN_OF, MIN, MAX, ABS, IF,
	INTERPOLATE, SIN, COS, ATAN, LOG, EXPT, SIGMOID, INTEGRATE, DIFFERENTIATE,
	SMOOTH, MEMORY, OSC_WAVE, OSC_SAW,
}
const FN_NAMES := ["sum", "product", "divide", "sum-threshold", "greater-than", "sign-of",
	"min", "max", "abs", "if", "interpolate", "sin", "cos", "atan", "log", "expt", "sigmoid",
	"integrate", "differentiate", "smooth", "memory", "osc-wave", "osc-saw"]
const ARITY := [2, 2, 2, 3, 2, 1, 2, 2, 1, 3, 3, 1, 1, 1, 1, 1, 1, 1, 1, 2, 2, 1, 1]

var fn: int = Fn.SUM
var inputs: Array = []  # Array of NeuralInput, size == ARITY[fn]


static func random_for(genome, node_idx: int) -> NeuronGene:
	var g := NeuronGene.new()
	# Oscillators are the usual source of rhythm, so give them a little extra weight.
	if GeneParams.chance(0.3):
		g.fn = [Fn.OSC_WAVE, Fn.OSC_SAW][GeneParams.rng.randi() % 2]
	else:
		g.fn = GeneParams.rng.randi() % Fn.size()
	g.fit_inputs(genome, node_idx)
	return g


## Resize the input list to the arity of the current function.
func fit_inputs(genome, node_idx: int) -> void:
	var want: int = ARITY[fn]
	while inputs.size() > want:
		inputs.pop_back()
	while inputs.size() < want:
		inputs.append(NeuralInput.random_for(genome, node_idx))


func copy() -> NeuronGene:
	var g := NeuronGene.new()
	g.fn = fn
	for i in inputs:
		g.inputs.append(i.copy())
	return g


func to_dict() -> Dictionary:
	var ins := []
	for i in inputs:
		ins.append(i.to_dict())
	return {"fn": FN_NAMES[fn], "inputs": ins}


static func from_dict(d: Dictionary) -> NeuronGene:
	var g := NeuronGene.new()
	g.fn = maxi(0, FN_NAMES.find(d.fn))
	for i in d.inputs:
		g.inputs.append(NeuralInput.from_dict(i))
	return g


func describe() -> String:
	var parts := []
	for i in inputs:
		parts.append(i.describe())
	return "%s(%s)" % [FN_NAMES[fn], ", ".join(parts)]
