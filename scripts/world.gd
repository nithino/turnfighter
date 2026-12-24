extends Node3D
## Builds the world in code: island, sea, trees, clouds, an airfield with a
## runway, and a ring course. No external assets: the surface detail comes from
## shaders/ and one small noise texture made at start-up.
## The runway runs north-south (heading 360 / 180) through the origin.
## Later this gets replaced by scenery modelled in Blender (.glb).

@export var terrain_size := 8000.0      ## metres, square
@export var terrain_cells := 320        ## grid resolution (cells per side, 40 per chunk)
@export var height_scale := 180.0
@export var tree_count := 5000          ## single trees, spread over the island
@export var forest_count := 22000       ## extra trees that fill the woods
@export var cloud_count := 140
@export var ring_count := 12
@export var seed_value := 1234

var noise := FastNoiseLite.new()
var rings: Array[Node3D] = []
var carrier: Node3D               ## carrier.gd, null when disabled
var sun: DirectionalLight3D
var wildlife: Node3D              ## wildlife.gd
var tree_spots: Array[Transform3D] = []   ## the single trees (also read by tools/unreal)

var _env: Environment
var _forest_noise := FastNoiseLite.new()
var _noise_tex: ImageTexture      ## r, g: two cloudy noises that tile
var _bump_tex: ImageTexture       ## the same noise as a normal map
var _map_tex: ImageTexture        ## r: terrain height, g: forest cover
var _tree_nodes := []             ## [node, is near version, is forest filler]
var _terrain_mat: ShaderMaterial
var _clouds: MultiMesh

const Carrier := preload("res://scripts/carrier.gd")
const Wildlife := preload("res://scripts/wildlife.gd")
const TreeMeshes := preload("res://scripts/tree_meshes.gd")
const TERRAIN_SHADER := preload("res://shaders/terrain.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
const SKY_SHADER := preload("res://shaders/sky.gdshader")
const CLOUD_SHADER := preload("res://shaders/cloud.gdshader")
const TREE_SHADER := preload("res://shaders/tree.gdshader")
const SURFACE_SHADER := preload("res://shaders/surface.gdshader")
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
	_forest_noise.seed = seed_value + 7
	_forest_noise.frequency = 0.0022
	_forest_noise.fractal_octaves = 3
	_make_textures()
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
	for n in ["Terrain", "Water", "Trees"]:
		if has_node(n):
			keep.append(get_node(n))
	StaticMerge.merge(self, keep)
	apply_graphics()
	Settings.graphics_changed.connect(apply_graphics)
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


## How wooded the land is at x/z: 0 open, 1 dense forest.
func forest_at(x: float, z: float, h: float) -> float:
	if h < WATER_LEVEL + 5.0 or h > 110.0 or (absf(x) < 320.0 and absf(z) < 2700.0):
		return 0.0
	return smoothstep(0.02, 0.22, _forest_noise.get_noise_2d(x, z))


func _flat_mat(color: Color, rough := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


## Concrete, asphalt, painted walls: a colour with wear and stains.
func _surface_mat(color: Color, rough := 0.9, wear := 0.4) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SURFACE_SHADER
	m.set_shader_parameter("paint", color)
	m.set_shader_parameter("roughness_base", rough)
	m.set_shader_parameter("metallic_base", 0.0)
	m.set_shader_parameter("wear", wear)
	m.set_shader_parameter("runway_half", RUNWAY_HALF)
	m.set_shader_parameter("noise_tex", _noise_tex)
	return m


func _make_textures() -> void:
	const SIZE := 512
	var layers: Array[Image] = []
	for k in 2:
		var n := FastNoiseLite.new()
		n.seed = seed_value + 20 + k
		n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
		n.frequency = 0.012
		n.fractal_octaves = 6
		n.fractal_gain = 0.55
		layers.append(n.get_seamless_image(SIZE, SIZE))
	var a := layers[0].get_data()
	var b := layers[1].get_data()
	var rg := PackedByteArray()
	rg.resize(SIZE * SIZE * 2)
	for i in SIZE * SIZE:
		rg[i * 2] = a[i]
		rg[i * 2 + 1] = b[i]
	var img := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RG8, rg)
	img.generate_mipmaps()
	_noise_tex = ImageTexture.create_from_image(img)
	var bump := layers[1]
	bump.convert(Image.FORMAT_RGBA8)
	bump.bump_map_to_normal_map(12.0)
	bump.generate_mipmaps(true)
	_bump_tex = ImageTexture.create_from_image(bump)


# ---------------------------------------------------------------- sky + light

func _build_environment() -> void:
	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 30, 0)
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.light_energy = 1.55
	sun.light_angular_distance = 0.5
	add_child(sun)

	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter("noise_tex", _noise_tex)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_128

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = sky
	# Light and reflections come from the sky itself: blue shade, sky in the sea and on the paint.
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 1.05
	if Settings.current_renderer() == "gl_compatibility":
		# This fallback renderer for old PCs mixes light differently: a flat, softer fill.
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_env.ambient_light_color = Color(0.72, 0.80, 0.92)
		_env.ambient_light_energy = 0.5
		sun.light_energy = 0.9
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.tonemap_mode = Environment.TONE_MAPPER_ACES
	_env.tonemap_white = 6.0
	_env.fog_enabled = true
	_env.fog_light_color = Color(0.70, 0.79, 0.87)   # same as haze in sky.gdshader
	_env.fog_density = 0.00007
	_env.fog_sun_scatter = 0.12
	_env.fog_sky_affect = 0.0
	_env.glow_intensity = 0.35
	_env.glow_bloom = 0.0
	_env.glow_hdr_threshold = 1.3
	_env.ssao_radius = 1.5
	_env.ssao_intensity = 1.6
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)


