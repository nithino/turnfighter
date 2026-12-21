extends Node3D
## Anti-aircraft gun: turns toward the player's plane when it is in range and
## fires bursts of red tracers. For now the tracers are only a warning (the
## plane has no damage model), and the aim is deliberately a little off.
## Build it with build(), then the owner sets `bullets`, `focus` and `active`.

var bullets    ## bullets.gd
var focus: Node3D
var active := true
var range_m := 1400.0
var rate := 8.0              ## rounds per second during a burst
var muzzle_speed := 750.0
var _yaw: Node3D
var _pitch: Node3D
var _burst := 0.0
var _pause := 1.0
var _cool := 0.0
var _rng := RandomNumberGenerator.new()


func build(metal: Material, size := 1.0) -> void:
	_rng.randomize()
	_yaw = Node3D.new()
	add_child(_yaw)
	var base := MeshInstance3D.new()
	var bc := CylinderMesh.new()
	bc.top_radius = 0.9 * size
	bc.bottom_radius = 1.1 * size
	bc.height = 0.8 * size
	bc.radial_segments = 10
	base.mesh = bc
	base.material_override = metal
	base.position.y = 0.4 * size
	_yaw.add_child(base)
	_pitch = Node3D.new()
	_pitch.position.y = 1.0 * size
	_yaw.add_child(_pitch)
	var shield := BoxMesh.new()
	shield.size = Vector3(1.6, 0.9, 0.3) * size
	var sh := MeshInstance3D.new()
	sh.mesh = shield
	sh.material_override = metal
	sh.position.z = -0.3 * size
	_pitch.add_child(sh)
	for sx in [-0.3, 0.3]:
		var barrel := CylinderMesh.new()
		barrel.top_radius = 0.07 * size
		barrel.bottom_radius = 0.09 * size
		barrel.height = 2.4 * size
		barrel.radial_segments = 6
		var bm := MeshInstance3D.new()
		bm.mesh = barrel
		bm.material_override = metal
		bm.rotation_degrees.x = -90
		bm.position = Vector3(sx * size, 0.1 * size, -1.4 * size)
		_pitch.add_child(bm)


func _physics_process(dt: float) -> void:
	if not active or not focus or not is_instance_valid(focus) or focus.get("crashed_flag"):
		return
	var to := focus.global_position - _pitch.global_position
	var dist := to.length()
	if dist > range_m * 1.5:
		return
	# Turn toward the target (yaw about the mount, pitch the barrels).
	var local := global_transform.basis.inverse() * to
	var want_yaw := atan2(-local.x, -local.z)
	_yaw.rotation.y = lerp_angle(_yaw.rotation.y, want_yaw, minf(1.0, dt * 2.5))
	var want_pitch := clampf(atan2(local.y, Vector2(local.x, local.z).length()), deg_to_rad(-5), deg_to_rad(85))
	_pitch.rotation.x = lerpf(_pitch.rotation.x, want_pitch, minf(1.0, dt * 2.5))
	# Holds fire while the plane is on the ground (taxiing, take-off runs).
	if dist > range_m or not bullets or focus.get("on_ground"):
		return
	if _burst <= 0.0:
		_pause -= dt
		if _pause <= 0.0:
			_burst = _rng.randf_range(1.0, 2.0)
			_pause = _rng.randf_range(1.5, 3.5)
		return
	_burst -= dt
	_cool -= dt
	while _cool <= 0.0:
		_cool += 1.0 / rate
		var dir := -_pitch.global_basis.z
		# Lead the target a little, but not enough: tracers pass near the plane.
		var tv: Vector3 = focus.get("velocity") if focus.get("velocity") != null else Vector3.ZERO
		var aim := (focus.global_position + tv * (dist / muzzle_speed) * 0.6
			+ Vector3(_rng.randf_range(-25, 25), _rng.randf_range(-15, 25), _rng.randf_range(-25, 25)))
		dir = (aim - _pitch.global_position).normalized()
		bullets.spawn(_pitch.global_position + dir * 2.5, dir * muzzle_speed, 0.0, 1, self, 3.0)
