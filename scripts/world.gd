extends Node3D
## Builds the low-poly test world in code: flat-shaded terrain, water, trees,
## clouds, an airfield with a runway, and a ring course. No external assets.
## The runway runs north-south (heading 360 / 180) through the origin.
## Later this gets replaced by scenery modelled in Blender (.glb).

@export var terrain_size := 8000.0      ## metres, square
@export var terrain_cells := 160        ## grid resolution (cells per side)
@export var height_scale := 180.0
@export var tree_count := 5000
@export var cloud_count := 140
@export var ring_count := 12
@export var seed_value := 1234

var noise := FastNoiseLite.new()
var rings: Array[Node3D] = []
var carrier: Node3D               ## carrier.gd, null when disabled
var sun: DirectionalLight3D
var wildlife: Node3D              ## wildlife.gd

const Carrier := preload("res://scripts/carrier.gd")
const Wildlife := preload("res://scripts/wildlife.gd")
const StaticMerge := preload("res://scripts/static_merge.gd")
const SEA_START := 3300.0          ## island coast begins to drop into the sea here
const SEA_FLOOR := -40.0

const WATER_LEVEL := 0.0
const FIELD_ELEVATION := 10.0
const RUNWAY_HALF := Vector2(22.0, 1400.0)   ## half width, half length (m)


func _ready() -> void:
	noise.seed = seed_value
	noise.frequency = 0.0012
	noise.fractal_octaves = 4
	_build_environment()
	_build_terrain()
	_build_water()
	_build_trees()
	_build_clouds()
	_build_rings()
	_build_airfield()
	# Runway, markings, hangars, tower, lights: ~60 static boxes -> a few meshes.
	var keep: Array = []
	keep.append_array(rings)
	for n in ["Terrain", "Water"]:
		if has_node(n):
			keep.append(get_node(n))
	StaticMerge.merge(self, keep)
	carrier = Carrier.new()
	carrier.name = "Carrier"
	add_child(carrier)
	wildlife = Wildlife.new()
	wildlife.name = "Wildlife"
	wildlife.world = self
	add_child(wildlife)


## Terrain height at world x/z. Used by trees and by the plane for crash checks.
func height_at(x: float, z: float) -> float:
	var h := noise.get_noise_2d(x, z) * height_scale + 40.0
	# Flat airfield, plus a low corridor along the runway line for approaches.
	var field := Vector2(maxf(absf(x) - RUNWAY_HALF.x - 120.0, 0.0), maxf(absf(z) - RUNWAY_HALF.y - 150.0, 0.0)).length()
	var corridor := Vector2(maxf(absf(x) - 250.0, 0.0), maxf(absf(z) - 2600.0, 0.0)).length()
	var flat := clampf(field / 500.0, 0.0, 1.0)
	h = lerpf(FIELD_ELEVATION, h, flat)
	var low := clampf(corridor / 700.0, 0.0, 1.0)
	h = lerpf(minf(h, FIELD_ELEVATION + 15.0), h, low)
	# The island ends in open sea: the land slopes under water near the edge.
	var edge := maxf(absf(x), absf(z))
	var sea := smoothstep(SEA_START, terrain_size * 0.5 - 50.0, edge)
	return lerpf(h, SEA_FLOOR, sea)


## Height of the surface under p: terrain, sea level, or a carrier deck.
func surface_height(p: Vector3) -> float:
	var h := maxf(height_at(p.x, p.z), WATER_LEVEL)
	if carrier:
		h = maxf(h, carrier.deck_height(p))
	return h


## Velocity of the surface under p (non-zero only on a moving carrier deck).
func surface_velocity(p: Vector3) -> Vector3:
	if carrier and carrier.on_deck_footprint(p):
		return carrier.point_velocity(p)
	return Vector3.ZERO


## True when x/z is on the paved runway.
func on_runway(x: float, z: float) -> bool:
	return absf(x) <= RUNWAY_HALF.x and absf(z) <= RUNWAY_HALF.y


