extends Node3D
## Combat layer: the player's guns, all bullets, and the enemy targets placed
## round the island: warships at sea, missile silos and capturable bunkers on
## land. Shows a target counter, the nearest target and capture progress.
##
## Everything that can be hit uses the Damage interface (scripts/damage.gd),
## so bombs, rockets and missiles from other code work on these targets too.

const Bullets := preload("res://scripts/combat/bullets.gd")
const Guns := preload("res://scripts/combat/guns.gd")
const Ship := preload("res://scripts/combat/ship.gd")
const Silo := preload("res://scripts/combat/silo.gd")
const Bunker := preload("res://scripts/combat/bunker.gd")
const TouchButton := preload("res://scripts/touch_button.gd")

## Ships: [class, centre, circle radius, speed m/s, clockwise]
const SHIPS := [
	["destroyer", Vector3(6200, 0, 1500), 1200.0, 8.0, false],
	["destroyer", Vector3(-6200, 0, 2500), 1200.0, 7.0, true],
	["patrol", Vector3(2500, 0, 6000), 500.0, 12.0, false],
	["patrol", Vector3(-3000, 0, 5900), 600.0, 11.0, true],
	["patrol", Vector3(5900, 0, -3600), 550.0, 12.0, true],
	["patrol", Vector3(-5900, 0, -3800), 500.0, 10.0, false],
]
const SILO_COUNT := 4
const BUNKER_COUNT := 3
## First bunker sits beside the north end of the runway, so it can be
## captured by landing there.
const AIRFIELD_BUNKER := Vector3(115, 0, -770)

var world   ## world.gd
var plane   ## aircraft.gd
var hud     ## hud.gd (flash messages)
var bullets
var guns
var ships: Array = []
var silos: Array = []
var bunkers: Array = []

var _layer: CanvasLayer
var _score: Label
var _info: Label
var _bar: ProgressBar
var _fire_btn
var _info_timer := 0.0
var _all_clear_shown := false


func _ready() -> void:
	bullets = Bullets.new()
	bullets.name = "Bullets"
	bullets.world = world
	bullets.focus = plane
	add_child(bullets)
	guns = Guns.new()
	guns.name = "Guns"
	guns.plane = plane
	guns.bullets = bullets
	add_child(guns)
	_spawn_ships()
	_spawn_land_targets()
	_build_ui()


# ---------------------------------------------------------------- spawning

func _spawn_ships() -> void:
	for i in SHIPS.size():
		var d: Array = SHIPS[i]
		var s := Ship.new()
		s.name = "Ship%d" % i
		s.ship_class = d[0]
		s.centre = d[1]
		s.radius = d[2]
		s.speed = d[3]
		s.clockwise = d[4]
		s.angle = i * 1.3
		add_child(s)
		s.set_combat(bullets, plane)
		s.destroyed.connect(_on_destroyed)
		ships.append(s)


func _spawn_land_targets() -> void:
	var spots := find_land_spots(SILO_COUNT + BUNKER_COUNT - 1)
	var b0 := Vector3(AIRFIELD_BUNKER.x, world.height_at(AIRFIELD_BUNKER.x, AIRFIELD_BUNKER.z), AIRFIELD_BUNKER.z)
	_add_bunker(b0, 0)
	for i in spots.size():
		if i < SILO_COUNT:
			var s := Silo.new()
			s.name = "Silo%d" % i
			s.position = spots[i]
			s.rotation.y = float(i) * 0.7
			s.focus = plane
			add_child(s)
			s.destroyed.connect(_on_destroyed)
			s.launched.connect(_on_launch)
			silos.append(s)
		else:
			_add_bunker(spots[i], bunkers.size())


func _add_bunker(p: Vector3, i: int) -> void:
	var b := Bunker.new()
	b.name = "Bunker%d" % i
	b.position = p
	b.world = world
	add_child(b)
	b.set_combat(bullets, plane)
	b.captured.connect(_on_captured)
	b.message.connect(_flash)
	b.gun.destroyed.connect(_on_destroyed)
	bunkers.append(b)


