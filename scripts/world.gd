extends Node3D
## Builds the low-poly test world in code: flat-shaded terrain, water, trees,
## rocks, clouds and a ring course. No external assets needed.
## Later this gets replaced by scenery modelled in Blender (.glb).

@export var terrain_size := 3000.0      ## metres, square
@export var terrain_cells := 96         ## grid resolution (cells per side)
@export var height_scale := 180.0
@export var tree_count := 1500
@export var cloud_count := 60
@export var ring_count := 12
@export var seed_value := 1234

var noise := FastNoiseLite.new()
var rings: Array[Node3D] = []

const WATER_LEVEL := 0.0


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


## Terrain height at world x/z. Used by trees and by the plane for crash checks.
func height_at(x: float, z: float) -> float:
	var h := noise.get_noise_2d(x, z) * height_scale + 40.0
	# Flatten a valley near the start so new players have room.
	var d := Vector2(x, z).length()
	var flat := clampf(d / 500.0, 0.0, 1.0)
	return lerpf(10.0, h, flat)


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
	env.fog_density = 0.00025
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 250.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	add_child(sun)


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
	pm.size = Vector2(terrain_size * 3.0, terrain_size * 3.0)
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

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = cone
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
		var s := rng.randf_range(0.7, 1.5)
		var b := Basis().scaled(Vector3(s, s, s)).rotated(Vector3.UP, rng.randf() * TAU)
		placed.append(Transform3D(b, Vector3(x, h + 5.0 * s, z)))
	mm.instance_count = placed.size()
	for i in placed.size():
		mm.set_instance_transform(i, placed[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.name = "Trees"
	add_child(mmi)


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
		var centre := Vector3(rng.randf_range(-1400, 1400), rng.randf_range(260, 420), rng.randf_range(-1400, 1400))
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
	torus.inner_radius = 14.0
	torus.outer_radius = 17.0
	torus.rings = 24
	torus.ring_segments = 6
	for i in ring_count:
		var ang := float(i) / ring_count * TAU
		var r := 700.0
		var x := cos(ang) * r
		var z := sin(ang) * r
		var y := maxf(height_at(x, z), WATER_LEVEL) + 60.0 + 20.0 * sin(ang * 3.0)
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
		if r.global_position.distance_to(pos) < 16.0:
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