func _flat_mat(color: Color, rough := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.vertex_color_use_as_albedo = false
	return m


# ---------------------------------------------------------------- sky + light

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.5, 0.9)
	sky_mat.sky_horizon_color = Color(0.7, 0.85, 1.0)
	sky_mat.ground_horizon_color = Color(0.7, 0.85, 1.0)
	sky_mat.ground_bottom_color = Color(0.3, 0.45, 0.35)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Flat colour ambient + no sky reflections: keeps low-poly colours saturated
	# and looks the same on the Mobile and Compatibility renderers.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.62, 0.7, 0.85)
	env.ambient_light_energy = 0.4
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 6.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.7, 0.85, 1.0)
	env.fog_density = 0.00012
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.9
	add_child(sun)
	apply_shadows()
	Settings.graphics_changed.connect(apply_shadows)


## Shadow quality from Settings.shadows: Off, Low (1 split, 150 m), High (2 splits, 250 m).
func apply_shadows() -> void:
	sun.shadow_enabled = Settings.shadows > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if Settings.shadows >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 250.0 if Settings.shadows >= 2 else 150.0


# ---------------------------------------------------------------- terrain

func _terrain_color(h: float) -> Color:
	if h < WATER_LEVEL + 4.0:
		return Color(0.86, 0.80, 0.55)  # sand
	if h < 90.0:
		return Color(0.38, 0.68, 0.30)  # grass
	if h < 150.0:
		return Color(0.45, 0.42, 0.38)  # rock
	return Color(0.95, 0.95, 0.97)      # snow


func _build_terrain() -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var step := terrain_size / terrain_cells
	var half := terrain_size * 0.5
	for iz in terrain_cells:
		for ix in terrain_cells:
			var x0 := ix * step - half
			var z0 := iz * step - half
			var p := [
				_tv(x0, z0), _tv(x0 + step, z0),
				_tv(x0, z0 + step), _tv(x0 + step, z0 + step)]
			# Two triangles per cell; each gets one colour = faceted low-poly look.
			for tri in [[p[0], p[1], p[2]], [p[1], p[3], p[2]]]:
				var avg: float = (tri[0].y + tri[1].y + tri[2].y) / 3.0
				st.set_color(_terrain_color(avg))
				for v in tri:
					st.add_vertex(v)
	st.generate_normals()  # unshared vertices -> flat shading
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	mesh.surface_set_material(0, mat)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # saves a lot of shadow triangles
	mi.name = "Terrain"
	add_child(mi)


func _tv(x: float, z: float) -> Vector3:
	return Vector3(x, height_at(x, z), z)


func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(terrain_size * 6.0, terrain_size * 6.0)
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	var m := _flat_mat(Color(0.2, 0.5, 0.8, 0.85), 0.2)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mi.material_override = m
	mi.position.y = WATER_LEVEL
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.name = "Water"
	add_child(mi)


# ---------------------------------------------------------------- props

func _build_trees() -> void:
	# One MultiMesh = one draw call for all trees (important on tablets).
	var cone := CylinderMesh.new()
	cone.top_radius = 0.0
	cone.bottom_radius = 4.0
	cone.height = 12.0
	cone.radial_segments = 6
	cone.rings = 1
	cone.material = _flat_mat(Color(0.18, 0.45, 0.22))

	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 1
	var placed: Array[Transform3D] = []
	var tries := 0
	var half := terrain_size * 0.48
	while placed.size() < tree_count and tries < tree_count * 10:
		tries += 1
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var h := height_at(x, z)
		if h < WATER_LEVEL + 5.0 or h > 110.0:
			continue
		if absf(x) < 160.0 and absf(z) < RUNWAY_HALF.y + 250.0:
			continue  # keep the airfield clear
		if absf(x) < 300.0 and absf(z) < 2600.0 and rng.randf() < 0.8:
			continue  # thin out trees on the approach paths
		var s := rng.randf_range(0.7, 1.5)
		var b := Basis().scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf() * TAU)
		placed.append(Transform3D(b, Vector3(x, h + 5.0 * s, z)))
	# Split into 1 km chunks: each chunk is culled on its own (off-screen, too
	# far away, or outside the shadow range), which saves a lot of GPU work
	# compared with one MultiMesh covering the whole island.
	var chunk := 1000.0
	var buckets := {}
	for t in placed:
		var key := Vector2i(floori(t.origin.x / chunk), floori(t.origin.z / chunk))
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(t)
	var trees := Node3D.new()
	trees.name = "Trees"
	add_child(trees)
	for key in buckets:
		var list: Array = buckets[key]
		var cmm := MultiMesh.new()
		cmm.transform_format = MultiMesh.TRANSFORM_3D
		cmm.mesh = cone
		cmm.instance_count = list.size()
		for i in list.size():
			cmm.set_instance_transform(i, list[i])
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = cmm
		mmi.visibility_range_end = 4500.0
		mmi.visibility_range_end_margin = 300.0
		mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		trees.add_child(mmi)