## Flat-ish dry spots on the island, away from the airfield and each other.
## Deterministic (fixed seed), so the map is the same every time.
func find_land_spots(count: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var out: Array = [AIRFIELD_BUNKER]
	var tries := 0
	while out.size() < count + 1 and tries < 4000:
		tries += 1
		var x := rng.randf_range(-3000, 3000)
		var z := rng.randf_range(-3000, 3000)
		if absf(x) < 600.0 and absf(z) < 1500.0:
			continue          # airfield and its approaches
		if absf(x) < 450.0 and absf(z) < 3400.0:
			continue          # approach corridor
		var h: float = world.height_at(x, z)
		if h < 12.0:
			continue
		var lo := INF
		var hi := -INF
		for o in [Vector2(-25, -25), Vector2(25, -25), Vector2(-25, 25), Vector2(25, 25), Vector2.ZERO]:
			var hh: float = world.height_at(x + o.x, z + o.y)
			lo = minf(lo, hh)
			hi = maxf(hi, hh)
		if hi - lo > 5.0:
			continue
		var ok := true
		for p in out:
			if Vector2(p.x - x, p.z - z).length() < 1100.0:
				ok = false
				break
		if ok:
			out.append(Vector3(x, hi + 0.2, z))   # foundations reach down to the low side
	out.pop_front()
	return out


# ---------------------------------------------------------------- events

func _flash(text: String) -> void:
	if hud:
		hud.flash(text)


func _on_destroyed(t) -> void:
	match t.kind:
		"ship":
			_flash("%s sunk!" % t.display_name)
		"silo":
			_flash("Missile silo destroyed!")
		"gun":
			pass   # the bunker says what to do next
	_check_all_clear()


func _on_captured(_b) -> void:
	_flash("Bunker captured! (%d / %d)" % [captured_count(), bunkers.size()])
	_check_all_clear()


func _on_launch(s) -> void:
	if plane and plane.global_position.distance_to(s.global_position) < 6000.0:
		_flash("Missile launch! Shoot the silo while its hatch is open")


func _check_all_clear() -> void:
	if not _all_clear_shown and ships_left() == 0 and silos_left() == 0 and captured_count() == bunkers.size():
		_all_clear_shown = true
		_flash("All targets cleared. Great flying!")


func ships_left() -> int:
	return ships.filter(func(s): return s.alive).size()


func silos_left() -> int:
	return silos.filter(func(s): return s.alive).size()


func captured_count() -> int:
	return bunkers.filter(func(b): return b.is_captured).size()


## Puts every target back (ships and silos respawn, bunkers go back to the enemy).
func reset_targets() -> void:
	for s in ships + silos:
		if not s.alive:
			s.respawn()
	for b in bunkers:
		b.reset()
	_all_clear_shown = false
	bullets.clear()


## Nearest live target (or uncaptured bunker): [node, name, distance] or [].
func nearest() -> Array:
	if not plane:
		return []
	var p: Vector3 = plane.global_position
	var best := []
	var bd := INF
	for s in ships + silos:
		if s.alive:
			var d: float = s.global_position.distance_to(p)
			if d < bd:
				bd = d
				best = [s, s.display_name, d]
	for b in bunkers:
		if not b.is_captured:
			var d: float = b.global_position.distance_to(p)
			if d < bd:
				bd = d
				best = [b, "Bunker" if not b.gun.alive else "Bunker (gun active)", d]
	return best


# ---------------------------------------------------------------- UI

func _build_ui() -> void:
	_layer = CanvasLayer.new()
	_layer.layer = 5
	add_child(_layer)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_TOP_LEFT)
	box.offset_left = 12
	box.offset_right = 400
	box.offset_top = 34   # below the FPS counter (F2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(box)
	_score = Label.new()
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_score.add_theme_font_size_override("font_size", 17)
	_score.add_theme_constant_override("outline_size", 5)
	_score.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	box.add_child(_score)
	_info = Label.new()
	_info.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_info.add_theme_font_size_override("font_size", 15)
	_info.add_theme_constant_override("outline_size", 5)
	_info.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_info.modulate = Color(1.0, 0.85, 0.7)
	box.add_child(_info)
	_bar = ProgressBar.new()
	_bar.custom_minimum_size = Vector2(300, 16)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_bar.max_value = 100.0
	_bar.visible = false
	box.add_child(_bar)
	_fire_btn = TouchButton.new()
	_fire_btn.label = "FIRE"
	_fire_btn.tint = Color(1.0, 0.3, 0.2)
	_fire_btn.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_fire_btn.offset_left = -200
	_fire_btn.offset_right = -30
	_fire_btn.offset_top = -250
	_fire_btn.offset_bottom = -130
	_fire_btn.visible = DisplayServer.is_touchscreen_available()
	_layer.add_child(_fire_btn)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and not _fire_btn.visible:
		_fire_btn.visible = true


func _process(delta: float) -> void:
	guns.trigger = _fire_btn.held
	_info_timer -= delta
	if _info_timer > 0.0:
		return
	_info_timer = 0.2
	_score.text = "Ships sunk %d/%d   Silos %d/%d   Bunkers %d/%d" % [
		ships.size() - ships_left(), ships.size(), silos.size() - silos_left(), silos.size(), captured_count(), bunkers.size()]
	var n := nearest()
	if n.is_empty() or plane.crashed_flag:
		_info.text = ""
	else:
		var to: Vector3 = n[0].global_position - plane.global_position
		var brg := fposmod(rad_to_deg(atan2(to.x, -to.z)), 360.0)
		var rel := wrapf(brg - plane.heading, -180.0, 180.0)
		var arrow := "↑" if absf(rel) < 20.0 else ("→" if rel > 0.0 and rel < 160.0 else ("←" if rel < 0.0 and rel > -160.0 else "↓"))
		_info.text = "Nearest: %s  %s  %s %03d°" % [n[1], _dist(n[2]), arrow, int(brg)]
	_bar.visible = false
	for b in bunkers:
		if b.capturing():
			_bar.visible = true
			_bar.value = b.progress * 100.0
			_info.text = "Capturing %s... stay low inside the ring" % b.display_name.to_lower()


func _dist(m: float) -> String:
	if Settings.metric_units:
		return "%.1f km" % (m / 1000.0)
	return "%.1f nm" % (m / 1852.0)
