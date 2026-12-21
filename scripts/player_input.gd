extends Node
## Reads keyboard / gamepad / touch and writes the controls of one aircraft.
## Kept separate from the flight model so that, in multiplayer, a remote
## player's aircraft can be driven by network data instead of this node.

signal message(text: String)

var plane  ## aircraft.gd

## Set by on-screen touch controls each frame (-1..1). Added to the other inputs.
var touch_pitch := 0.0
var touch_roll := 0.0
var touch_throttle := 0.0

## Keyboard keys are on/off, so the stick moves toward them at this rate (per second).
const STICK_RATE := 3.5


func _physics_process(delta: float) -> void:
	if not plane or plane.crashed_flag:
		return
	var tp := clampf(Input.get_axis("pitch_down", "pitch_up") + touch_pitch, -1.0, 1.0)
	var tr := clampf(Input.get_axis("roll_left", "roll_right") + touch_roll, -1.0, 1.0)
	var ty := Input.get_axis("yaw_left", "yaw_right")
	plane.in_pitch = move_toward(plane.in_pitch, tp, STICK_RATE * delta)
	plane.in_roll = move_toward(plane.in_roll, tr, STICK_RATE * 1.3 * delta)
	plane.in_yaw = move_toward(plane.in_yaw, ty, STICK_RATE * delta)

	var thr := Input.get_axis("throttle_down", "throttle_up") + touch_throttle
	plane.throttle = clampf(plane.throttle + thr * 0.45 * delta, 0.0, 1.0)
	plane.brakes = Input.get_action_strength("brakes")
	var trim_in := Input.get_axis("trim_down", "trim_up")
	plane.trim = clampf(plane.trim + trim_in * 0.35 * delta, -1.0, 1.0)
	plane.auto_rudder = Settings.auto_rudder


func _unhandled_input(event: InputEvent) -> void:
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