func _build_clouds() -> void:
	var blob := SphereMesh.new()
	blob.radius = 1.0
	blob.height = 1.4
	blob.radial_segments = 8
	blob.rings = 4
	var cm := _flat_mat(Color(1, 1, 1))
	cm.emission_enabled = true
	cm.emission = Color(0.55, 0.6, 0.7)  # soft fill so cloud undersides aren't grey
	blob.material = cm
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = blob
	mm.instance_count = cloud_count * 3
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 2
	var idx := 0
	for c in cloud_count:
		var centre := Vector3(rng.randf_range(-3800, 3800), rng.randf_range(450, 900), rng.randf_range(-3800, 3800))
		for k in 3:
			var s := rng.randf_range(25, 50)
			var off := Vector3(rng.randf_range(-40, 40), rng.randf_range(-6, 6), rng.randf_range(-20, 20))
			mm.set_instance_transform(idx, Transform3D(Basis().scaled(Vector3(s * 1.6, s * 0.6, s)), centre + off))
			idx += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.name = "Clouds"
	add_child(mmi)


## Simple ring course so there is something to fly at. Rings light up when passed.
func _build_rings() -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 22.0
	torus.outer_radius = 26.0
	torus.rings = 24
	torus.ring_segments = 6
	for i in ring_count:
		var ang := float(i) / ring_count * TAU
		var r := 1600.0
		var x := cos(ang) * r
		var z := sin(ang) * r
		var y := maxf(height_at(x, z), WATER_LEVEL) + 120.0 + 40.0 * sin(ang * 3.0)
		var mi := MeshInstance3D.new()
		mi.mesh = torus
		mi.material_override = _flat_mat(Color(1.0, 0.75, 0.1))
		mi.position = Vector3(x, y, z)
		# Face the ring along the circle so the course flows.
		var tangent := Vector3(-sin(ang), 0, cos(ang))
		mi.look_at_from_position(mi.position, mi.position + tangent, Vector3.UP)
		mi.rotate_object_local(Vector3.RIGHT, PI / 2.0)
		mi.set_meta("passed", false)
		mi.name = "Ring%d" % i
		add_child(mi)
		rings.append(mi)


## Called by the plane each frame. Returns true when a new ring was passed.
func check_rings(pos: Vector3) -> bool:
	for r in rings:
		if r.get_meta("passed"):
			continue
		if r.global_position.distance_to(pos) < 24.0:
			r.set_meta("passed", true)
			(r as MeshInstance3D).material_override = _flat_mat(Color(0.3, 0.9, 0.4))
			return true
	return false


func rings_passed() -> int:
	var n := 0
	for r in rings:
		if r.get_meta("passed"):
			n += 1
	return n


func reset_rings() -> void:
	for r in rings:
		r.set_meta("passed", false)
		(r as MeshInstance3D).material_override = _flat_mat(Color(1.0, 0.75, 0.1))


# ---------------------------------------------------------------- airfield

