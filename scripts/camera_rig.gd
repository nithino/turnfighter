extends Camera3D
## Player camera with three views (C cycles):
##   Chase   - behind the plane, follows its attitude smoothly
##   Cockpit - pilot's eye, pilot model hidden
##   Orbit   - circles the plane, stays where you leave it
## Hold the RIGHT mouse button and move the mouse to look around.
## In Chase and Cockpit the view eases back to the front when you let go.
## Mouse wheel zooms (distance, or field of view in the cockpit). Middle click resets.

enum Mode { CHASE, COCKPIT, ORBIT }
const MODE_NAMES := ["Chase view", "Cockpit view", "Orbit view"]

var target: Node3D   ## aircraft.gd
var model            ## aircraft_model.gd (to hide the pilot in cockpit view)
var input            ## player_input.gd (mouse steering)
var mode := Mode.CHASE

var look_yaw := 0.0      ## degrees, + = look right
var look_pitch := 0.0    ## degrees, + = look up
var chase_distance := 16.0
var orbit_distance := 22.0
var cockpit_fov := 75.0
var chase_fov := 65.0

var _dragging := false
var _release_time := 0.0
var _frame := Basis()
const SENSITIVITY := 0.22
const STEER_SENSITIVITY := 0.07   ## degrees the aim point moves per pixel of mouse movement


func _ready() -> void:
	# Moved every rendered frame from interpolated positions, so not interpolated itself.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	near = 0.05
	far = 30000.0
	fov = chase_fov


func cycle_mode() -> String:
	mode = ((mode + 1) % 3) as Mode
	look_yaw = 0.0
	look_pitch = 0.0
	if mode == Mode.ORBIT:
		look_yaw = 150.0
		look_pitch = 12.0
	fov = cockpit_fov if mode == Mode.COCKPIT else chase_fov
	if model:
		model.set_pilot_visible(mode != Mode.COCKPIT)
	return MODE_NAMES[mode]


func snap() -> void:
	if target:
		_frame = _chase_frame(target.global_transform.basis)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if mb.pressed or Settings.mouse_steer else Input.MOUSE_MODE_VISIBLE
			if not mb.pressed:
				_release_time = 0.0
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_zoom(-1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_zoom(1.0)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_MIDDLE:
			look_yaw = 0.0
			look_pitch = 0.0
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		look_yaw = wrapf(look_yaw + mm.relative.x * SENSITIVITY, -180.0, 180.0)
		look_pitch = clampf(look_pitch - mm.relative.y * SENSITIVITY, -80.0, 85.0)
	elif event is InputEventMouseMotion and _steering():
		var sm := event as InputEventMouseMotion
		input.aim.move(sm.relative.x * STEER_SENSITIVITY, -sm.relative.y * STEER_SENSITIVITY)
	elif event.is_action_pressed("camera_next"):
		cycle_mode()


func _steering() -> bool:
	return input != null and mode != Mode.ORBIT and input.mouse_steering()


func _zoom(dir: float) -> void:
	match mode:
		Mode.CHASE:
			chase_distance = clampf(chase_distance * (1.0 + 0.12 * dir), 8.0, 90.0)
		Mode.ORBIT:
			orbit_distance = clampf(orbit_distance * (1.0 + 0.12 * dir), 8.0, 150.0)
		Mode.COCKPIT:
			cockpit_fov = clampf(cockpit_fov + 5.0 * dir, 30.0, 95.0)
			fov = cockpit_fov


func _chase_frame(b: Basis) -> Basis:
	# Follow the plane's heading and most of its pitch and roll, but keep some
	# world "up" so the horizon doesn't spin wildly.
	var fwd := -b.z
	var up := (b.y * 0.55 + Vector3.UP * 0.45).normalized()
	if absf(fwd.dot(up)) > 0.98:
		up = b.y
	return Basis.looking_at(fwd, up)


func _process(delta: float) -> void:
	if not target:
		return
	var t := target.get_global_transform_interpolated()
	var pos := t.origin
	# Ease the look offset back to the front after letting go (not in orbit view).
	if not _dragging and mode != Mode.ORBIT:
		_release_time += delta
		if _release_time > 0.8:
			var w := 1.0 - exp(-3.0 * delta)
			look_yaw = lerpf(look_yaw, 0.0, w)
			look_pitch = lerpf(look_pitch, 0.0, w)

	match mode:
		Mode.CHASE:
			if _steering() and not target.crashed_flag:
				# Look along the aim point, so the plane is seen turning toward it.
				_frame = _frame.slerp(Basis.looking_at(input.aim.direction(), Vector3.UP), 1.0 - exp(-12.0 * delta)).orthonormalized()
			else:
				_frame = _frame.slerp(_chase_frame(t.basis), 1.0 - exp(-5.0 * delta)).orthonormalized()
			var look := _frame * Basis(Vector3.UP, deg_to_rad(-look_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(look_pitch - 8.0))
			var cam_pos := pos + look * Vector3(0, 0, chase_distance) + _frame.y * 1.2
			global_transform = Transform3D(Basis.looking_at(pos + _frame.y * 1.0 - cam_pos, _frame.y), cam_pos)
		Mode.COCKPIT:
			var eye: Vector3 = target.spec.pilot_eye
			var b := t.basis * Basis(Vector3.UP, deg_to_rad(-look_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(look_pitch - 10.0))
			global_transform = Transform3D(b, pos + t.basis * eye)
		Mode.ORBIT:
			var b := Basis(Vector3.UP, deg_to_rad(-look_yaw)) * Basis(Vector3.RIGHT, deg_to_rad(-look_pitch))
			var cam_pos := pos + b * Vector3(0, 0, -orbit_distance)
			global_transform = Transform3D(Basis.looking_at(pos - cam_pos, Vector3.UP), cam_pos)
