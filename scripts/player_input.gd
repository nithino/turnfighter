extends Node
## Reads keyboard / gamepad / touch and writes the controls of one aircraft.
## Kept separate from the flight model so that, in multiplayer, a remote
## player's aircraft can be driven by network data instead of this node.

signal message(text: String)

const MouseAim := preload("res://scripts/mouse_aim.gd")

var aim := MouseAim.new()  ## where the mouse points (camera_rig.gd moves it)

var plane  ## aircraft.gd

## Set by on-screen touch controls each frame (-1..1). Added to the other inputs.
var touch_pitch := 0.0
var touch_roll := 0.0
var touch_throttle := 0.0

## Keyboard keys are on/off, so the stick moves toward them at this rate (per second).
const STICK_RATE := 3.5


var _stick := Vector3.ZERO  ## pitch, roll, yaw from keys, gamepad and touch


## True while the mouse steers: turned on, and the game holds the mouse pointer.
func mouse_steering() -> bool:
	return Settings.mouse_steer and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## After a spawn: centre the stick and put the aim point ahead of the plane.
func reset() -> void:
	_stick = Vector3.ZERO
	aim.reset(plane)
	grab_mouse()


## Take the mouse pointer for steering (not on touch screens or while a menu is open).
func grab_mouse() -> void:
	if Settings.mouse_steer and not DisplayServer.is_touchscreen_available() and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func toggle_mouse_steer() -> void:
	Settings.mouse_steer = not Settings.mouse_steer
	Settings.save_settings()
	aim.reset(plane)
	if Settings.mouse_steer:
		grab_mouse()
	else:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _physics_process(delta: float) -> void:
	if not plane or plane.crashed_flag:
		return
	var tp := clampf(Input.get_axis("pitch_down", "pitch_up") + touch_pitch, -1.0, 1.0)
	var tr := clampf(Input.get_axis("roll_left", "roll_right") + touch_roll, -1.0, 1.0)
	var ty := Input.get_axis("yaw_left", "yaw_right")
	_stick.x = move_toward(_stick.x, tp, STICK_RATE * delta)
	_stick.y = move_toward(_stick.y, tr, STICK_RATE * 1.3 * delta)
	_stick.z = move_toward(_stick.z, ty, STICK_RATE * delta)
	if mouse_steering() and _stick.length() < 0.02:
		aim.fly(plane, delta)
	else:
		# Keys, gamepad and touch win over the mouse; the aim point waits at the nose.
		plane.in_pitch = _stick.x
		plane.in_roll = _stick.y
		plane.in_yaw = _stick.z
		aim.reset(plane)

	var thr := Input.get_axis("throttle_down", "throttle_up") + touch_throttle
	plane.throttle = clampf(plane.throttle + thr * 0.45 * delta, 0.0, 1.0)
	plane.brakes = Input.get_action_strength("brakes")
	var trim_in := Input.get_axis("trim_down", "trim_up")
	plane.trim = clampf(plane.trim + trim_in * 0.35 * delta, -1.0, 1.0)
	plane.auto_rudder = Settings.auto_rudder


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_mouse_steer"):
		toggle_mouse_steer()
		message.emit("Mouse steering " + ("ON: point where you want to fly" if Settings.mouse_steer else "OFF"))
		return
	# Browsers and window switches release the pointer; a click takes it back.
	if event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		grab_mouse()
	if not plane or plane.crashed_flag:
		return
	if event.is_action_pressed("gear"):
		if plane.toggle_gear():
			message.emit("Gear " + ("down" if plane.gear_cmd_down else "up"))
		else:
			message.emit("Gear locked: weight on wheels")
	elif event.is_action_pressed("flaps_down"):
		plane.set_flap_notch(plane.flap_notch + 1)
		message.emit("Flaps %d°" % int(plane.spec.flap_notches[plane.flap_notch] * plane.spec.flap_max_deg))
	elif event.is_action_pressed("flaps_up"):
		plane.set_flap_notch(plane.flap_notch - 1)
		message.emit("Flaps %d°" % int(plane.spec.flap_notches[plane.flap_notch] * plane.spec.flap_max_deg))
	elif event.is_action_pressed("hook"):
		plane.hook_cmd_down = not plane.hook_cmd_down
		message.emit("Tailhook " + ("down" if plane.hook_cmd_down else "up"))
	elif event.is_action_pressed("canopy"):
		plane.canopy_cmd_open = not plane.canopy_cmd_open
		message.emit("Canopy " + ("opening" if plane.canopy_cmd_open else "closing"))
