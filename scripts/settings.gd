extends Node
## Global settings (autoload "Settings").
## - Registers input actions in code (easier to read and change than project.godot).
## - Switches renderer between Mobile and Compatibility via a user override file.
## - Holds test options the HUD changes (aircraft detail, render scale, extra planes).

const OVERRIDE_PATH := "user://renderer_override.cfg"
const LOG_PATH := "user://benchmark_log.txt"

## Placeholder aircraft detail presets, roughly matching the plan's triangle budgets.
## "segments" drives the radial resolution of the placeholder meshes.
const DETAIL_PRESETS := [
	{"name": "Low (~1k tris)", "segments": 12},
	{"name": "Flight (~10k tris)", "segments": 40},
	{"name": "Hangar (~54k tris)", "segments": 96},
]

var detail_index := 1
var render_scale := 1.0

signal detail_changed


func _ready() -> void:
	_register_inputs()


# ---------------------------------------------------------------- input map

func _register_inputs() -> void:
	# action: [keys...], [joy axis, direction] or null
	_add_action("pitch_up", [KEY_S, KEY_DOWN], [JOY_AXIS_LEFT_Y, 1.0])
	_add_action("pitch_down", [KEY_W, KEY_UP], [JOY_AXIS_LEFT_Y, -1.0])
	_add_action("roll_left", [KEY_A, KEY_LEFT], [JOY_AXIS_LEFT_X, -1.0])
	_add_action("roll_right", [KEY_D, KEY_RIGHT], [JOY_AXIS_LEFT_X, 1.0])
	_add_action("yaw_left", [KEY_Q], [JOY_AXIS_RIGHT_X, -1.0])
	_add_action("yaw_right", [KEY_E], [JOY_AXIS_RIGHT_X, 1.0])
	_add_action("throttle_up", [KEY_SHIFT, KEY_SPACE], [JOY_AXIS_TRIGGER_RIGHT, 1.0])
	_add_action("throttle_down", [KEY_CTRL, KEY_C], [JOY_AXIS_TRIGGER_LEFT, 1.0])
	_add_action("reset_plane", [KEY_R], null, JOY_BUTTON_BACK)
	_add_action("toggle_hud", [KEY_F1, KEY_H], null, JOY_BUTTON_START)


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
