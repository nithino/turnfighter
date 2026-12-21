extends Node
## Global settings (autoload "Settings").
## - Registers input actions in code (easier to read and change than project.godot).
## - Units (aviation or metric) and flying assists.
## - Switches renderer between Mobile and Compatibility via a user override file.
## - Holds test options the HUD changes (aircraft detail, render scale, extra planes).

const OVERRIDE_PATH := "user://renderer_override.cfg"
const LOG_PATH := "user://benchmark_log.txt"

## Placeholder aircraft detail presets, roughly matching the plan's triangle budgets.
## "segments" drives the radial resolution of the placeholder meshes.
const DETAIL_PRESETS := [
	{"name": "Low (~9k tris)", "segments": 12},
	{"name": "Normal (~22k tris)", "segments": 40},
	{"name": "High (~90k tris)", "segments": 96},
]

var detail_index := 1
var render_scale := 1.0
var metric_units := false     ## false = aviation units (knots, feet); true = km/h and metres
var auto_rudder := true       ## assist: rudder cancels sideslip automatically
var plane_id := "kestrel"     ## aircraft type the player flies (aircraft_data.gd)

signal detail_changed


func _ready() -> void:
	_register_inputs()


# ---------------------------------------------------------------- input map

func _register_inputs() -> void:
	# action: [keys...], [joy axis, direction] or null, joy button
	_add_action("pitch_up", [KEY_S, KEY_DOWN], [JOY_AXIS_LEFT_Y, 1.0])
	_add_action("pitch_down", [KEY_W, KEY_UP], [JOY_AXIS_LEFT_Y, -1.0])
	_add_action("roll_left", [KEY_A, KEY_LEFT], [JOY_AXIS_LEFT_X, -1.0])
	_add_action("roll_right", [KEY_D, KEY_RIGHT], [JOY_AXIS_LEFT_X, 1.0])
	_add_action("yaw_left", [KEY_Q], [JOY_AXIS_RIGHT_X, -1.0])
	_add_action("yaw_right", [KEY_E], [JOY_AXIS_RIGHT_X, 1.0])
	_add_action("throttle_up", [KEY_SHIFT, KEY_EQUAL, KEY_KP_ADD], [JOY_AXIS_TRIGGER_RIGHT, 1.0])
	_add_action("throttle_down", [KEY_CTRL, KEY_MINUS, KEY_KP_SUBTRACT], [JOY_AXIS_TRIGGER_LEFT, 1.0])
	_add_action("brakes", [KEY_B], null, JOY_BUTTON_B)
	_add_action("gear", [KEY_G], null, JOY_BUTTON_Y)
	_add_action("flaps_down", [KEY_F], null, JOY_BUTTON_DPAD_DOWN)
	_add_action("flaps_up", [KEY_V], null, JOY_BUTTON_DPAD_UP)
	_add_action("canopy", [KEY_O], null)
	_add_action("hook", [KEY_K], null, JOY_BUTTON_X)
	_add_action("release_store", [KEY_ENTER, KEY_KP_ENTER], null, JOY_BUTTON_LEFT_SHOULDER)
	_add_action("next_plane", [KEY_N], null)
	_add_action("reset_carrier", [KEY_Y], null)
	_add_action("reset_approach", [KEY_J], null)
	_add_action("trim_up", [KEY_BRACKETRIGHT], null, JOY_BUTTON_DPAD_RIGHT)
	_add_action("trim_down", [KEY_BRACKETLEFT], null, JOY_BUTTON_DPAD_LEFT)
	_add_action("camera_next", [KEY_C], null, JOY_BUTTON_RIGHT_STICK)
	_add_action("reset_plane", [KEY_R], null, JOY_BUTTON_BACK)
	_add_action("reset_air", [KEY_T], null)
	_add_action("toggle_hud", [KEY_H], null)
	_add_action("toggle_panel", [KEY_I], null)
	_add_action("toggle_perf", [KEY_F3], null)
	_add_action("toggle_units", [KEY_U], null)
	_add_action("pause", [KEY_P], null)
	_add_action("menu", [KEY_ESCAPE], null, JOY_BUTTON_START)


func _add_action(action: String, keys: Array, axis, button := -1) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)
	if axis != null:
		var jm := InputEventJoypadMotion.new()
		jm.axis = axis[0]
		jm.axis_value = axis[1]
		InputMap.action_add_event(action, jm)
	if button >= 0:
		var jb := InputEventJoypadButton.new()
		jb.button_index = button
		InputMap.action_add_event(action, jb)


# ---------------------------------------------------------------- renderer

func current_renderer() -> String:
	return RenderingServer.get_current_rendering_method()


## Writes the override file and restarts the game with the other renderer.
func toggle_renderer_and_restart() -> void:
	var next := "gl_compatibility" if current_renderer() != "gl_compatibility" else "mobile"
	var cfg := ConfigFile.new()
	cfg.set_value("rendering", "renderer/rendering_method", next)
	cfg.set_value("rendering", "renderer/rendering_method.mobile", next)
	cfg.save(OVERRIDE_PATH)
	OS.set_restart_on_exit(true, OS.get_cmdline_args())
	get_tree().quit()


# ---------------------------------------------------------------- options

func cycle_detail() -> void:
	detail_index = (detail_index + 1) % DETAIL_PRESETS.size()
	detail_changed.emit()


func detail_segments() -> int:
	return DETAIL_PRESETS[detail_index]["segments"]


func detail_name() -> String:
	return DETAIL_PRESETS[detail_index]["name"]


func append_log(line: String) -> void:
	var f := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE if FileAccess.file_exists(LOG_PATH) else FileAccess.WRITE)
	if f:
		f.seek_end()
		f.store_line(line)
		f.close()


# ---------------------------------------------------------------- units

func speed_value(ms: float) -> float:
	return ms * 3.6 if metric_units else ms * 1.94384


func speed_unit() -> String:
	return "km/h" if metric_units else "kt"


func alt_value(m: float) -> float:
	return m if metric_units else m * 3.28084


func alt_unit() -> String:
	return "m" if metric_units else "ft"


func vs_value(ms: float) -> float:
	return ms if metric_units else ms * 196.85  # m/s or feet per minute


func vs_unit() -> String:
	return "m/s" if metric_units else "ft/min"
