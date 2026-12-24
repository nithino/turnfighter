extends Node3D
## Entry point. Builds the world, the player's aircraft (flight model + 3D model
## + input), the camera and the UI, and handles spawning, crashes and traffic.
##
## Multiplayer later: each remote player becomes another aircraft.gd + model,
## driven by apply_state() from the network instead of a PlayerInput node.

const Aircraft := preload("res://scripts/aircraft.gd")
const AircraftModel := preload("res://scripts/aircraft_model.gd")
const ParametricModel := preload("res://scripts/parametric_model.gd")
const JetModel := preload("res://scripts/jet_model.gd")
const AircraftData := preload("res://scripts/aircraft_data.gd")
const Stores := preload("res://scripts/stores.gd")
const PlayerInput := preload("res://scripts/player_input.gd")
const CameraRig := preload("res://scripts/camera_rig.gd")
const AIPlane := preload("res://scripts/ai_plane.gd")
const World := preload("res://scripts/world.gd")
const Hud := preload("res://scripts/hud.gd")
const Combat := preload("res://scripts/combat/combat.gd")

var world
var plane      ## aircraft.gd (flight model)
var model      ## aircraft_model.gd or parametric_model.gd (visuals)
var stores     ## stores.gd (bombs, rockets, tanks)
var input      ## player_input.gd
var camera     ## camera_rig.gd
var hud
var combat     ## combat/combat.gd: guns, bullets, ships, silos, bunkers
var traffic_root: Node3D
var model_tris := 0
var _smoke: CPUParticles3D
var _refuel_msg := false

const PAINTS := [
	[Color(0.85, 0.12, 0.1), Color(0.93, 0.93, 0.9), Color(0.1, 0.2, 0.55)],
	[Color(0.95, 0.75, 0.1), Color(0.15, 0.15, 0.15), Color(0.9, 0.35, 0.05)],
	[Color(0.35, 0.4, 0.3), Color(0.55, 0.6, 0.55), Color(0.9, 0.85, 0.2)],
	[Color(0.75, 0.77, 0.8), Color(0.75, 0.77, 0.8), Color(0.1, 0.1, 0.12)],
	[Color(0.1, 0.25, 0.6), Color(0.95, 0.95, 0.95), Color(0.95, 0.3, 0.45)],
]
var _paint_index := 0


func _ready() -> void:
	world = World.new()
	world.name = "World"
	add_child(world)

	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--plane="):
			Settings.plane_id = arg.get_slice("=", 1)
	plane = Aircraft.new()
	plane.name = "Player"
	plane.world = world
	plane.plane_id = Settings.plane_id
	add_child(plane)
	_make_model()
	stores = Stores.new()
	stores.name = "Stores"
	stores.plane = plane
	stores.world = world
	add_child(stores)
	stores.load_out(model)

	input = PlayerInput.new()
	input.name = "PlayerInput"
	input.plane = plane
	add_child(input)

	traffic_root = Node3D.new()
	traffic_root.name = "Traffic"
	add_child(traffic_root)

	camera = CameraRig.new()
	camera.target = plane
	camera.model = model
	camera.input = input
	add_child(camera)
	camera.make_current()

	hud = Hud.new()
	hud.main = self
	add_child(hud)
	input.message.connect(hud.flash)
	stores.message.connect(hud.flash)

	combat = Combat.new()
	combat.name = "Combat"
	combat.world = world
	combat.plane = plane
	combat.hud = hud
	add_child(combat)

	_smoke = _make_smoke()
	add_child(_smoke)

	plane.crashed.connect(_on_crashed)
	plane.touched_down.connect(_on_touchdown)
	plane.hook_caught.connect(_on_hook_caught)
	world.wildlife.plane = plane
	world.wildlife.bird_strike.connect(_on_bird_strike)
	Settings.detail_changed.connect(_on_detail_changed)
	get_viewport().scaling_3d_scale = Settings.render_scale

	var start_air := false
	var start_mode := ""
	# Command-line options, e.g.:  -- --detail=2 --traffic=10 --scale=0.7 --air
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--detail="):
			Settings.detail_index = clampi(int(arg.get_slice("=", 1)), 0, Settings.DETAIL_PRESETS.size() - 1)
			_on_detail_changed()
		elif arg.begins_with("--graphics="):
			Settings.set_graphics(clampi(int(arg.get_slice("=", 1)), 0, Settings.GRAPHICS_PRESETS.size() - 1))
		elif arg.begins_with("--traffic="):
			add_traffic(int(arg.get_slice("=", 1)))
		elif arg.begins_with("--scale="):
			Settings.render_scale = clampf(float(arg.get_slice("=", 1)), 0.25, 1.0)
			get_viewport().scaling_3d_scale = Settings.render_scale
		elif arg == "--air":
			start_air = true
		elif arg == "--carrier":
			start_mode = "carrier"
		elif arg == "--approach":
			start_mode = "approach"
		elif arg.begins_with("--test-script="):
			# Developer hook: attach a script (e.g. an automated flight test) as a child node.
			var test_node := Node.new()
			test_node.set_script(load(arg.get_slice("=", 1)))
			test_node.set("main", self)
			add_child.call_deferred(test_node)
	if start_mode == "carrier":
		spawn_carrier()
	elif start_mode == "approach":
		spawn_carrier_approach()
	elif start_air:
		spawn_air()
	else:
		spawn_runway()


