extends Node3D
## Arcade flight model, tuned to be forgiving for children:
## - the plane always moves forward; throttle only changes speed
## - banking turns the plane (no stalls, no spins)
## - it levels itself when the stick is released
## - touching the ground bounces it back up instead of crashing
## All feel values are exported so they are easy to tweak in the editor.

signal ring_passed(count: int)
signal bumped

@export var min_speed := 30.0
@export var max_speed := 90.0
@export var pitch_rate := 1.4        ## rad/s at full input
@export var roll_rate := 2.4
@export var yaw_rate := 0.6
@export var bank_turn := 1.1         ## how strongly banking turns the plane
@export var auto_level := 1.6        ## how fast it levels itself (0 = off)
@export var max_bank_deg := 70.0
@export var max_pitch_deg := 60.0
@export var world_limit := 1350.0

var world  ## world.gd instance (untyped: calls height_at, check_rings)
var throttle := 0.5
var speed := 50.0

## Set by the touch controls each frame (-1..1). Added to keyboard/gamepad input.
var touch_pitch := 0.0
var touch_roll := 0.0
var touch_throttle := 0.0

var _start: Transform3D


func _ready() -> void:
	_start = global_transform


func reset_plane() -> void:
	global_transform = _start
	throttle = 0.5
	speed = lerpf(min_speed, max_speed, throttle)


func _physics_process(delta: float) -> void:
	if Input.is_action_just_pressed("reset_plane"):
		reset_plane()

	var in_pitch := Input.get_axis("pitch_down", "pitch_up") + touch_pitch
	var in_roll := Input.get_axis("roll_left", "roll_right") + touch_roll
	var in_yaw := Input.get_axis("yaw_right", "yaw_left")
	var in_thr := Input.get_axis("throttle_down", "throttle_up") + touch_throttle
	in_pitch = clampf(in_pitch, -1, 1)
	in_roll = clampf(in_roll, -1, 1)

	throttle = clampf(throttle + in_thr * 0.5 * delta, 0.0, 1.0)
	speed = lerpf(speed, lerpf(min_speed, max_speed, throttle), 1.5 * delta)

	# Current bank and pitch angles, measured against the horizon.
	var fwd := -global_basis.z
	var right := global_basis.x
	var bank := asin(clampf(-right.y, -1, 1))         # +ve = right wing down
	var pitch := asin(clampf(fwd.y, -1, 1))           # +ve = nose up

	# Roll: player input, otherwise level out. Clamp bank for kids.
	var roll_cmd := in_roll * roll_rate
	if absf(in_roll) < 0.05:
		roll_cmd = -bank * auto_level
	if absf(bank) > deg_to_rad(max_bank_deg) and signf(roll_cmd) == signf(bank):
		roll_cmd = 0.0
	# Pitch: player input, otherwise ease nose toward level.
	var pitch_cmd := in_pitch * pitch_rate
	if absf(in_pitch) < 0.05:
		pitch_cmd = -pitch * auto_level * 0.5
	if absf(pitch) > deg_to_rad(max_pitch_deg) and signf(pitch_cmd) == signf(pitch):
		pitch_cmd = 0.0

	rotate_object_local(Vector3.FORWARD, roll_cmd * delta)
	rotate_object_local(Vector3.RIGHT, pitch_cmd * delta)
	# Banking turns the plane around the world up axis (arcade "coordinated turn").
	var turn := -sin(bank) * bank_turn + in_yaw * yaw_rate
	# Soft boundary: steer back toward the middle of the map.
	var flat_pos := Vector2(global_position.x, global_position.z)
	if flat_pos.length() > world_limit:
		var to_centre := -Vector3(flat_pos.x, 0, flat_pos.y).normalized()
		var side := signf(fwd.cross(to_centre).y)
		turn += side * 0.8
	rotate(Vector3.UP, turn * delta)
	global_basis = global_basis.orthonormalized()

	global_position += -global_basis.z * speed * delta

	# Ground and ceiling.
	if world:
		var ground := maxf(world.height_at(global_position.x, global_position.z), 0.0)
		if global_position.y < ground + 3.0:
			global_position.y = ground + 3.0
			# Bounce: point the nose up a bit and level the wings.
			var level_fwd := Vector3(fwd.x, 0.35, fwd.z).normalized()
			look_at(global_position + level_fwd, Vector3.UP)
			bumped.emit()
		global_position.y = minf(global_position.y, 600.0)
		if world.check_rings(global_position):
			ring_passed.emit(world.rings_passed())
