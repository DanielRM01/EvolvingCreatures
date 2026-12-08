class_name Mating
extends RefCounted


static func crossover(p1: Genome, p2: Genome) -> Genome:
	var child := Genome.new()
	var n1 := p1.nodes.size()
	var points := {}
	if n1 > 1:
		for i in GeneParams.randi_range(1, 2):
			points[GeneParams.randi_range(1, n1 - 1)] = true
	else:
		points[0] = GeneParams.chance(0.5)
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
	var gp := GeneParams.randi_range(0, maxi(p1.global_neurons.size(), p2.global_neurons.size()))
	for i in maxi(p1.global_neurons.size(), 0):
		var src: Genome = p2 if (i >= gp and i < p2.global_neurons.size()) else p1
		child.global_neurons.append(src.global_neurons[i].copy())
	child.garbage_collect()
	child.sanitize()
	return child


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
