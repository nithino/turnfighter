extends RefCounted
## Tree shapes for the MultiMeshes in world.gd: a conifer and a broadleaf tree,
## each with a full version for close by and a few-triangle version for far away.
## The origin is 5 m above the ground (at scale 1), as world.gd places them.

const GROUND := -5.0
const BARK := Color(0.085, 0.060, 0.042, 0.0)
const NEEDLES := Color(0.026, 0.056, 0.022, 1.0)
const LEAVES := Color(0.062, 0.100, 0.026, 1.0)

static var _v: PackedVector3Array
static var _n: PackedVector3Array
static var _c: PackedColorArray


static func conifer(near: bool) -> ArrayMesh:
	_begin()
	var sides := 9 if near else 5
	if near:
		_cone(GROUND - 1.0, 0.45, GROUND + 5.0, 0.3, 5, BARK, BARK, 0.0)
	var tiers := 5 if near else 2
	for t in tiers:
		var f := float(t) / tiers
		var bottom := lerpf(GROUND + 1.6, GROUND + 11.0, f)
		var top := bottom + lerpf(5.2, 4.2, f) * (1.0 if near else 1.75)
		var width := lerpf(3.5, 1.1, f)
		# Dark under each skirt and lighter at its tip: reads as layered branches.
		_cone(bottom, width, top, 0.0, sides, NEEDLES.darkened(0.35), NEEDLES.lightened(0.05), 0.16 if near else 0.0)
	return _end()


static func broadleaf(near: bool) -> ArrayMesh:
	_begin()
	if near:
		_cone(GROUND - 1.0, 0.5, GROUND + 5.0, 0.3, 5, BARK, BARK, 0.0)
		_blob(Vector3(0.0, 3.4, 0.0), Vector3(3.6, 3.3, 3.6), 9, 5)
		_blob(Vector3(1.9, 1.7, 0.8), Vector3(2.5, 2.1, 2.5), 7, 4)
		_blob(Vector3(-1.6, 1.9, -1.2), Vector3(2.7, 2.2, 2.6), 7, 4)
	else:
		_blob(Vector3(0.0, 1.6, 0.0), Vector3(4.0, 4.6, 4.0), 5, 3)
	return _end()


static func _begin() -> void:
	_v = PackedVector3Array()
	_n = PackedVector3Array()
	_c = PackedColorArray()


static func _end() -> ArrayMesh:
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _v
	a[Mesh.ARRAY_NORMAL] = _n
	a[Mesh.ARRAY_COLOR] = _c
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m


static func _tri(p: Array, n: Array, c: Array) -> void:
	for i in 3:
		_v.append(p[i])
		_n.append(n[i])
		_c.append(c[i])


## Cone or tapered tube, open at both ends. droop: how uneven the lower rim is.
static func _cone(y0: float, r0: float, y1: float, r1: float, sides: int, c0: Color, c1: Color, droop: float) -> void:
	var rise := (r0 - r1) / (y1 - y0)
	for i in sides:
		var p := []
		var n := []
		for k: int in [i, i + 1]:
			var a := TAU * k / sides + y0
			var d := Vector3(cos(a), 0.0, sin(a))
			var uneven := 1.0 + (droop if (k % sides) % 2 == 0 else -droop)
			p.append(d * r0 * uneven + Vector3(0.0, y0 - droop * r0 * (uneven - 1.0) * 3.0, 0.0))
			p.append(d * r1 + Vector3(0.0, y1, 0.0))
			n.append((d + Vector3(0.0, rise, 0.0)).normalized())
		_tri([p[0], p[2], p[1]], [n[0], n[1], n[0]], [c0, c0, c1])
		if r1 > 0.0:
			_tri([p[2], p[3], p[1]], [n[1], n[1], n[0]], [c0, c1, c1])


## Lumpy ball of leaves, darker underneath.
static func _blob(at: Vector3, size: Vector3, sides: int, rings: int) -> void:
	var point := func(i: int, r: int) -> Array:
		var th := PI * r / rings
		var a := TAU * (i % sides) / sides + r * 0.4
		var d := Vector3(sin(th) * cos(a), cos(th), sin(th) * sin(a))
		var lump := 1.0 + 0.13 * sin(d.x * 7.0 + at.x * 3.0) * cos(d.z * 6.0 + at.z) + 0.08 * sin(d.y * 9.0)
		return [at + d * size * lump, d, LEAVES.darkened(0.45 * (0.5 - 0.5 * d.y))]
	for r in rings:
		for i in sides:
			var a: Array = point.call(i, r)
			var b: Array = point.call(i + 1, r)
			var c: Array = point.call(i, r + 1)
			var d: Array = point.call(i + 1, r + 1)
			if r > 0:
				_tri([a[0], b[0], c[0]], [a[1], b[1], c[1]], [a[2], b[2], c[2]])
			if r < rings - 1:
				_tri([b[0], d[0], c[0]], [b[1], d[1], c[1]], [b[2], d[2], c[2]])
