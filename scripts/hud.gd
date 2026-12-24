extends CanvasLayer
## Game UI: head-up display, analog instrument panel, messages, crash screen,
## pause menu (Esc), help, performance overlay (F3) and touch controls.

const FlightHud := preload("res://scripts/flight_hud.gd")
const GaugePanel := preload("res://scripts/gauge_panel.gd")
const TouchStick := preload("res://scripts/touch_stick.gd")
const TouchButton := preload("res://scripts/touch_button.gd")

const HELP := """FLYING
  Mouse                      point where you want to fly (X: on / off)
  W / S  or  Up / Down      pitch (nose down / up)
  A / D  or  Left / Right   roll
  Q / E                      rudder (also steers on the ground)
  Shift / Ctrl  (or + / -)   throttle up / down
  B (hold)                   wheel brakes
  G                          landing gear up / down
  F / V                      flaps down / up (4 positions)
  [ / ]                      elevator trim
  O                          open / close canopy
  K                          tailhook down / up (carrier landings)
  Enter                      drop bombs / fire rockets / missiles
  Full throttle (100%)       afterburner on jets (AB on the HUD)
  M                          next aircraft (Esc > Aircraft to pick)

COMBAT
  Space (hold)               fire guns (gamepad RB, touch FIRE)
  Ships: shoot them until they sink. Silos: armoured, so shoot
  them while the hatch is open (or bomb them). Bunkers: shoot the
  gun on the roof, then fly low inside the red ring (or land in
  it) to capture. N puts all targets back.

VIEW
  Right mouse + move         look around the plane
  Mouse wheel                zoom      Middle click: reset view
  C                          chase / cockpit / orbit view

OTHER
  R  restart on the runway   T  start in the air
  Y  start on the carrier     J  carrier landing approach
  H  hide HUD   I  hide instruments   U  knots-feet / km/h-metres
  P  pause   F2  FPS counter   F3  performance   Esc  menu

FIRST FLIGHT
  1. Release brakes (they are on at the start: tap B).
  2. Full throttle (hold Shift). Keep straight with Q / E.
  3. At about 85 kt / 160 km/h pull back gently (S).
  4. Climb, then press G for gear up and V to raise flaps.
  WW1 planes: no brakes or flaps, fixed gear. Push the stick
  forward to lift the tail, lift off at ~45 kt.
  Jets: one notch of flaps, full throttle for afterburner,
  rotate at ~150 kt. Engines spool slowly: plan ahead.
  The F-14's wings sweep back by themselves as you speed up.
  Landing: slow to ~110 kt, gear down (G), full flaps (F x3),
  aim for the runway at ~85 kt, gently raise the nose just before touchdown.

CARRIER
  The carrier sails north of the island (follow the heading on the HUD
  marker, or press J to start lined up behind it).
  Take off: full throttle with brakes on, then release B. Pull up at the bow.
  Land: gear down, full flaps, hook down (K). Fly ~80 kt, aim for the
  wires near the back of the deck, and do NOT flare. If the hook misses,
  add full power and go around. Raise the hook (K) to free the wire."""

var main  ## main.gd

var _root: Control
var _hud
var _panel
var _perf: Label
var _hint: Label
var _flash: Label
var _flash_time := 0.0
var _crash: Label
var _menu: PanelContainer
var _menu_box: VBoxContainer
var _menu_grid: GridContainer
var _help: PanelContainer
var _pause_label: Label
var _touch_root: Control
var _stick
var _faster
var _slower
var _detail_btn: Button
var _units_btn: Button
var _rudder_btn: Button
var _mouse_btn: Button
var _scale_btn: Button
var _vsync_btn: Button
var _fpscap_btn: Button
var _graphics_btn: Button
var _shadow_btn: Button
var _fpsshow_btn: Button
var _fps_label: Label
var _fps_timer := 0.0
var _fps_smooth := 60.0
var _panel_wanted := true    ## user's I-key choice; the strip also hides in cockpit view (3D panel)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_hud = FlightHud.new()
	_hud.plane = main.plane
	_hud.camera = main.camera
	_hud.input = main.input
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_hud)
	_panel = GaugePanel.new()
	_panel.plane = main.plane
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_panel)

	_perf = _label(16)
	_perf.position = Vector2(10, 8)
	_perf.visible = false
	_fps_label = _label(18)
	_fps_label.position = Vector2(10, 8)
	_fps_label.visible = Settings.show_fps
	_hint = _label(15)
	_place(_hint, Control.PRESET_TOP_RIGHT, -470, 8, -10, 60)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hint.text = "Esc: menu and controls   C: camera\nMouse: steer   Right mouse + move: look around"
	_hint.modulate = Color(1, 1, 1, 0.75)

	_flash = _label(30)
	_place(_flash, Control.PRESET_CENTER, -400, -230, 400, -180)
	_flash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crash = _label(34)
	_place(_crash, Control.PRESET_CENTER, -500, -100, 500, 60)
	_crash.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_crash.add_theme_color_override("font_color", Color(1, 0.4, 0.3))
	_crash.visible = false
	_pause_label = _label(40)
	_place(_pause_label, Control.PRESET_CENTER, -200, -300, 200, -250)
	_pause_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pause_label.text = "PAUSED"
	_pause_label.visible = false

	_build_menu()
	_build_help()
	_build_touch()


