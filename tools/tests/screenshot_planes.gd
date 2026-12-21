extends Node
## Saves screenshots of every catalog plane (on the runway in orbit view, and
## in flight in chase view). Needs a real renderer (not --headless):
##   xvfb-run godot --path . -- --test-script=res://tools/tests/screenshot_planes.gd
## Output folder: env SHOT_DIR (default user://shots). SHOT_ONLY=<id> for one plane.

const AircraftData := preload("res://scripts/aircraft_data.gd")

var main
var ids := []
var dir := ""


func _ready() -> void:
	dir = OS.get_environment("SHOT_DIR")
	if dir == "":
		dir = OS.get_user_data_dir() + "/shots"
	DirAccess.make_dir_recursive_absolute(dir)
	var only := OS.get_environment("SHOT_ONLY")
	for id in AircraftData.all_ids():
		if AircraftData.get_plane(id).model == "parametric" and (only == "" or id in only.split(",")):
			ids.append(id)
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, name])
	print("saved ", name)


func _run() -> void:
	main.hud.visible = false
	for c in main.hud.get_children():
		if c is CanvasItem:
			c.visible = false
	for id in ids:
		main.select_plane(id)
		main.input.set_physics_process(false)
		var cam = main.camera
		# Parked, three-quarter front view.
		cam.mode = cam.Mode.ORBIT
		cam.look_yaw = 215.0
		cam.look_pitch = -12.0
		var length: float = main.plane.spec.published.get("length", 8.0) if main.plane.spec.has("published") else 8.0
		cam.orbit_distance = maxf(13.0, length * 1.3)
		cam.fov = 50.0
		main.plane.throttle = 0.25
		await _frames(40)
		await _shot(id + "_ground")
		# In flight, banking, from behind and above.
		main.plane.spawn_in_air(Vector3(300, 400, 2500), 30.0, main.plane.spec.ref_speed)
		main.plane.throttle = 1.0 if main.plane.is_jet() else 0.9
		main.plane.gear_cmd_down = false
		main.plane.gear = 0.0
		main.plane.in_roll = 0.35
		main.plane.in_pitch = 0.2
		cam.look_yaw = 120.0
		cam.look_pitch = -15.0
		cam.orbit_distance = maxf(12.0, length * 1.4)
		await _frames(50)
		await _shot(id + "_air")
	get_tree().quit()
