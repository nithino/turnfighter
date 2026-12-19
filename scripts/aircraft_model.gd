extends Node3D
## Placeholder aircraft built from primitive meshes, so M0 needs no Blender.
## It already follows the planned customisation idea: separate parts
## (fuselage, wings, tail, engine, canopy) and three paint channels.
## Replace with a .glb from Blender later; keep the same paint API.

@export var primary := Color(0.9, 0.25, 0.2)     ## main body
@export var secondary := Color(0.95, 0.95, 0.95) ## wings / tail
@export var trim := Color(0.15, 0.3, 0.8)        ## stripes, nose, tips
@export var segments := 40                       ## mesh detail; drives triangle count

var _propeller: Node3D
var _mats := {}


func _ready() -> void:
	rebuild()


func _process(delta: float) -> void:
	if _propeller:
		_propeller.rotate_object_local(Vector3.FORWARD, delta * 40.0)


func set_paint(p: Color, s: Color, t: Color) -> void:
	primary = p
	secondary = s
	trim = t
	if _mats.has("primary"):
		_mats["primary"].albedo_color = p
		_mats["secondary"].albedo_color = s
		_mats["trim"].albedo_color = t


func rebuild() -> void:
	for c in get_children():
		c.free()
	_mats = {
		"primary": _mat(primary, 0.5, 0.2),
		"secondary": _mat(secondary, 0.6, 0.1),
		"trim": _mat(trim, 0.4, 0.3),
		"glass": _mat(Color(0.2, 0.35, 0.5), 0.1, 0.6),
		"dark": _mat(Color(0.12, 0.12, 0.12), 0.8, 0.0),
	}
	var seg := maxi(segments, 6)
	var rings := maxi(seg / 2, 2)

	# Model faces -Z (Godot forward). Lengths in metres.
	# Fuselage
	var fus := CapsuleMesh.new()
	fus.radius = 0.75
	fus.height = 8.0
	fus.radial_segments = seg
	fus.rings = rings
	_part("Fuselage", fus, "primary", Vector3.ZERO, Vector3(90, 0, 0))

	# Nose / engine cowling
	var nose := CylinderMesh.new()
	nose.top_radius = 0.55
	nose.bottom_radius = 0.78
	nose.height = 1.0
	nose.radial_segments = seg
	nose.rings = maxi(rings / 2, 1)
	_part("Engine", nose, "trim", Vector3(0, 0, -3.9), Vector3(-90, 0, 0))

	# Canopy
	var can := SphereMesh.new()
	can.radius = 0.55
	can.height = 1.1
	can.radial_segments = seg
	can.rings = rings
	var canopy := _part("Canopy", can, "glass", Vector3(0, 0.6, -0.6), Vector3.ZERO)
	canopy.scale = Vector3(1.0, 0.8, 2.0)

	# Main wings (subdivided boxes so detail settings affect them too)
	var wing := BoxMesh.new()
	wing.size = Vector3(10.0, 0.18, 1.8)
	wing.subdivide_width = seg / 2
	wing.subdivide_depth = maxi(seg / 8, 1)
	_part("Wings", wing, "secondary", Vector3(0, -0.2, -0.6), Vector3.ZERO)
	# Wing tips
	for side in [-1.0, 1.0]:
		var tip := SphereMesh.new()
		tip.radius = 0.25
		tip.height = 0.5
		tip.radial_segments = maxi(seg / 2, 6)
		tip.rings = maxi(rings / 2, 3)
		var t := _part("WingTip", tip, "trim", Vector3(5.0 * side, -0.2, -0.6), Vector3.ZERO)
		t.scale = Vector3(1, 0.6, 3.5)

	# Tail
	var hstab := BoxMesh.new()
	hstab.size = Vector3(3.6, 0.12, 1.0)
	hstab.subdivide_width = seg / 4
	_part("TailPlane", hstab, "secondary", Vector3(0, 0.1, 3.7), Vector3.ZERO)
	var fin := PrismMesh.new()
	fin.size = Vector3(1.4, 1.6, 0.12)
	fin.left_to_right = 0.0
	fin.subdivide_width = seg / 4
	fin.subdivide_height = seg / 4
	_part("Fin", fin, "trim", Vector3(0, 1.0, 3.6), Vector3(0, 90, 0))

	# Stripe band
	var band := CylinderMesh.new()
	band.top_radius = 0.77
	band.bottom_radius = 0.77
	band.height = 0.4
	band.radial_segments = seg
	band.rings = 1
	_part("Stripe", band, "trim", Vector3(0, 0, 1.6), Vector3(90, 0, 0))

	# Propeller (spins)
	_propeller = Node3D.new()
	_propeller.name = "Propeller"
	_propeller.position = Vector3(0, 0, -4.5)
	add_child(_propeller)
	for a in [0.0, 90.0]:
		var blade := BoxMesh.new()
		blade.size = Vector3(2.6, 0.22, 0.06)
		var b := MeshInstance3D.new()
		b.mesh = blade
		b.material_override = _mats["dark"]
		b.rotation_degrees = Vector3(0, 0, a)
		_propeller.add_child(b)


func _mat(c: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


func _part(n: String, mesh: PrimitiveMesh, mat_key: String, pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = mesh
	mi.material_override = _mats[mat_key]
	mi.position = pos
	mi.rotation_degrees = rot_deg
	add_child(mi)
	return mi


## Total triangles of this aircraft (for the performance HUD).
func triangle_count() -> int:
	var total := 0
	for mi in find_children("*", "MeshInstance3D", true, false):
		var m: Mesh = (mi as MeshInstance3D).mesh
		for s in m.get_surface_count():
			var arrays := m.surface_get_arrays(s)
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if idx.size() > 0:
				total += idx.size() / 3
			else:
				total += (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3
	return total