func _label(size: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(l)
	return l


func _place(c: Control, preset: int, l: float, t: float, r: float, b: float) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = l
	c.offset_top = t
	c.offset_right = r
	c.offset_bottom = b


# ---------------------------------------------------------------- menu

func _build_menu() -> void:
	_menu = PanelContainer.new()
	_root.add_child(_menu)
	_place(_menu, Control.PRESET_CENTER, -330, -290, 330, 290)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 6)
	_menu.add_child(_menu_box)
	var title := Label.new()
	title.text = "TurnFighter"
	title.add_theme_font_size_override("font_size", 28)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu_box.add_child(title)
	# Two columns, so every button fits on a 720p screen.
	_menu_grid = GridContainer.new()
	_menu_grid.columns = 2
	_menu_grid.add_theme_constant_override("h_separation", 8)
	_menu_grid.add_theme_constant_override("v_separation", 6)
	_menu_box.add_child(_menu_grid)
	_btn("Resume", func(): toggle_menu())
	_plane_btn = _btn("", func(): _hangar.visible = not _hangar.visible; _help.visible = false)
	_btn("Restart on runway (R)", func(): toggle_menu(); main.spawn_runway())
	_btn("Start in the air (T)", func(): toggle_menu(); main.spawn_air())
	_btn("Start on the carrier (Y)", func(): toggle_menu(); main.spawn_carrier())
	_btn("Carrier landing approach (J)", func(): toggle_menu(); main.spawn_carrier_approach())
	_btn("Controls and help", func(): _help.visible = not _help.visible)
	_units_btn = _btn("", func(): Settings.metric_units = not Settings.metric_units; Settings.save_settings(); _refresh_menu())
	_rudder_btn = _btn("", func(): Settings.auto_rudder = not Settings.auto_rudder; Settings.save_settings(); _refresh_menu())
	_mouse_btn = _btn("", func(): Settings.mouse_steer = not Settings.mouse_steer; Settings.save_settings(); _refresh_menu())
	_graphics_btn = _btn("", func(): Settings.cycle_graphics(); _refresh_menu())
	_detail_btn = _btn("", func(): Settings.cycle_detail(); _refresh_menu())
	_scale_btn = _btn("", func(): main.cycle_render_scale(); Settings.save_settings(); _refresh_menu())
	_vsync_btn = _btn("", func(): Settings.toggle_vsync(); _refresh_menu())
	_fpscap_btn = _btn("", func(): Settings.cycle_fps_cap(); _refresh_menu())
	_shadow_btn = _btn("", func(): Settings.cycle_shadows(); _refresh_menu())
	_fpsshow_btn = _btn("", func(): toggle_fps_counter(); _refresh_menu())
	_btn("Change paint", func(): main.cycle_paint())
	_btn("Add 5 traffic planes", func(): main.add_traffic(5))
	_btn("Remove traffic", func(): main.clear_traffic())
	_btn("Performance overlay (F3)", func(): _perf.visible = not _perf.visible)
	_btn("Quit", func(): get_tree().quit())
	_menu.visible = false
	_refresh_menu()


