class_name Mating
extends RefCounted
## Sexual reproduction of directed graphs (Sims 1994, section 6.2, figure 5).


## Crossover: "The nodes of two parents are each aligned in a row as they are
## stored, and the nodes of the first parent are copied to make the child, but one
## or more crossover points determine when the copying source should switch to the
## other parent. The connections of a node are copied with it and simply point to
## the same relative node locations as before. If the copied connections now point
## out of bounds because of varying node numbers they are randomly reassigned."
static func crossover(p1: Genome, p2: Genome) -> Genome:
	var child := Genome.new()
	var n1 := p1.nodes.size()
	var points := {}
	if n1 > 1:
		for i in GeneParams.randi_range(1, 2):
			points[GeneParams.randi_range(1, n1 - 1)] = true
	else:
		points[0] = GeneParams.chance(0.5)  # single node: take either parent's root
		if not points[0]:
			points.erase(0)
	var from_p2 := false
	for i in n1:
		if points.has(i):
			from_p2 = not from_p2
		var src: Genome = p2 if (from_p2 and i < p2.nodes.size()) else p1
		child.nodes.append(src.nodes[i].copy())
	for n in child.nodes:
		for c in n.connections:
			if c.to >= child.nodes.size():
				c.to = GeneParams.randi_range(0, child.nodes.size() - 1)
	# Global neurons are lined up and crossed the same way (single point).
	var gp := GeneParams.randi_range(0, maxi(p1.global_neurons.size(), p2.global_neurons.size()))
	for i in maxi(p1.global_neurons.size(), 0):
		var src: Genome = p2 if (i >= gp and i < p2.global_neurons.size()) else p1
		child.global_neurons.append(src.global_neurons[i].copy())
	child.garbage_collect()
	child.sanitize()
	return child


## Grafting: "The first parent is copied, and one of its connections is chosen at
## random and adjusted to point to a random node in the second parent. Newly
## unconnected nodes of the first parent are removed and the newly connected node
## of the second parent and any of its descendants are appended to the new graph."
static func graft(p1: Genome, p2: Genome) -> Genome:
	var child := p1.copy()
	var slots := []
	for i in child.nodes.size():
		for k in child.nodes[i].connections.size():
			slots.append([i, k])
	if slots.is_empty():
		child.nodes[0].connections.append(MorphConnection.random(0))
		slots.append([0, 0])
	var slot: Array = slots[GeneParams.rng.randi() % slots.size()]
	var target := GeneParams.randi_range(0, p2.nodes.size() - 1)
	# Collect the target node and its descendants in p2.
	var order := [target]
	var seen := {target: true}
	var qi := 0
	while qi < order.size():
		for c in p2.nodes[order[qi]].connections:
			if not seen.has(c.to):
				seen[c.to] = true
				order.append(c.to)
		qi += 1
	var remap := {}
	var base := child.nodes.size()
	for k in order.size():
		remap[order[k]] = base + k
	for idx in order:
		var nn: MorphNode = p2.nodes[idx].copy()
		for c in nn.connections:
			c.to = remap[c.to]
		child.nodes.append(nn)
	child.nodes[slot[0]].connections[slot[1]].to = remap[target]
	child.garbage_collect()
	child.sanitize()
	return child
