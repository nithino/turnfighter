extends Node
## Global settings (autoload "Settings").
## - Registers input actions in code (easier to read and change than project.godot).
## - Units (aviation or metric) and flying assists.
## - Switches renderer between Mobile and Compatibility via a user override file.
## - Holds test options the HUD changes (aircraft detail, render scale, extra planes).

const OVERRIDE_PATH := "user://renderer_override.cfg"
const SETTINGS_PATH := "user://settings.cfg"
## Frame-rate limits offered in the menu (0 = no limit).
const FPS_CAPS := [0, 60, 120, 144, 165, 240]
const SHADOW_NAMES := ["Off", "Low", "High"]
## Graphics presets. Light is for PCs without a graphics card.
## [name, shadows, render scale, aircraft detail]
const GRAPHICS_PRESETS := [
	["Light", 1, 0.7, 1],
	["Balanced", 2, 1.0, 2],
	["High", 2, 1.0, 2],
]
const LOG_PATH := "user://benchmark_log.txt"

## Placeholder aircraft detail presets, roughly matching the plan's triangle budgets.
## "segments" drives the radial resolution of the placeholder meshes.
## Godot also builds automatic LODs for the big parts, so High and Ultra cost
## much less once the plane is more than a few metres from the camera.
const DETAIL_PRESETS := [
	{"name": "Low", "segments": 12},
	{"name": "Normal", "segments": 32},
	{"name": "High", "segments": 64},
	{"name": "Ultra", "segments": 112},
]

var detail_index := 2
var render_scale := 1.0
var metric_units := false     ## false = aviation units (knots, feet); true = km/h and metres
var auto_rudder := true       ## assist: rudder cancels sideslip automatically
var mouse_steer := true       ## the plane turns toward the mouse aim point (X)
var plane_id := "kestrel"     ## aircraft type the player flies (aircraft_data.gd)
var vsync := false            ## off = frame rate is not tied to the monitor (needed for 120+ FPS on 60 Hz screens)
var max_fps := 0              ## 0 = unlimited
var graphics := 1             ## index into GRAPHICS_PRESETS
var shadows := 2              ## 0 off, 1 low, 2 high
var show_fps := true          ## small FPS counter in the corner

signal detail_changed
signal graphics_changed


func _ready() -> void:
	_register_inputs()
	load_settings()
	apply_display()


# ---------------------------------------------------------------- display / saved settings

func apply_display() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = max_fps


func toggle_vsync() -> void:
	vsync = not vsync
	apply_display()
	save_settings()


func cycle_fps_cap() -> void:
	var i := FPS_CAPS.find(max_fps)
	max_fps = FPS_CAPS[(i + 1) % FPS_CAPS.size()]
	apply_display()
	save_settings()


func fps_cap_name() -> String:
	return "Unlimited" if max_fps == 0 else str(max_fps)


func cycle_shadows() -> void:
	shadows = (shadows + 1) % SHADOW_NAMES.size()
	graphics_changed.emit()
	save_settings()


## Sets a preset and the options that belong to it. They can still be changed one by one.
func set_graphics(level: int) -> void:
	graphics = level
	shadows = GRAPHICS_PRESETS[level][1]
	render_scale = GRAPHICS_PRESETS[level][2]
	get_viewport().scaling_3d_scale = render_scale
	if detail_index != GRAPHICS_PRESETS[level][3]:
		detail_index = GRAPHICS_PRESETS[level][3]
		detail_changed.emit()
	graphics_changed.emit()


func cycle_graphics() -> void:
	set_graphics((graphics + 1) % GRAPHICS_PRESETS.size())
	save_settings()


func graphics_name() -> String:
	return GRAPHICS_PRESETS[graphics][0]


func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "graphics", graphics)
	cfg.set_value("display", "vsync", vsync)
	cfg.set_value("display", "max_fps", max_fps)
	cfg.set_value("display", "shadows", shadows)
	cfg.set_value("display", "show_fps", show_fps)
	cfg.set_value("display", "render_scale", render_scale)
	cfg.set_value("display", "detail", detail_index)
	cfg.set_value("flight", "metric_units", metric_units)
	cfg.set_value("flight", "auto_rudder", auto_rudder)
	cfg.set_value("flight", "mouse_steer", mouse_steer)
	cfg.save(SETTINGS_PATH)


func load_settings() -> void:
	var cfg := ConfigFile.new()
	var found := cfg.load(SETTINGS_PATH) == OK
	if not cfg.has_section_key("display", "graphics"):
		# First start with presets: anything but a separate graphics card gets Light.
		var card := RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU
		set_graphics(1 if card else 0)
		for key in ["shadows", "render_scale", "detail"]:
			if cfg.has_section_key("display", key):
				cfg.erase_section_key("display", key)
	if not found:
		return
	graphics = clampi(cfg.get_value("display", "graphics", graphics), 0, GRAPHICS_PRESETS.size() - 1)
	vsync = cfg.get_value("display", "vsync", vsync)
	max_fps = cfg.get_value("display", "max_fps", max_fps)
	shadows = cfg.get_value("display", "shadows", shadows)
	show_fps = cfg.get_value("display", "show_fps", show_fps)
	render_scale = cfg.get_value("display", "render_scale", render_scale)
	detail_index = clampi(cfg.get_value("display", "detail", detail_index), 0, DETAIL_PRESETS.size() - 1)
	metric_units = cfg.get_value("flight", "metric_units", metric_units)
	auto_rudder = cfg.get_value("flight", "auto_rudder", auto_rudder)
	mouse_steer = cfg.get_value("flight", "mouse_steer", mouse_steer)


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
	_add_action("next_plane", [KEY_M], null)
	_add_action("fire_guns", [KEY_SPACE], null, JOY_BUTTON_RIGHT_SHOULDER)
	_add_action("reset_targets", [KEY_N], null)
	_add_action("reset_carrier", [KEY_Y], null)
	_add_action("reset_approach", [KEY_J], null)
	_add_action("trim_up", [KEY_BRACKETRIGHT], null, JOY_BUTTON_DPAD_RIGHT)
	_add_action("trim_down", [KEY_BRACKETLEFT], null, JOY_BUTTON_DPAD_LEFT)
	_add_action("toggle_mouse_steer", [KEY_X], null)
	_add_action("camera_next", [KEY_C], null, JOY_BUTTON_RIGHT_STICK)
	_add_action("reset_plane", [KEY_R], null, JOY_BUTTON_BACK)
	_add_action("reset_air", [KEY_T], null)
	_add_action("toggle_hud", [KEY_H], null)
	_add_action("toggle_panel", [KEY_I], null)
	_add_action("toggle_perf", [KEY_F3], null)
	_add_action("toggle_units", [KEY_U], null)
	_add_action("pause", [KEY_P], null)
	_add_action("menu", [KEY_ESCAPE], null, JOY_BUTTON_START)
	_add_action("toggle_fps", [KEY_F2], null)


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
	save_settings()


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