func _btn(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(320, 38)
	b.add_theme_font_size_override("font_size", 17)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	_menu_grid.add_child(b)
	return b


var _plane_btn: Button
var _hangar: PanelContainer


## Aircraft picker: every plane grouped by era, with its year, country and a
## short description. Choosing one restarts on the runway.
func _build_hangar() -> void:
	var data := load("res://scripts/aircraft_data.gd")
	_hangar = PanelContainer.new()
	_root.add_child(_hangar)
	_place(_hangar, Control.PRESET_CENTER_LEFT, 20, -330, 600, 330)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_hangar.add_child(scroll)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 4)
	scroll.add_child(box)
	var title := Label.new()
	title.text = "Choose your aircraft  (M: next plane)"
	title.add_theme_font_size_override("font_size", 20)
	box.add_child(title)
	for era in data.ERAS:
		var ids: Array = data.ids_in_era(era.id)
		if ids.is_empty():
			continue
		var head := Label.new()
		head.text = era.name
		head.add_theme_font_size_override("font_size", 17)
		head.add_theme_color_override("font_color", Color(1.0, 0.8, 0.3))
		box.add_child(head)
		for id in ids:
			var sp: Dictionary = data.get_plane(id)
			var b := Button.new()
			b.text = "%s  (%s, %s)" % [sp.name, sp.get("year", ""), sp.get("country", "")]
			b.tooltip_text = sp.get("description", "")
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.custom_minimum_size = Vector2(540, 34)
			b.focus_mode = Control.FOCUS_NONE
			b.pressed.connect(func(): _hangar.visible = false; toggle_menu(); main.select_plane(id))
			box.add_child(b)
			var d := Label.new()
			d.text = "    " + sp.get("description", "")
			d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			d.custom_minimum_size = Vector2(540, 0)
			d.add_theme_font_size_override("font_size", 13)
			d.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
			box.add_child(d)
	_hangar.visible = false


func _refresh_menu() -> void:
	if not _hangar:
		_build_hangar()
	_plane_btn.text = "Aircraft: " + main.plane.spec.name
	_units_btn.text = "Units: " + ("km/h and metres" if Settings.metric_units else "knots and feet")
	_rudder_btn.text = "Auto-rudder assist: " + ("ON" if Settings.auto_rudder else "OFF")
	_mouse_btn.text = "Mouse steering (X): " + ("ON" if Settings.mouse_steer else "OFF")
	_graphics_btn.text = "Graphics: " + Settings.graphics_name()
	_detail_btn.text = "Aircraft detail: " + Settings.detail_name()
	_scale_btn.text = "Render scale: %d%%" % int(Settings.render_scale * 100.0)
	_vsync_btn.text = "VSync: " + ("ON (FPS = monitor rate)" if Settings.vsync else "OFF")
	_fpscap_btn.text = "FPS limit: " + Settings.fps_cap_name()
	_shadow_btn.text = "Shadows: " + Settings.SHADOW_NAMES[Settings.shadows]
	_fpsshow_btn.text = "FPS counter (F2): " + ("ON" if Settings.show_fps else "OFF")


func _build_help() -> void:
	_help = PanelContainer.new()
	_root.add_child(_help)
	_place(_help, Control.PRESET_CENTER_LEFT, 20, -330, 560, 330)
	var l := Label.new()
	l.text = HELP
	l.add_theme_font_size_override("font_size", 15)
	_help.add_child(l)
	_help.visible = false


func toggle_menu() -> void:
	_menu.visible = not _menu.visible
	if not _menu.visible:
		_help.visible = false
		if _hangar:
			_hangar.visible = false
	get_tree().paused = _menu.visible
	_pause_label.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	main.input.grab_mouse()  # does nothing while the menu is open
	_refresh_menu()


# ---------------------------------------------------------------- touch

func _build_touch() -> void:
	_touch_root = Control.new()
	_touch_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_touch_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_touch_root)
	_stick = TouchStick.new()
	_touch_root.add_child(_stick)
	_place(_stick, Control.PRESET_CENTER_LEFT, 30, -100, 300, 170)
	_faster = _touch_btn("THR +", Color(0.3, 0.9, 0.4), -100)
	_slower = _touch_btn("THR -", Color(0.95, 0.5, 0.2), 40)
	_touch_root.visible = DisplayServer.is_touchscreen_available()


