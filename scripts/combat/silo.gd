extends CombatTarget
## Enemy missile silo: a concrete pad with a round armoured hatch, a control
## hut and a fence. Every so often, when the player is near, the hatch slides
## open, a missile rises and launches into the sky (a warning, it does not
## chase you). Bullets barely scratch it while the hatch is shut (armour 0.2);
## with the hatch open it takes double damage. Bombs and missiles always do
## full damage (Damage.explode_at).

const LAUNCH_RANGE := 4500.0
const StaticMerge := preload("res://scripts/static_merge.gd")

var focus: Node3D
var _doors: Array[Node3D] = []
var _missile: Node3D
var _door := 0.0           ## 0 shut .. 1 open
var _state := "idle"       ## idle, opening, raising, launch, closing
var _timer := 0.0
var _cooldown := 0.0
var _flight: Node3D        ## missile in the air after launch
var _flight_v := 0.0
var _flight_t := 0.0
var _rng := RandomNumberGenerator.new()
var _hatch_light: MeshInstance3D

signal launched(silo)


func _ready() -> void:
	display_name = "Missile silo"
	kind = "silo"
	max_hp = 60.0
	bullet_armor = 0.2
	marker_height = 22.0
	respawn_time = 180.0
	_rng.seed = hash(name) + int(global_position.x)
	_cooldown = _rng.randf_range(15.0, 45.0)
	_build()
	add_hitbox(Vector3(0, 0.9, 0), Vector3(11.0, 1.8, 11.0))      # collar + hatch
	add_hitbox(Vector3(9.0, 2.0, 7.0), Vector3(6.0, 4.0, 5.0))    # control hut
	super._ready()


func hatch_open() -> bool:
	return _door > 0.5


func _bullet_multiplier() -> float:
	return 2.0 if hatch_open() else bullet_armor


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	_fly_missile(delta)
	if not alive:
		return
	match _state:
		"idle":
			_cooldown -= delta
			if _cooldown <= 0.0 and focus and focus.global_position.distance_to(global_position) < LAUNCH_RANGE:
				_state = "opening"
		"opening":
			_door = minf(1.0, _door + delta / 3.0)
			if _door >= 1.0:
				_state = "raising"
				_timer = 0.0
		"raising":
			_timer += delta
			_missile.visible = true
			_missile.position.y = lerpf(-12.0, -1.0, minf(1.0, _timer / 4.0))
			if _timer >= 6.0:
				_launch()
				_state = "closing"
				_timer = 0.0
		"closing":
			_timer += delta
			if _timer > 3.0:
				_door = maxf(0.0, _door - delta / 3.0)
				if _door <= 0.0:
					_state = "idle"
					_cooldown = _rng.randf_range(40.0, 70.0)
	_set_doors()


func _set_doors() -> void:
	for k in _doors.size():
		var side := -1.0 if k == 0 else 1.0
		_doors[k].position.x = side * (2.3 + _door * 4.6)
	_hatch_light.visible = _state in ["opening", "raising"]


func _launch() -> void:
	_missile.visible = false
	_missile.position.y = -12.0
	if _flight:
		_flight.queue_free()
	_flight = _make_missile()
	get_parent().add_child(_flight)
	_flight.global_position = global_position + Vector3(0, 2.0, 0)
	_flight_v = 10.0
	_flight_t = 0.0
	Fx.trail(_flight, Vector3(0, -4.5, 0), 1.6)
	Fx.explosion(get_tree(), global_position + Vector3(0, 1.0, 0), 0.8)
	launched.emit(self)


func _fly_missile(delta: float) -> void:
	if not _flight:
		return
	_flight_t += delta
	_flight_v += 35.0 * delta
	_flight.global_position += Vector3.UP * _flight_v * delta
	_flight.rotation.z = lerpf(0.0, 0.5, clampf(_flight_t / 12.0, 0.0, 1.0))
	if _flight_t > 14.0:
		_flight.queue_free()
		_flight = null


func _on_destroyed() -> void:
	_state = "idle"
	_missile.visible = false
	Fx.burning(self, Vector3(0, 1.0, 0), 1.3).name = "Wreck"
	for d in _doors:
		d.rotation_degrees.z = randf_range(-35, 35)
		d.position.y = 2.0
	get_tree().create_timer(0.6, false).timeout.connect(Fx.explosion.bind(get_tree(), global_position + Vector3(0, 6, 0), 2.5))


func _on_respawn() -> void:
	var w := get_node_or_null("Wreck")
	if w:
		w.queue_free()
	_door = 0.0
	_state = "idle"
	_cooldown = _rng.randf_range(20.0, 40.0)
	for d in _doors:
		d.rotation_degrees.z = 0.0
		d.position.y = 1.85
	_set_doors()


