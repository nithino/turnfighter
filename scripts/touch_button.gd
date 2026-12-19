extends Control
## Multi-touch hold button (normal Buttons only see the first finger,
## which is usually already on the joystick). Also works with the mouse.

signal pressed

@export var label := "BTN"
@export var tint := Color(1, 1, 1)

var held := false
var _finger := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger == -1:
			_finger = event.index
			_set_held(true)
		elif not event.pressed and event.index == _finger:
			_finger = -1
			_set_held(false)
		accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _finger == -1:
		_set_held(event.pressed)
		accept_event()


func _set_held(v: bool) -> void:
	if v and not held:
		pressed.emit()
	held = v
	queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var a := 0.55 if held else 0.25
	draw_rect(r, Color(tint, a), true)
	draw_rect(r, Color(1, 1, 1, 0.6), false, 3.0)
	var font := get_theme_default_font()
	var fs := 28
	var ts := font.get_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, -1, fs)
	draw_string(font, Vector2((size.x - ts.x) * 0.5, (size.y + ts.y * 0.6) * 0.5), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