func _touch_btn(text: String, tint: Color, top: float) -> Control:
	var b = TouchButton.new()
	b.label = text
	b.tint = tint
	_touch_root.add_child(b)
	_place(b, Control.PRESET_CENTER_RIGHT, -200, top, -30, top + 120)
	return b


# ---------------------------------------------------------------- API

func flash(text: String) -> void:
	_flash.text = text
	_flash_time = 2.0


func show_crash(reason: String) -> void:
	_crash.text = "%s\n\nR: runway     T: in the air     Y: carrier deck     J: carrier approach" % reason
	_crash.visible = true


func hide_crash() -> void:
	_crash.visible = false


# ---------------------------------------------------------------- per frame

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("menu"):
		toggle_menu()
	elif event.is_action_pressed("pause") and not _menu.visible:
		get_tree().paused = not get_tree().paused
		_pause_label.visible = get_tree().paused
	elif get_tree().paused:
		return
	elif event.is_action_pressed("toggle_hud"):
		_hud.visible = not _hud.visible
	elif event.is_action_pressed("toggle_panel"):
		_panel_wanted = not _panel_wanted
	elif event.is_action_pressed("toggle_perf"):
		_perf.visible = not _perf.visible
	elif event.is_action_pressed("toggle_fps"):
		toggle_fps_counter()
	elif event.is_action_pressed("toggle_units"):
		Settings.metric_units = not Settings.metric_units
		Settings.save_settings()
		flash("Units: " + ("km/h and metres" if Settings.metric_units else "knots and feet"))
	elif event.is_action_pressed("next_plane"):
		main.cycle_plane(1)
	elif event.is_action_pressed("reset_plane"):
		main.spawn_runway()
	elif event.is_action_pressed("reset_air"):
		main.spawn_air()
	elif event.is_action_pressed("reset_carrier"):
		main.spawn_carrier()
	elif event.is_action_pressed("reset_approach"):
		main.spawn_carrier_approach()
	elif event.is_action_pressed("reset_targets") and main.combat:
		main.combat.reset_targets()
		flash("All targets are back")
	if event is InputEventScreenTouch and not _touch_root.visible:
		_touch_root.visible = true


func _process(delta: float) -> void:
	if _panel and main and main.camera:
		_panel.visible = _panel_wanted and main.camera.mode != 1  # 1 = cockpit view
	if _touch_root.visible:
		main.input.touch_roll = _stick.value.x
		main.input.touch_pitch = _stick.value.y
		main.input.touch_throttle = (1.0 if _faster.held else 0.0) - (1.0 if _slower.held else 0.0)
	if _flash_time > 0.0:
		_flash_time -= delta
		_flash.modulate.a = clampf(_flash_time, 0.0, 1.0)
	_fps_label.visible = Settings.show_fps and not _perf.visible
	if _fps_label.visible:
		_fps_timer -= delta
		if _fps_timer <= 0.0:
			_fps_timer = 0.25
			var fps := Engine.get_frames_per_second()
			_fps_label.text = "%d FPS" % fps
			_fps_label.modulate = Color(0.4, 1.0, 0.4) if fps >= 115 else (Color(1.0, 0.9, 0.3) if fps >= 55 else Color(1.0, 0.35, 0.3))
	if _perf.visible:
		_fps_smooth = lerpf(_fps_smooth, 1.0 / maxf(delta, 0.0001), 0.05)
		var vp := get_viewport().get_visible_rect().size
		_perf.text = "FPS %d  (%.1f ms)\nDraw calls %d   Triangles %s\nVRAM %.0f MB   %dx%d @ %d%%\n%s | %s\nAircraft %s tris, %d traffic" % [
			Engine.get_frames_per_second(), 1000.0 / maxf(_fps_smooth, 0.001),
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
			_fmt(int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))),
			Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			vp.x, vp.y, int(Settings.render_scale * 100.0),
			Settings.current_renderer(), RenderingServer.get_video_adapter_name(),
			_fmt(main.model_tris), main.traffic_count()]


func toggle_fps_counter() -> void:
	Settings.show_fps = not Settings.show_fps
	Settings.save_settings()


func _fmt(n: int) -> String:
	return "%.1fk" % (n / 1000.0) if n >= 1000 else str(n)
