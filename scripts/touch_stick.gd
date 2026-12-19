extends Control
## On-screen joystick for tablets. Works with multi-touch (tracks its own finger).
## value.x = roll (-1 left, +1 right), value.y = pitch (+1 pull back / nose up).

@export var radius := 110.0
@export var invert_y := false  ## false: drag down = nose up (like pulling a stick)

var value := Vector2.ZERO
var _finger := -1
var _knob := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(radius * 2.4, radius * 2.4)


func _centre() -> Vector2:
	return size * 0.5


func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and _finger == -1:
			_finger = event.index
			_update(event.position)
		elif not event.pressed and event.index == _finger:
			_finger = -1
			_knob = Vector2.ZERO
			value = Vector2.ZERO
			queue_redraw()
		accept_event()
	elif event is InputEventScreenDrag and event.index == _finger:
		_update(event.position)
		accept_event()


func _update(p: Vector2) -> void:
	_knob = (p - _centre()).limit_length(radius)
	var v := _knob / radius
	value = Vector2(v.x, v.y if not invert_y else -v.y)
	queue_redraw()


func _draw() -> void:
	var c := _centre()
	draw_circle(c, radius, Color(1, 1, 1, 0.18))
	draw_arc(c, radius, 0, TAU, 48, Color(1, 1, 1, 0.5), 3.0)
	draw_circle(c + _knob, radius * 0.38, Color(1, 1, 1, 0.55))