## Applies Settings.graphics (Light, Balanced, High) and the shadow setting.
func apply_graphics() -> void:
	apply_shadows()
	var level := Settings.graphics
	_env.glow_enabled = level >= 1
	_env.ssao_enabled = level >= 2 and Settings.current_renderer() == "forward_plus"
	var vp := get_viewport()
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][level]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	_terrain_mat.set_shader_parameter("forest_floor", 0.5 if level == 0 else 0.85)
	var near_range: float = [200.0, 500.0, 900.0][level]
	var woods_range: float = [1400.0, 4000.0, 5500.0][level]
	var far_range: float = [2600.0, 4000.0, 5500.0][level]
	for t in _tree_nodes:
		var g: GeometryInstance3D = t[0]
		if t[1]:
			g.visibility_range_end = near_range
		else:
			g.visibility_range_begin = near_range
			g.visibility_range_end = woods_range if t[2] else far_range
	_clouds.visible_instance_count = _clouds.instance_count if level >= 1 else _clouds.instance_count / 2


## Shadow quality from Settings.shadows: Off, Low (1 split, 150 m), High (2 splits, 250 m).
func apply_shadows() -> void:
	sun.shadow_enabled = Settings.shadows > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if Settings.shadows >= 2 else DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 250.0 if Settings.shadows >= 2 else 150.0


# ---------------------------------------------------------------- terrain

