extends Node
## Screenshots of the aircraft model from several angles, for checking detail.
##   godot --path . -- --test-script=res://tools/model_shots.gd [--shots=/tmp/shots] [--detail=3]
## Saves PNGs, prints triangle counts, then quits.
var main
var _dir := "user://shots"
const VIEWS := [
	# name, camera offset (plane space), look-at point (plane space), fov
	["front34", Vector3(-7.5, 1.6, -9.0), Vector3(0, -0.2, -0.5), 40.0],
	["side", Vector3(-13.0, 0.4, 0.0), Vector3(0, -0.2, 0.0), 40.0],
	["rear34", Vector3(7.0, 3.0, 10.0), Vector3(0, 0.0, 1.0), 40.0],
	["cockpit_above", Vector3(-1.2, 2.6, 2.4), Vector3(0, 0.3, 0.7), 45.0],
	["gear", Vector3(-3.6, -1.0, -2.2), Vector3(-1.4, -1.3, 0.2), 45.0],
	["nose", Vector3(-2.6, -0.2, -6.6), Vector3(0, -0.3, -4.0), 45.0],
	["pilot_eye", Vector3(0.0, 1.04, 0.76), Vector3(0, 0.73, -1.0), 70.0],
	["top", Vector3(0.01, 16.0, 0.5), Vector3(0, 0, 0.5), 45.0],
]


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_dir = arg.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(_dir)
	await get_tree().create_timer(0.5).timeout
	main.hud.visible = false
	var plane: Node3D = main.plane
	main.input.set_physics_process(false)
	plane.brakes = 1.0
	var model = main.model
	var with_lods := 0
	var arrays := 0
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var mm: Mesh = (mi as MeshInstance3D).mesh
		if mm is ArrayMesh:
			arrays += 1
			var sd: Dictionary = RenderingServer.mesh_get_surface(mm.get_rid(), 0)
			if sd.has("lods") and (sd["lods"] as Array).size() > 0:
				with_lods += 1
	print("LODS meshes with automatic LODs: ", with_lods, " of ", arrays)
	print("MODEL tris=", model.triangle_count(), " meshes=", model.find_children("*", "MeshInstance3D", true, false).size(), " detail=", Settings.detail_name())
	var cam := Camera3D.new()
	cam.near = 0.02
	add_child(cam)
	cam.make_current()
	if OS.get_cmdline_user_args().has("--count-only"):
		get_tree().quit()
		return
	for v in VIEWS:
		var off: Vector3 = v[1]
		var look: Vector3 = v[2]
		cam.fov = v[3]
		var b: Basis = plane.global_basis
		cam.global_position = plane.global_position + b * off
		var up := b.y if (look - off).normalized().abs().y < 0.95 else b.z
		cam.look_at(plane.global_position + b * look, up)
		main.model.set_pilot_visible(v[0] != "pilot_eye")
		for i in 8:
			await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_png(_dir.path_join(String(v[0]) + ".png"))
		print("saved ", v[0])
	# Moving parts: gear up, flaps down, canopy open, controls deflected.
	plane.set_physics_process(false)
	plane.gear = 0.0
	plane.flaps = 1.0
	plane.canopy = 1.0
	plane.in_roll = 1.0
	plane.in_pitch = 1.0
	plane.in_yaw = 1.0
	plane.set("_ail_eff", 1.0)
	plane.set("_elev_eff", 1.0)
	plane.set("_rud_eff", 1.0)
	plane.global_position += Vector3(0, 3.0, 0)
	for v in [["moving_parts", Vector3(-7.5, 1.6, -9.0), Vector3(0, -0.2, -0.5), 40.0], ["belly_gear_up", Vector3(-6.0, -3.5, -6.0), Vector3(0, -0.5, -0.5), 45.0], ["nose_under", Vector3(-1.5, -2.6, -4.6), Vector3(0, -0.6, -2.6), 50.0], ["cockpit_moved", Vector3(-1.2, 2.6, 2.4), Vector3(0, 0.3, 0.7), 45.0]]:
		cam.fov = v[3]
		var b: Basis = plane.global_basis
		cam.global_position = plane.global_position + b * (v[1] as Vector3)
		cam.look_at(plane.global_position + b * (v[2] as Vector3), b.y)
		for i in 8:
			await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_dir.path_join(String(v[0]) + ".png"))
		print("saved ", v[0])
	get_tree().quit()
