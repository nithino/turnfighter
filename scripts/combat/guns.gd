extends Node
## The player's forward guns. Gun positions, rate and muzzle speed come from
## the plane spec ("guns" array, body space, -Z forward); planes without one
## get DEFAULT_GUNS (two wing machine guns). Wing guns are angled to meet at
## CONVERGENCE metres ahead, like real fighters. Hold Space (gamepad RB).

const DEFAULT_GUNS := [
	{"name": "MG", "pos": Vector3(-2.4, -0.25, -0.6), "rate": 900.0, "speed": 850.0, "damage": 1.0},
	{"name": "MG", "pos": Vector3(2.4, -0.25, -0.6), "rate": 900.0, "speed": 850.0, "damage": 1.0},
]
const CONVERGENCE := 300.0
const SPREAD_DEG := 0.25

var plane      ## aircraft.gd
var bullets    ## bullets.gd
var trigger := false   ## set by touch controls or tests; ORed with the key
var _cool: Array[float] = []
var _rng := RandomNumberGenerator.new()


func guns() -> Array:
	if plane and plane.spec:
		return plane.spec.get("guns", DEFAULT_GUNS)
	return DEFAULT_GUNS


func firing() -> bool:
	return trigger or Input.is_action_pressed("fire_guns")


func _physics_process(dt: float) -> void:
	if not plane or not bullets or plane.crashed_flag or get_tree().paused:
		return
	var list := guns()
	if _cool.size() != list.size():
		_cool.resize(list.size())
		for i in list.size():
			_cool[i] = float(i) / list.size() * 0.05   # stagger the guns
	if not firing():
		return
	var b: Basis = plane.global_basis
	for i in list.size():
		var g: Dictionary = list[i]
		_cool[i] -= dt
		var interval := 60.0 / float(g.get("rate", 900.0))
		while _cool[i] <= 0.0:
			_cool[i] += interval
			var p: Vector3 = g.get("pos", Vector3.ZERO)
			var aim := (Vector3(0, 0, -CONVERGENCE) - Vector3(p.x, p.y, 0.0)).normalized()
			aim = aim.rotated(Vector3.UP, deg_to_rad(_rng.randf_range(-SPREAD_DEG, SPREAD_DEG)))
			aim = aim.rotated(Vector3.RIGHT, deg_to_rad(_rng.randf_range(-SPREAD_DEG, SPREAD_DEG)))
			var muzzle: Vector3 = plane.global_position + b * p
			var vel: Vector3 = plane.velocity + (b * aim) * float(g.get("speed", 850.0))
			bullets.spawn(muzzle, vel, float(g.get("damage", 1.0)), 0, plane)
