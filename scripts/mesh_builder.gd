extends RefCounted
## Small helper for building smooth meshes in code (lofts, tubes, airfoils).
## Triangles are added counter-clockwise when seen from outside; commit()
## converts to Godot's clockwise front faces and computes smooth normals.
## When a part is closed, commit(true) also fixes inside-out parts automatically.

var verts := PackedVector3Array()
var idx := PackedInt32Array()


func add_vertex(v: Vector3) -> int:
	verts.append(v)
	return verts.size() - 1


func tri(a: int, b: int, c: int) -> void:
	idx.append(a)
	idx.append(b)
	idx.append(c)


func quad(a: int, b: int, c: int, d: int) -> void:
	tri(a, b, c)
	tri(a, c, d)


## Adds a closed ring of points and returns the index of its first vertex.
func add_ring(points: PackedVector3Array) -> int:
	var start := verts.size()
	verts.append_array(points)
	return start


## Joins two rings of the same size with quads (wraps around when closed).
func bridge(r0: int, r1: int, n: int, closed := true) -> void:
	var last := n if closed else n - 1
	for i in last:
		var j := (i + 1) % n
		quad(r0 + i, r0 + j, r1 + j, r1 + i)


## Fan cap from a centre point to a ring. flip reverses the facing.
func cap(ring: int, n: int, centre: Vector3, flip: bool) -> void:
	var c := add_vertex(centre)
	for i in n:
		var j := (i + 1) % n
		if flip:
			tri(c, ring + j, ring + i)
		else:
			tri(c, ring + i, ring + j)


func signed_volume() -> float:
	var s := 0.0
	for i in range(0, idx.size(), 3):
		var a := verts[idx[i]]
		var b := verts[idx[i + 1]]
		var c := verts[idx[i + 2]]
		s += a.dot(b.cross(c))
	return s / 6.0


func triangle_count() -> int:
	return idx.size() / 3


## Builds an ArrayMesh. closed=true flips the part if it came out inside-out.
func commit(closed := true, material: Material = null, flat := false) -> ArrayMesh:
	var flip := closed and signed_volume() < 0.0
	var out_v := verts
	var out_i := PackedInt32Array()
	out_i.resize(idx.size())
	for i in range(0, idx.size(), 3):
		# Godot front faces are clockwise: emit (a, c, b) unless the part is inside-out.
		out_i[i] = idx[i]
		out_i[i + 1] = idx[i + 1] if flip else idx[i + 2]
		out_i[i + 2] = idx[i + 2] if flip else idx[i + 1]
	if flat:
		var fv := PackedVector3Array()
		var fn := PackedVector3Array()
		for i in range(0, out_i.size(), 3):
			var a := out_v[out_i[i]]
			var b := out_v[out_i[i + 1]]
			var c := out_v[out_i[i + 2]]
			var n := (c - a).cross(b - a).normalized()
			fv.append_array([a, b, c])
			fn.append_array([n, n, n])
		return _make(fv, fn, PackedInt32Array(), material)
	var normals := PackedVector3Array()
	normals.resize(out_v.size())
	for i in range(0, out_i.size(), 3):
		var a := out_v[out_i[i]]
		var b := out_v[out_i[i + 1]]
		var c := out_v[out_i[i + 2]]
		var n := (c - a).cross(b - a)  # outward for clockwise triangles, area weighted
		normals[out_i[i]] += n
		normals[out_i[i + 1]] += n
		normals[out_i[i + 2]] += n
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i].length_squared() > 0.0 else Vector3.UP
	return _make(out_v, normals, out_i, material)


func _make(v: PackedVector3Array, n: PackedVector3Array, i: PackedInt32Array, material: Material) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = n
	if i.size() > 0:
		arrays[Mesh.ARRAY_INDEX] = i
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material:
		mesh.surface_set_material(0, material)
	return mesh


# ---------------------------------------------------------------- shapes

## Superellipse cross-section. top/bottom are y values, y_mid is the widest line.
static func section(z: float, half_w: float, top: float, bottom: float, y_mid: float, n: int, power := 2.4) -> PackedVector3Array:
	var pts := PackedVector3Array()
	var e := 2.0 / power
	for i in n:
		var t := float(i) / n * TAU
		var c := cos(t)
		var s := sin(t)
		var x := half_w * signf(c) * pow(absf(c), e)
		var h := (top - y_mid) if s > 0.0 else (y_mid - bottom)
		var y := y_mid + h * signf(s) * pow(absf(s), e)
		pts.append(Vector3(x, y, z))
	return pts


## Closed tube along a path (for canopy frames, struts, pipes).
static func tube(path: PackedVector3Array, radius: float, n: int) -> RefCounted:
	var mb = load("res://scripts/mesh_builder.gd").new()
	var rings := []
	for k in path.size():
		var fwd: Vector3
		if k == 0:
			fwd = path[1] - path[0]
		elif k == path.size() - 1:
			fwd = path[k] - path[k - 1]
		else:
			fwd = path[k + 1] - path[k - 1]
		fwd = fwd.normalized()
		var side := fwd.cross(Vector3.UP)
		if side.length_squared() < 0.001:
			side = fwd.cross(Vector3.RIGHT)
		side = side.normalized()
		var up := side.cross(fwd).normalized()
		var ring := PackedVector3Array()
		for i in n:
			var a := float(i) / n * TAU
			ring.append(path[k] + (side * cos(a) + up * sin(a)) * radius)
		rings.append(mb.add_ring(ring))
	for k in rings.size() - 1:
		mb.bridge(rings[k], rings[k + 1], n)
	mb.cap(rings[0], n, path[0], true)
	mb.cap(rings[rings.size() - 1], n, path[path.size() - 1], false)
	return mb


## NACA 4-digit style airfoil half-thickness and camber at chord position x (0..1).
static func airfoil(x: float, t: float, camber: float) -> Vector2:
	var yt := 5.0 * t * (0.2969 * sqrt(maxf(x, 0.0)) - 0.126 * x - 0.3516 * x * x + 0.2843 * x * x * x - 0.1036 * x * x * x * x)
	var p := 0.4
	var yc := 0.0
	if camber > 0.0:
		yc = camber / (p * p) * (2.0 * p * x - x * x) if x < p else camber / ((1.0 - p) * (1.0 - p)) * ((1.0 - 2.0 * p) + 2.0 * p * x - x * x)
	return Vector2(yc + yt, yc - yt)  # upper y, lower y (as fractions of chord)


## Airfoil profile ring between chord fractions c0..c1 (closed loop in 2D: x along chord, y up).
static func airfoil_ring(c0: float, c1: float, t: float, camber: float, n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var xs := []
	for i in n + 1:
		# cosine spacing: dense near leading and trailing edges
		var u := float(i) / n
		xs.append(lerpf(c0, c1, 0.5 - 0.5 * cos(u * PI)))
	# upper surface from back to front
	for i in range(n, -1, -1):
		var x: float = xs[i]
		pts.append(Vector2(x, airfoil(x, t, camber).x))
	# lower surface from front to back (skip shared leading-edge point when c0 == 0)
	var start := 1 if c0 <= 0.0001 else 0
	for i in range(start, n + 1):
		var x: float = xs[i]
		var p := Vector2(x, airfoil(x, t, camber).y)
		if i == n and c1 >= 0.9999:
			continue  # trailing edge: upper and lower meet
		pts.append(p)
	return pts