# ---------------------------------------------------------------- model

func _make_missile() -> Node3D:
	var m := Node3D.new()
	m.name = "Missile"
	var white := mat(Color(0.9, 0.9, 0.88), 0.5, 0.2)
	var red := mat(Color(0.7, 0.1, 0.08))
	cyl("Body", 0.9, 0.9, 9.0, Vector3(0, 0, 0), white, m, 10)
	cyl("Nose", 0.0, 0.9, 2.4, Vector3(0, 5.7, 0), red, m, 10)
	for k in 4:
		var f := box("Fin", Vector3(0.12, 1.8, 1.4), Vector3(0, -3.8, 0), red, m)
		f.position = Vector3(cos(k * PI * 0.5) * 1.0, -3.8, sin(k * PI * 0.5) * 1.0)
		f.rotation.y = -k * PI * 0.5 + PI * 0.5
	return m


func _build() -> void:
	var concrete := mat(Color(0.6, 0.6, 0.57))
	var dark_concrete := mat(Color(0.42, 0.42, 0.4))
	var steel := mat(Color(0.35, 0.38, 0.33), 0.6, 0.4)
	var black := mat(Color(0.04, 0.04, 0.05))
	var yellow := mat(Color(0.95, 0.78, 0.1))
	box("Foundation", Vector3(25.8, 10.0, 25.8), Vector3(0, -5.9, 0), dark_concrete)
	box("Pad", Vector3(26.0, 1.2, 26.0), Vector3(0, -0.4, 0), concrete)
	cyl("Collar", 5.2, 5.6, 1.8, Vector3(0, 0.9, 0), dark_concrete, null, 16)
	cyl("Shaft", 3.6, 3.6, 0.1, Vector3(0, 1.81, 0), black, null, 16)
	for k in 8:
		var a := k * TAU / 8.0
		var stripe := box("Stripe", Vector3(1.2, 0.05, 0.5), Vector3(cos(a) * 5.0, 1.82, sin(a) * 5.0), yellow if k % 2 == 0 else black)
		stripe.rotation.y = -a
	for side in [-1.0, 1.0]:
		var d := Node3D.new()
		d.position = Vector3(side * 2.3, 1.85, 0)
		add_child(d)
		box("Hatch", Vector3(4.6, 0.5, 8.0), Vector3.ZERO, steel, d)
		box("Rail", Vector3(9.5, 0.3, 0.4), Vector3(side * 4.4, -0.2, 4.4), steel)
		box("Rail", Vector3(9.5, 0.3, 0.4), Vector3(side * 4.4, -0.2, -4.4), steel)
		_doors.append(d)
	_missile = _make_missile()
	_missile.position.y = -12.0
	_missile.visible = false
	add_child(_missile)
	_hatch_light = cyl("Warning", 0.35, 0.35, 0.5, Vector3(5.8, 2.2, 5.8), glow(Color(1.0, 0.2, 0.1), 4.0))
	_hatch_light.visible = false
	# Control hut with a door, window and antenna.
	box("Hut", Vector3(6.0, 4.0, 5.0), Vector3(8.0, 2.0, 7.0), dark_concrete)
	box("HutDoor", Vector3(1.2, 2.2, 0.1), Vector3(8.0, 1.1, 4.45), steel)
	box("HutWindow", Vector3(2.0, 0.8, 0.1), Vector3(10.2, 2.8, 4.45), black)
	box("Antenna", Vector3(0.15, 6.0, 0.15), Vector3(11.0, 7.0, 8.5), steel)
	# Fence posts and rails round the pad.
	for k in 24:
		var t := k / 24.0 * 4.0
		var side := int(t)
		var f := t - side
		var p := Vector3.ZERO
		match side:
			0: p = Vector3(lerpf(-12.5, 12.5, f), 0, -12.5)
			1: p = Vector3(12.5, 0, lerpf(-12.5, 12.5, f))
			2: p = Vector3(lerpf(12.5, -12.5, f), 0, 12.5)
			3: p = Vector3(-12.5, 0, lerpf(12.5, -12.5, f))
		box("Post", Vector3(0.15, 2.0, 0.15), p + Vector3(0, 1.0, 0), steel)
	for side in 4:
		var horiz := side % 2 == 0
		var sgn := -1.0 if side < 2 else 1.0
		var pos := Vector3(0, 1.6, sgn * 12.5) if horiz else Vector3(sgn * 12.5, 1.6, 0)
		box("FenceRail", Vector3(25.0, 0.08, 0.08) if horiz else Vector3(0.08, 0.08, 25.0), pos, steel)
	# ~50 static boxes -> a few meshes (draw calls). Moving parts are kept.
	var keep: Array = [_missile, _hatch_light]
	keep.append_array(_doors)
	StaticMerge.merge(self, keep)