func _build_terrain() -> void:
	const CHUNK := 40
	var step := terrain_size / terrain_cells
	var half := terrain_size * 0.5
	var side := terrain_cells + 1
	var heights := PackedFloat32Array()
	heights.resize(side * side)
	var cover := PackedFloat32Array()   # height + forest, for the shaders
	cover.resize(side * side * 2)
	for iz in side:
		for ix in side:
			var x := ix * step - half
			var z := iz * step - half
			var i := iz * side + ix
			heights[i] = height_at(x, z)
			cover[i * 2] = heights[i]
			cover[i * 2 + 1] = forest_at(x, z, heights[i])
	_map_tex = ImageTexture.create_from_image(Image.create_from_data(side, side, false, Image.FORMAT_RGF, cover.to_byte_array()))

	_terrain_mat = _map_mat(TERRAIN_SHADER)
	var root := Node3D.new()
	root.name = "Terrain"
	add_child(root)
	# Chunks, so land behind the camera costs nothing. Neighbours share edge points.
	for cz in range(0, terrain_cells, CHUNK):
		for cx in range(0, terrain_cells, CHUNK):
			var v := PackedVector3Array()
			var n := PackedVector3Array()
			var idx := PackedInt32Array()
			for iz in range(cz, cz + CHUNK + 1):
				for ix in range(cx, cx + CHUNK + 1):
					v.append(Vector3(ix * step - half, heights[iz * side + ix], iz * step - half))
					var dx := heights[iz * side + maxi(ix - 1, 0)] - heights[iz * side + mini(ix + 1, terrain_cells)]
					var dz := heights[maxi(iz - 1, 0) * side + ix] - heights[mini(iz + 1, terrain_cells) * side + ix]
					n.append(Vector3(dx, 2.0 * step, dz).normalized())
			for iz in CHUNK:
				for ix in CHUNK:
					var a := iz * (CHUNK + 1) + ix
					var c := a + CHUNK + 1
					idx.append_array([a, a + 1, c, a + 1, c + 1, c])
			var arrays := []
			arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX] = v
			arrays[Mesh.ARRAY_NORMAL] = n
			arrays[Mesh.ARRAY_INDEX] = idx
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			mesh.surface_set_material(0, _terrain_mat)
			var mi := MeshInstance3D.new()
			mi.mesh = mesh
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # saves a lot of shadow triangles
			root.add_child(mi)


## Material for the shaders that read the height map.
func _map_mat(shader: Shader) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = shader
	m.set_shader_parameter("noise_tex", _noise_tex)
	m.set_shader_parameter("bump_tex", _bump_tex)
	m.set_shader_parameter("map_tex", _map_tex)
	m.set_shader_parameter("map_size", terrain_size)
	return m


func _build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(80000.0, 80000.0)   # past the camera's 30 km range, so no edge shows
	pm.subdivide_width = 15
	pm.subdivide_depth = 15
	var mi := MeshInstance3D.new()
	mi.mesh = pm
	mi.material_override = _map_mat(WATER_SHADER)
	mi.position.y = WATER_LEVEL
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.sorting_offset = -40000.0   # draw before clouds, wakes and smoke
	mi.name = "Water"
	add_child(mi)


# ---------------------------------------------------------------- props

func _build_trees() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 1
	var tries := 0
	var half := terrain_size * 0.48
	while tree_spots.size() < tree_count and tries < tree_count * 10:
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
		tree_spots.append(_tree_xform(rng, x, h, z))
	var woods: Array[Transform3D] = []
	tries = 0
	while woods.size() < forest_count and tries < forest_count * 8:
		tries += 1
		var x := rng.randf_range(-half, half)
		var z := rng.randf_range(-half, half)
		var h := height_at(x, z)
		if rng.randf() < forest_at(x, z, h):
			woods.append(_tree_xform(rng, x, h, z))

	var mat := ShaderMaterial.new()
	mat.shader = TREE_SHADER
	var meshes := {}
	for kind in 2:
		for near in [true, false]:
			var m: ArrayMesh = TreeMeshes.broadleaf(near) if kind == 1 else TreeMeshes.conifer(near)
			m.surface_set_material(0, mat)
			meshes[[kind, near]] = m
	var trees := Node3D.new()
	trees.name = "Trees"
	add_child(trees)
	_plant(trees, tree_spots, meshes, false)
	_plant(trees, woods, meshes, true)


func _tree_xform(rng: RandomNumberGenerator, x: float, h: float, z: float) -> Transform3D:
	var s := rng.randf_range(0.7, 1.5)
	var b := Basis().scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf() * TAU)
	return Transform3D(b, Vector3(x, h + 5.0 * s, z))


