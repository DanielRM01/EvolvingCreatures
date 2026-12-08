class_name PhenotypeBuilder
extends RefCounted

const MIRROR := Basis(Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, 0, 1))
const TWIN_KEY := 1000


class PartSpec:
	var node: int
	var parent: int = -1
	var dims: Vector3
	var xform: Transform3D
	var joint_xform: Transform3D
	var joint_local: Basis
	var children := {}
	var depth: int = 0
	var twin := false


class Phenotype:
	var parts: Array = []
	var overflow := false
	var interpenetrating := false


static func develop(genome: Genome, max_parts: int) -> Phenotype:
	var ph := Phenotype.new()
	var counts := {}
	_grow(genome, ph, 0, Transform3D.IDENTITY, 1.0, false, counts, -1, Transform3D.IDENTITY, Basis.IDENTITY, max_parts, 0, false)
	if not ph.overflow:
		ph.interpenetrating = _any_interpenetration(ph)
	return ph


static func _node_dims(genome: Genome, node_idx: int, acc_scale: float) -> Vector3:
	var d: Vector3 = genome.nodes[node_idx].dims * acc_scale
	return d.clamp(Vector3.ONE * GeneParams.DIM_MIN * 0.5, Vector3.ONE * GeneParams.DIM_MAX * 1.5)


static func _grow(genome: Genome, ph: Phenotype, node_idx: int, xform: Transform3D, acc_scale: float,
		mirrored: bool, counts: Dictionary, parent_part: int, joint_xform: Transform3D,
		joint_local: Basis, max_parts: int, depth: int, twin: bool) -> int:
	if ph.parts.size() >= max_parts:
		ph.overflow = true
		return -1
	var node: MorphNode = genome.nodes[node_idx]
	var spec := PartSpec.new()
	spec.node = node_idx
	spec.parent = parent_part
	spec.dims = _node_dims(genome, node_idx, acc_scale)
	spec.xform = xform
	spec.joint_xform = joint_xform
	spec.joint_local = joint_local
	spec.depth = depth
	spec.twin = twin
	var my_idx := ph.parts.size()
	ph.parts.append(spec)

	counts[node_idx] = counts.get(node_idx, 0) + 1
	var k: int = counts[node_idx]
	var half := spec.dims * 0.5
	for ci in node.connections.size():
		var c: MorphConnection = node.connections[ci]
		if c.terminal_only and k < node.recursive_limit:
			continue
		if counts.get(c.to, 0) >= genome.nodes[c.to].recursive_limit:
			continue
		var child_scale: float = acc_scale * c.scale
		var child_dims := _node_dims(genome, c.to, child_scale)
		var axis: int = c.face / 2
		var sgn: float = 1.0 if c.face % 2 == 0 else -1.0
		var t1: int = (axis + 1) % 3
		var t2: int = (axis + 2) % 3
		var nrm := Vector3.ZERO
		nrm[axis] = sgn
		var ex := Vector3.ZERO
		ex[t1] = 1.0
		var p := nrm * half[axis]
		p[t1] = c.pos.x * half[t1] * 0.9
		p[t2] = c.pos.y * half[t2] * 0.9
		var face_basis := Basis(ex, nrm.cross(ex), nrm)
		var frame0 := face_basis * Basis.from_euler(c.orientation)
		var copies := 1
		if c.symmetric and 2.0 * absf(p.x) >= maxf(child_dims.x, child_dims.y):
			copies = 2
		for copy_i in copies:
			var flip: bool = mirrored != c.reflect
			if copy_i == 1:
				flip = not flip
			var pc := p
			var frame := frame0
			if flip:
				pc = MIRROR * pc
				frame = MIRROR * frame * MIRROR
			frame = frame.orthonormalized()
			var child_local := Transform3D(frame, pc + frame.z * (child_dims.z * 0.5 + 0.01))
			var child_xform := xform * child_local
			var jx := xform * Transform3D(frame, pc)
			var child_idx := _grow(genome, ph, c.to, child_xform, child_scale, flip, counts,
				my_idx, jx, frame, max_parts, depth + 1, twin or copy_i == 1)
			if child_idx >= 0:
				spec.children[ci + (TWIN_KEY if copy_i == 1 else 0)] = child_idx
			if ph.overflow:
				break
		if ph.overflow:
			break
	counts[node_idx] -= 1
	return my_idx


static func _any_interpenetration(ph: Phenotype) -> bool:
	var n := ph.parts.size()
	for i in n:
		for j in range(i + 1, n):
			var a: PartSpec = ph.parts[i]
			var b: PartSpec = ph.parts[j]
			if a.parent == j or b.parent == i:
				continue
			var ha: Vector3 = a.dims * 0.5
			var hb: Vector3 = b.dims * 0.5
			var tol: float = maxf(0.04, 0.3 * minf(ha[ha.min_axis_index()], hb[hb.min_axis_index()]))
			if obb_penetration(a.xform, ha, b.xform, hb) > tol:
				return true
	return false


static func obb_penetration(ta: Transform3D, ha: Vector3, tb: Transform3D, hb: Vector3) -> float:
	var axes := [ta.basis.x, ta.basis.y, ta.basis.z, tb.basis.x, tb.basis.y, tb.basis.z]
	for i in 3:
		for j in 3:
			var c: Vector3 = axes[i].cross(axes[3 + j])
			if c.length_squared() > 1e-6:
				axes.append(c.normalized())
	var d := tb.origin - ta.origin
	var min_pen := INF
	for ax in axes:
		var ra := ha.x * absf(ta.basis.x.dot(ax)) + ha.y * absf(ta.basis.y.dot(ax)) + ha.z * absf(ta.basis.z.dot(ax))
		var rb := hb.x * absf(tb.basis.x.dot(ax)) + hb.y * absf(tb.basis.y.dot(ax)) + hb.z * absf(tb.basis.z.dot(ax))
		var pen: float = ra + rb - absf(d.dot(ax))
		if pen <= 0.0:
			return 0.0
		min_pen = minf(min_pen, pen)
	return min_pen
