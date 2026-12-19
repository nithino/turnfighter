extends CanvasLayer
## HUD for the tech test: performance readout, test buttons, a 30-second
## benchmark, and touch controls (shown automatically on touch screens).

const TouchStick := preload("res://scripts/touch_stick.gd")
const TouchButton := preload("res://scripts/touch_button.gd")
const BENCH_SECONDS := 30.0

var main  ## main.gd

var _perf: Label
var _info: Label
var _flash: Label
var _flash_time := 0.0
var _panel: VBoxContainer
var _stick
var _faster
var _slower
var _touch_root: Control

var _bench_running := false
var _bench_time := 0.0
var _bench_frames: PackedFloat32Array = []
var _bench_button: Button
var _result: Label

var _fps_smooth := 60.0
var _auto_quit := false


func _ready() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_perf = _label(root, 18)
	_perf.position = Vector2(12, 8)

	_info = _label(root, 26)
	_place(_info, Control.PRESET_CENTER_TOP, -200, 8, 200, 48)
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_flash = _label(root, 40)
	_place(_flash, Control.PRESET_CENTER, -300, -120, 300, -60)
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_result = _label(root, 22)
	_place(_result, Control.PRESET_CENTER, -320, -40, 320, 160)
	_result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	# Test buttons, top right.
	_panel = VBoxContainer.new()
	_panel.custom_minimum_size = Vector2(220, 0)
	root.add_child(_panel)
	_place(_panel, Control.PRESET_TOP_RIGHT, -230, 8, -10, 8)
	_button("Aircraft detail", func(): Settings.cycle_detail())
	_button("+5 planes", func(): main.add_ai_planes(5))
	_button("Clear planes", func(): main.clear_ai_planes())
	_button("Render scale", func(): main.cycle_render_scale())
	_button("Paint", func(): main.cycle_paint())
	_button("Reset", func(): main.reset_player())
	_bench_button = _button("Benchmark 30 s", _start_benchmark)
	_button("Switch renderer", func(): Settings.toggle_renderer_and_restart())

	# Touch controls.
	_touch_root = Control.new()
	_touch_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_touch_root)
	_stick = TouchStick.new()
	_touch_root.add_child(_stick)
	_place(_stick, Control.PRESET_BOTTOM_LEFT, 30, -300, 300, -30)
	_faster = _touch_btn("FASTER", Color(0.3, 0.9, 0.4), -320)
	_slower = _touch_btn("SLOWER", Color(0.95, 0.5, 0.2), -170)
	_touch_root.visible = DisplayServer.is_touchscreen_available()

	# Run with "-- --autobench" to benchmark straight away and quit (for repeat tests).
	if "--autobench" in OS.get_cmdline_user_args():
		_auto_quit = true
		_start_benchmark.call_deferred()


func _label(parent: Control, font_size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(220, 52)  # big enough for small fingers
	b.add_theme_font_size_override("font_size", 20)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	_panel.add_child(b)
	return b


func _touch_btn(text: String, tint: Color, top: float) -> Control:
	var b = TouchButton.new()
	b.label = text
	b.tint = tint
	_touch_root.add_child(b)
	_place(b, Control.PRESET_BOTTOM_RIGHT, -200, top, -30, top + 130)
	return b


## Anchor a control to a screen corner/edge with pixel offsets from that anchor.
func _place(c: Control, preset: int, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


# ---------------------------------------------------------------- API used by main.gd

func stick_value() -> Vector2:
	return _stick.value if _touch_root.visible else Vector2.ZERO


func throttle_input() -> float:
	if not _touch_root.visible:
		return 0.0
	return (1.0 if _faster.held else 0.0) - (1.0 if _slower.held else 0.0)


func flash(text: String) -> void:
	_flash.text = text
	_flash_time = 1.5


# ---------------------------------------------------------------- per frame

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_hud"):
		_panel.visible = not _panel.visible
		_perf.visible = _panel.visible
	# Show touch controls as soon as a finger is used, even on touch laptops.
	if event is InputEventScreenTouch and not _touch_root.visible:
		_touch_root.visible = true


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	_fps_smooth = lerpf(_fps_smooth, 1.0 / maxf(delta, 0.0001), 0.05)
	var draw_calls := int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	var tris := int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	var objs := int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	var vram := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0
	var vp := get_viewport().get_visible_rect().size
	_perf.text = "FPS %d  (%.1f ms)\nDraw calls %d   Triangles %s   Objects %d\nVRAM %.0f MB   Res %dx%d @ %d%%\nRenderer: %s\nGPU: %s\nAircraft: %s, %s tris each, +%d AI planes" % [
		fps, 1000.0 / maxf(_fps_smooth, 0.001),
		draw_calls, _fmt(tris), objs,
		vram, vp.x, vp.y, int(Settings.render_scale * 100.0),
		Settings.current_renderer(),
		RenderingServer.get_video_adapter_name(),
		Settings.detail_name(), _fmt(main.model.triangle_count()) if main.model else "?", main.ai_count()]
	_info.text = "Speed %d km/h   Rings %d/%d" % [int(main.plane.speed * 3.6), main.world.rings_passed(), main.world.ring_count]

	if _flash_time > 0.0:
		_flash_time -= delta
		_flash.modulate.a = clampf(_flash_time, 0.0, 1.0)

	if _bench_running:
		_bench_frames.append(delta)
		_bench_time += delta
		_bench_button.text = "Running... %d s" % int(BENCH_SECONDS - _bench_time)
		if _bench_time >= BENCH_SECONDS:
			_finish_benchmark()


func _fmt(n: int) -> String:
	return "%.1fk" % (n / 1000.0) if n >= 1000 else str(n)


# ---------------------------------------------------------------- benchmark

func _start_benchmark() -> void:
	if _bench_running:
		return
	_result.text = ""
	_bench_frames.clear()
	_bench_time = 0.0
	_bench_running = true
	main.set_autopilot(true)


func _finish_benchmark() -> void:
	_bench_running = false
	main.set_autopilot(false)
	main.reset_player()
	_bench_button.text = "Benchmark 30 s"
	# Skip the first second (shader compile / warm-up).
	var frames: Array = Array(_bench_frames).slice(60)
	if frames.is_empty():
		return
	var total := 0.0
	for f in frames:
		total += f
	var avg_fps := frames.size() / total
	frames.sort()
	var worst_1pct: Array = frames.slice(int(frames.size() * 0.99))
	var w := 0.0
	for f in worst_1pct:
		w += f
	var low_fps := worst_1pct.size() / maxf(w, 0.0001)
	var verdict := "PASS" if low_fps >= 30.0 else "BELOW 30 FPS TARGET"
	var line := "%s | %s | %s | %s | detail=%s | ai=%d | scale=%d%% | avg %.1f fps | 1%% low %.1f fps | %s" % [
		Time.get_datetime_string_from_system(), OS.get_model_name(), RenderingServer.get_video_adapter_name(),
		Settings.current_renderer(), Settings.detail_name(), main.ai_count(), int(Settings.render_scale * 100),
		avg_fps, low_fps, verdict]
	Settings.append_log(line)
	_result.text = "Average %.0f FPS, 1%% low %.0f FPS\n%s\n(saved to benchmark_log.txt)" % [avg_fps, low_fps, verdict]
	print("BENCHMARK ", line)
	if _auto_quit:
		get_tree().quit()
