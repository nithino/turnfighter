extends Node3D
## Stand-in for enemy aircraft in the stress test: flies a fixed banked circle.
## No physics or AI cost, so the test measures rendering, not game logic.

var centre := Vector3.ZERO
var radius := 300.0
var height := 150.0
var speed := 50.0
var angle := 0.0


func _physics_process(delta: float) -> void:
	angle += speed / radius * delta
	var p := centre + Vector3(cos(angle) * radius, height + sin(angle * 2.0) * 15.0, sin(angle) * radius)
	var tangent := Vector3(-sin(angle), 0, cos(angle))
	look_at_from_position(p, p + tangent, Vector3.UP)
	rotate_object_local(Vector3.FORWARD, deg_to_rad(25.0))  # bank into the turn