# ---------------------------------------------------------------- aircraft

func _make_model() -> void:
	if model:
		model.free()
	if plane.spec.model != "parametric":
		model = AircraftModel.new()
	elif plane.spec.shape.get("kind", "") == "jet":
		model = JetModel.new()
	else:
		model = ParametricModel.new()
	model.name = "Model"
	model.plane = plane
	model.segments = Settings.detail_segments()
	plane.add_child(model)
	model_tris = model.triangle_count()
	if camera:
		camera.model = model
		camera.snap()


## Switch the player's aircraft type and restart on the runway.
func select_plane(id: String) -> void:
	Settings.plane_id = id
	plane.set_plane(id)
	_make_model()
	stores.load_out(model)
	spawn_runway()
	hud.flash("%s (%s)" % [plane.spec.name, plane.spec.get("year", "")])


## Next / previous plane in the picker order.
func cycle_plane(step: int) -> void:
	var ids := AircraftData.all_ids()
	var i := ids.find(plane.plane_id)
	select_plane(ids[posmod(i + step, ids.size())])


# ---------------------------------------------------------------- spawning

func spawn_runway() -> void:
	_smoke.emitting = false
	hud.hide_crash()
	plane.spawn_on_ground(Vector3(0, world.FIELD_ELEVATION, world.RUNWAY_HALF.y - 45.0), 0.0)
	_after_spawn()
	hud.flash("Runway 36. Brakes are ON: tap B, then full throttle")


func spawn_air() -> void:
	_smoke.emitting = false
	hud.hide_crash()
	# 4 km south of the field, 450 m up, heading north toward runway 36.
	plane.spawn_in_air(Vector3(0, 450, 4000), 0.0, minf(85.0, plane.spec.ref_speed * 1.05))
	_after_spawn()
	hud.flash("In the air, heading for runway 36")


## On the carrier deck near the stern, facing the bow, brakes on.
func spawn_carrier() -> void:
	_smoke.emitting = false
	hud.hide_crash()
	var c = world.carrier
	c.start_straight_leg()
	var t: Transform3D = c.deck_spawn()
	var fwd := -t.basis.z
	plane.spawn_on_ground(t.origin, rad_to_deg(atan2(fwd.x, -fwd.z)))
	plane.velocity = c.point_velocity(plane.global_position)
	_after_spawn()
	if plane.spec.wheels.any(func(w): return w.name == "Tail"):
		hud.flash("On the carrier. Hold the stick back, full throttle, release B. Hold wings level against torque")
	else:
		hud.flash("On the carrier. Full throttle with brakes on, then release B")


## Lined up behind the carrier, gear, flaps and hook down, on a 3.5° glide path.
func spawn_carrier_approach() -> void:
	_smoke.emitting = false
	hud.hide_crash()
	var c = world.carrier
	c.start_straight_leg()
	var fwd: Vector3 = -c.global_basis.z
	var touch: Vector3 = c.global_transform * Vector3(0, c.DECK_Y, 100.0)
	# The ship moves while we fly in: aim at where the wires will be.
	var speed: float = plane.approach_speed()
	var dist := 1800.0
	var start := touch - fwd * dist + Vector3.UP * (dist * tan(deg_to_rad(3.5)))
	start.y = maxf(start.y, touch.y + 40.0)
	plane.spawn_in_air(start, rad_to_deg(atan2(fwd.x, -fwd.z)), speed)
	if plane.is_jet():
		# Jets come back to the ship with about a third of their fuel (landing weight).
		plane.fuel = plane.spec.fuel_max * 0.35
		plane.velocity = plane.velocity.normalized() * plane.approach_speed()
	plane.gear = 1.0
	plane.gear_cmd_down = true
	plane.flap_notch = plane.spec.flap_notches.size() - 1
	plane.flaps = 1.0
	plane.hook = 1.0
	plane.hook_cmd_down = true
	plane.throttle = 0.45
	plane.power = 0.45
	_after_spawn()
	hud.flash("Carrier approach: gear, flaps and hook down. Aim for the wires, no flare")