## One MultiMesh per 500 m chunk and kind of tree = one draw call each. Every chunk is
## culled on its own and swaps to a few-triangle version of its trees when far away.
func _plant(parent: Node3D, spots: Array[Transform3D], meshes: Dictionary, woods: bool) -> void:
	var chunk := 500.0
	var buckets := {}
	for t in spots:
		# Conifers higher up, broadleaf trees lower down, mixed in between.
		var mix := t.origin.y + 28.0 * sin(t.origin.x * 0.013) * cos(t.origin.z * 0.011) + fposmod(t.origin.x * 7.3, 40.0)
		var key := Vector3i(floori(t.origin.x / chunk), floori(t.origin.z / chunk), 1 if mix < 62.0 else 0)
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(t)
	for key in buckets:
		var list: Array = buckets[key]
		var centre := Vector3((key.x + 0.5) * chunk, 40.0, (key.y + 0.5) * chunk)
		for near in [true, false]:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[[key.z, near]]
			mm.instance_count = list.size()
			for i in list.size():
				var t: Transform3D = list[i]
				t.origin -= centre
				mm.set_instance_transform(i, t)
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			mmi.position = centre   # visibility ranges are measured from here
			if not near:
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(mmi)
			_tree_nodes.append([mmi, near, woods])


func _build_clouds() -> void:
	const PUFFS := 14
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	var mat := ShaderMaterial.new()
	mat.shader = CLOUD_SHADER
	mat.set_shader_parameter("noise_tex", _noise_tex)
	mat.set_shader_parameter("sun_dir", sun.basis.z)
	quad.material = mat
	_clouds = MultiMesh.new()
	_clouds.transform_format = MultiMesh.TRANSFORM_3D
	_clouds.use_custom_data = true
	_clouds.mesh = quad
	_clouds.instance_count = cloud_count * PUFFS
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 2
	var idx := 0
	for c in cloud_count:
		var centre := Vector3(rng.randf_range(-7000, 7000), rng.randf_range(620, 900), rng.randf_range(-7000, 7000))
		var size := rng.randf_range(0.6, 1.7)
		for k in PUFFS:
			# Flat base, piled up in the middle.
			var out := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf())
			var pile := (1.0 - out.length()) * rng.randf()
			var r := rng.randf_range(48.0, 80.0) * size * (1.15 - 0.45 * out.length())
			var at := centre + Vector3(out.x * 170.0, pile * 120.0 + r * 0.35, out.y * 120.0) * Vector3(size, size, size)
			_clouds.set_instance_transform(idx, Transform3D(Basis().scaled(Vector3(r, r * 0.8, r)), at))
			_clouds.set_instance_custom_data(idx, Color(clampf(0.25 + pile * 1.1, 0.0, 1.0), rng.randf(), rng.randf_range(0.65, 0.95)))
			idx += 1
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _clouds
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
	var asphalt := _surface_mat(Color(0.24, 0.24, 0.245), 0.88, 0.55)
	asphalt.set_shader_parameter("rubber", 1.0)
	var concrete := _surface_mat(Color(0.47, 0.46, 0.44), 0.9, 0.45)
	concrete.set_shader_parameter("slabs", 7.5)
	var paint := _surface_mat(Color(0.82, 0.82, 0.79), 0.75, 0.45)
	paint.set_shader_parameter("rubber", 0.8)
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
	_box("Apron", Vector3(120.0, 0.03, 160.0), Vector3(RUNWAY_HALF.x + 130.0, y - 0.005, 300.0), concrete)
	# Hangars
	var wall := _surface_mat(Color(0.66, 0.65, 0.61), 0.8, 0.3)
	var roof := _surface_mat(Color(0.36, 0.30, 0.28), 0.6, 0.5)
	var door := _surface_mat(Color(0.30, 0.33, 0.36), 0.5, 0.35)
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
