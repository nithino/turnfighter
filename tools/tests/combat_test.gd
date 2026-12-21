extends Node
## Automated combat test: guns sink a destroyer, a bomb-style blast destroys a
## silo, bullets knock out a bunker gun, then landing beside the airfield
## bunker captures it and flying low captures another.
## Run:  godot --headless --path . --fixed-fps 120 -- --test-script=res://tools/tests/combat_test.gd
var main
var t := 0.0
var stage := "ship"
var stage_t := 0.0
var results := []
var c

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	c = main.combat
	print("targets: ships %d silos %d bunkers %d" % [c.ships.size(), c.silos.size(), c.bunkers.size()])
	for s in c.silos:
		print("  silo at %s" % s.global_position)
	for b in c.bunkers:
		print("  bunker at %s" % b.global_position)
	get_tree().physics_frame.connect(_tick)

func _ok(name: String, cond: bool, extra := ""):
	results.append([name, cond])
	print(("PASS " if cond else "FAIL ") + name + ("  " + extra if extra else ""))

## Hold the plane still in the air, nose at `target`, from `dist` metres away.
func _aim(target: Vector3, dist: float, up := 40.0):
	var p = main.plane
	var dir := Vector3(1, 0, 0.3).normalized()
	var pos := target - dir * dist + Vector3.UP * up
	p.set_physics_process(false)
	p.global_transform = Transform3D(Basis.looking_at(target - pos, Vector3.UP), pos)
	p.velocity = (target - pos).normalized() * 80.0
	p.crashed_flag = false

func _next(s: String):
	stage = s
	stage_t = 0.0
	main.combat.guns.trigger = false

func _tick():
	var dt := 1.0 / 120.0
	t += dt
	stage_t += dt
	main.input.set_physics_process(false)
	var p = main.plane
	match stage:
		"ship":
			var ship = c.ships[0]
			_aim(ship.global_transform * Vector3(0, 3, 0), 450.0)
			c.guns.trigger = true
			if not ship.alive:
				_ok("guns sink a destroyer", true, "%.1f s, %d rounds, %d hits" % [stage_t, c.bullets.fired, c.bullets.hits])
				_next("sinking")
			elif stage_t > 30.0:
				_ok("guns sink a destroyer", false, "hp %.0f after 30 s, %d rounds %d hits" % [ship.hp, c.bullets.fired, c.bullets.hits])
				_next("silo")
		"sinking":
			if stage_t > 36.0:
				_ok("wreck sank and hid", not c.ships[0].visible, "y %.1f" % c.ships[0].global_position.y)
				_ok("ships counter", c.ships_left() == c.ships.size() - 1)
				_next("silo")
		"silo":
			var s = c.silos[0]
			var hp0: float = s.hp
			s.take_damage(10.0, s.global_position, null, "bullet")
			_ok("silo hatch shut is armoured", is_equal_approx(s.hp, hp0 - 2.0), "hp %.1f" % s.hp)
			var n := Damage.explode_at(get_tree(), s.global_position + Vector3(4, 2, 0), 30.0, 120.0, p)
			_ok("bomb blast destroys a silo (Damage.explode_at)", not s.alive, "targets hit %d" % n)
			_next("gun")
		"gun":
			var b = c.bunkers[1]
			_aim(b.gun.global_position + Vector3(0, 1, 0), 350.0, 60.0)
			c.guns.trigger = true
			if not b.gun.alive:
				_ok("guns knock out a bunker gun", true, "%.1f s" % stage_t)
				_next("fly_capture")
			elif stage_t > 20.0:
				_ok("guns knock out a bunker gun", false, "hp %.1f" % b.gun.hp)
				_next("land_capture")
		"fly_capture":
			var b = c.bunkers[1]
			p.set_physics_process(false)
			p.global_position = b.global_position + Vector3(60, 50, 0)
			p.agl = 50.0
			p.on_ground = false
			if b.is_captured:
				_ok("fly low to capture a bunker", stage_t > 11.0 and stage_t < 13.5, "%.1f s" % stage_t)
				_next("land_capture")
			elif stage_t > 20.0:
				_ok("fly low to capture a bunker", false, "progress %.2f" % b.progress)
				_next("land_capture")
		"land_capture":
			var b = c.bunkers[0]
			if stage_t < dt * 1.5:
				b.gun.take_damage(100.0, b.gun.global_position, null, "blast")
				p.set_physics_process(true)
				p.spawn_on_ground(Vector3(0, main.world.FIELD_ELEVATION, -600), 0.0)
				p.brakes = 1.0
				p.throttle = 0.0
			p.brakes = 1.0
			if b.is_captured:
				_ok("land in the ring to capture a bunker", stage_t < 7.0, "%.1f s, on_ground %s" % [stage_t, p.on_ground])
				_next("reset")
			elif stage_t > 15.0:
				_ok("land in the ring to capture a bunker", false, "progress %.2f on_ground %s" % [b.progress, p.on_ground])
				_next("reset")
		"reset":
			c.reset_targets()
			_ok("reset puts everything back", c.ships_left() == c.ships.size() and c.silos_left() == c.silos.size() and c.captured_count() == 0)
			var fails := results.filter(func(r): return not r[1]).size()
			print("COMBAT TEST: %d passed, %d failed" % [results.size() - fails, fails])
			get_tree().quit(1 if fails > 0 else 0)