func _build_airfield() -> void:
	var y := FIELD_ELEVATION + 0.03
	var asphalt := _flat_mat(Color(0.2, 0.2, 0.22), 0.9)
	var paint := _flat_mat(Color(0.95, 0.95, 0.92), 0.8)
	var grass := _flat_mat(Color(0.33, 0.6, 0.27), 1.0)
	# Grass strip around the runway (hides terrain facets under the runway)
	_box("FieldGrass", Vector3(RUNWAY_HALF.x * 2.0 + 200.0, 0.02, RUNWAY_HALF.y * 2.0 + 260.0), Vector3(0, FIELD_ELEVATION + 0.005, 0), grass)
	_box("Runway", Vector3(RUNWAY_HALF.x * 2.0, 0.04, RUNWAY_HALF.y * 2.0), Vector3(0, y, 0), asphalt)
	# Centre-line dashes
	var z := -RUNWAY_HALF.y + 80.0
	while z < RUNWAY_HALF.y - 80.0:
		_box("CL", Vector3(0.9, 0.02, 30.0), Vector3(0, y + 0.03, z + 15.0), paint)
		z += 60.0
	# Edge lines
	for sx in [-1.0, 1.0]:
		_box("Edge", Vector3(0.9, 0.02, RUNWAY_HALF.y * 2.0 - 10.0), Vector3(sx * (RUNWAY_HALF.x - 1.5), y + 0.03, 0), paint)
	# Threshold "piano keys" and runway numbers at both ends
	for end in [-1.0, 1.0]:
		var zt: float = end * (RUNWAY_HALF.y - 25.0)
		for k in 8:
			var xk := -RUNWAY_HALF.x + 3.5 + k * 2.6 + (3.0 if k >= 4 else 0.0)
			_box("Key", Vector3(1.8, 0.02, 30.0), Vector3(xk, y + 0.03, zt), paint)
		var label := Label3D.new()
		label.text = "36" if end > 0.0 else "18"
		label.font_size = 512
		label.pixel_size = 0.03
		label.modulate = Color(0.95, 0.95, 0.92)
		label.outline_size = 0
		label.position = Vector3(0, y + 0.05, end * (RUNWAY_HALF.y - 70.0))
		label.rotation_degrees = Vector3(-90, 0 if end > 0.0 else 180, 0)
		label.shaded = true
		add_child(label)
		# Approach lights
		for k in 6:
			var lz: float = end * (RUNWAY_HALF.y + 30.0 + k * 30.0)
			_box("ApproachLight", Vector3(6.0, 0.4, 0.6), Vector3(0, FIELD_ELEVATION + 0.3, lz), _glow(Color(1.0, 0.9, 0.6)))
	# Taxiway and apron on the east side
	_box("Taxiway", Vector3(70.0, 0.03, 14.0), Vector3(RUNWAY_HALF.x + 35.0, y - 0.005, 300.0), asphalt)
	_box("Apron", Vector3(120.0, 0.03, 160.0), Vector3(RUNWAY_HALF.x + 130.0, y - 0.005, 300.0), asphalt)
	# Hangars
	var wall := _flat_mat(Color(0.75, 0.73, 0.68))
	var roof := _flat_mat(Color(0.45, 0.25, 0.2))
	var door := _flat_mat(Color(0.3, 0.33, 0.36))
	for k in 2:
		var hz := 250.0 + k * 70.0
		var hx := RUNWAY_HALF.x + 200.0
		_box("Hangar", Vector3(32.0, 12.0, 40.0), Vector3(hx, FIELD_ELEVATION + 6.0, hz), wall)
		_box("HangarRoof", Vector3(34.0, 2.0, 42.0), Vector3(hx, FIELD_ELEVATION + 13.0, hz), roof)
		_box("HangarDoor", Vector3(0.3, 10.0, 34.0), Vector3(hx - 16.1, FIELD_ELEVATION + 5.0, hz), door)
	# Control tower
	_box("Tower", Vector3(6.0, 20.0, 6.0), Vector3(RUNWAY_HALF.x + 140.0, FIELD_ELEVATION + 10.0, 180.0), wall)
	_box("TowerCab", Vector3(9.0, 4.0, 9.0), Vector3(RUNWAY_HALF.x + 140.0, FIELD_ELEVATION + 22.0, 180.0), _flat_mat(Color(0.3, 0.5, 0.6), 0.2))
	_box("TowerRoof", Vector3(10.0, 0.6, 10.0), Vector3(RUNWAY_HALF.x + 140.0, FIELD_ELEVATION + 24.3, 180.0), roof)
	# Windsock
	_box("WindsockPole", Vector3(0.2, 8.0, 0.2), Vector3(-RUNWAY_HALF.x - 30.0, FIELD_ELEVATION + 4.0, 500.0), paint)
	var sock := CylinderMesh.new()
	sock.top_radius = 0.6
	sock.bottom_radius = 0.25
	sock.height = 4.0
	sock.radial_segments = 8
	var smi := MeshInstance3D.new()
	smi.mesh = sock
	smi.material_override = _flat_mat(Color(1.0, 0.45, 0.1))
	smi.position = Vector3(-RUNWAY_HALF.x - 30.0, FIELD_ELEVATION + 7.6, 502.0)
	smi.rotation_degrees = Vector3(-80, 0, 0)
	add_child(smi)


func _box(n: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	add_child(mi)
	return mi


func _glow(c: Color) -> StandardMaterial3D:
	var m := _flat_mat(c)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = 2.0
	return m