func _after_spawn() -> void:
	stores.load_out(model)
	input.reset()
	plane.reset_physics_interpolation()
	camera.snap()
	world.reset_rings()
	_refuel_msg = false


# ---------------------------------------------------------------- events

func _physics_process(delta: float) -> void:
	if plane.crashed_flag:
		return
	if world.check_rings(plane.global_position):
		hud.flash("Ring %d / %d!" % [world.rings_passed(), world.ring_count])
	# Refuel when stopped on the ground with the throttle closed.
	var ground_speed: float = (plane.velocity - world.surface_velocity(plane.global_position)).length()
	if plane.on_ground and ground_speed < 0.5 and plane.throttle < 0.05 and plane.fuel < plane.spec.fuel_max:
		plane.fuel = minf(plane.fuel + 15.0 * delta, plane.spec.fuel_max)
		if not _refuel_msg:
			hud.flash("Refuelling...")
			_refuel_msg = true
	elif ground_speed > 2.0:
		_refuel_msg = false


func _on_crashed(reason: String) -> void:
	hud.show_crash(reason)
	_smoke.global_position = plane.global_position
	_smoke.restart()
	_smoke.emitting = true


func _on_touchdown(sink_rate: float) -> void:
	if plane.airspeed < 15.0:
		return
	var fpm := sink_rate * 196.85
	var verdict := "Butter!" if fpm < 200.0 else ("Good landing" if fpm < 450.0 else ("Firm landing" if fpm < 700.0 else "Hard landing!"))
	var where := "" if world.on_runway(plane.global_position.x, plane.global_position.z) else "  (off the runway)"
	if plane.on_carrier:
		where = "  on the carrier" + ("" if plane.hooked else (", no wire: full power!" if plane.hook > 0.9 else ", hook is UP!"))
	hud.flash("Touchdown %d %s - %s%s" % [int(Settings.vs_value(sink_rate)), Settings.vs_unit(), verdict, where])


func _on_hook_caught(wire: int) -> void:
	var grade := "OK pass, the target wire!" if wire == 3 else ("good" if wire == 2 else "fair")
	hud.flash("Trapped! Wire %d - %s" % [wire, grade])


func _on_bird_strike() -> void:
	hud.flash("Bird strike!")


func _make_smoke() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.emitting = false
	p.amount = 80
	p.lifetime = 5.0
	var m := SphereMesh.new()
	m.radius = 1.5
	m.height = 3.0
	m.radial_segments = 8
	m.rings = 4
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.15, 0.15, 0.15, 0.6)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	m.material = mat
	p.mesh = m
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 7.0
	p.gravity = Vector3(0, 1.5, 0)
	p.scale_amount_min = 1.0
	p.scale_amount_max = 3.0
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.5, 0.1, 0.9))
	grad.set_color(1, Color(0.2, 0.2, 0.2, 0.0))
	p.color_ramp = grad
	return p


# ---------------------------------------------------------------- options

func _on_detail_changed() -> void:
	model.segments = Settings.detail_segments()
	model.rebuild()
	model_tris = model.triangle_count()
	for t in traffic_root.get_children():
		var m = t.get_child(0)
		m.segments = mini(Settings.detail_segments(), 32)
		m.rebuild()


func add_traffic(n: int) -> void:
	var rng := RandomNumberGenerator.new()
	for i in n:
		var ai := AIPlane.new()
		ai.centre = Vector3(rng.randf_range(-1500, 1500), 0, rng.randf_range(-1500, 1500))
		ai.radius = rng.randf_range(400, 1200)
		ai.height = rng.randf_range(250, 600)
		ai.speed = rng.randf_range(70, 100)
		ai.angle = rng.randf() * TAU
		var m := AircraftModel.new()
		m.segments = mini(Settings.detail_segments(), 32)
		m.idle_gear = 0.0
		var pal: Array = PAINTS[rng.randi() % PAINTS.size()]
		m.primary = pal[0]
		m.secondary = pal[1]
		m.trim = pal[2]
		ai.add_child(m)
		traffic_root.add_child(ai)


func clear_traffic() -> void:
	for c in traffic_root.get_children():
		c.queue_free()


func traffic_count() -> int:
	return traffic_root.get_child_count()


func cycle_render_scale() -> void:
	var steps := [1.0, 0.85, 0.7, 0.5]
	var i := steps.find(Settings.render_scale)
	Settings.render_scale = steps[(i + 1) % steps.size()]
	get_viewport().scaling_3d_scale = Settings.render_scale


func cycle_paint() -> void:
	_paint_index = (_paint_index + 1) % PAINTS.size()
	var p: Array = PAINTS[_paint_index]
	model.set_paint(p[0], p[1], p[2])
