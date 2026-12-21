extends Node
## Takes screenshots of the combat targets (needs a real renderer, not --headless).
## Run: godot --path . -- --test-script=res://tools/shots/combat_shots.gd
## Writes PNGs to user://shots/ and prints the path.
var main
var cam: Camera3D
var t := 0
var shot := 0
var c

func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	c = main.combat
	cam = Camera3D.new()
	cam.far = 20000.0
	cam.fov = 60.0
	main.add_child(cam)
	cam.make_current()
	DirAccess.make_dir_recursive_absolute("user://shots")
	get_tree().physics_frame.connect(_tick)

func _hold_plane(pos: Vector3, look: Vector3):
	var p = main.plane
	p.set_physics_process(false)
	p.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
	p.velocity = (look - pos).normalized() * 80.0

func _save(name: String):
	var img := get_viewport().get_texture().get_image()
	var path := "user://shots/%s.png" % name
	img.save_png(path)
	print("SHOT ", ProjectSettings.globalize_path(path))

func _tick():
	t += 1
	main.input.set_physics_process(false)
	var ship = c.ships[0]
	var silo = c.silos[1]
	var bunker = c.bunkers[1]
	if t < 200:
		# 1: firing at a destroyer from behind the plane.
		var target: Vector3 = ship.global_transform * Vector3(0, 4, 0)
		var side: Vector3 = ship.global_basis.x
		var pp := target + side * 380.0 + Vector3.UP * 45.0
		_hold_plane(pp, target)
		c.guns.trigger = t > 150 and t < 196 and ship.hp > 20.0
		cam.global_transform = Transform3D(Basis.looking_at(target - (pp + (pp - target).normalized() * 25.0 + Vector3.UP * 4.0), Vector3.UP), pp + (pp - target).normalized() * 25.0 + Vector3.UP * 4.0)
		if t == 195: _save("combat-1-guns-on-destroyer")
	elif t < 420:
		c.guns.trigger = false
		if t == 200:
			ship.take_damage(500.0, ship.global_position, null, "blast")
		var target: Vector3 = ship.global_position + Vector3(0, 5, 0)
		var cp: Vector3 = target + ship.global_basis.x * 160.0 + ship.global_basis.z * 90.0 + Vector3.UP * 45.0
		cam.global_transform = Transform3D(Basis.looking_at(target - cp, Vector3.UP), cp)
		main.plane.global_position = target + Vector3(0, 600, 0)
		if t == 260: _save("combat-2-destroyer-hit")
		if t == 419: _save("combat-3-destroyer-sinking")
	elif t < 1700:
		# Silo: open the hatch and raise the missile.
		if t == 420:
			silo._cooldown = 0.0
		main.plane.global_position = silo.global_position + Vector3(400, 300, 400)
		var cp: Vector3 = silo.global_position + Vector3(38, 22, 30)
		cam.global_transform = Transform3D(Basis.looking_at(silo.global_position + Vector3(0, 4, 0) - cp, Vector3.UP), cp)
		if silo._state == "raising" and silo._timer > 4.5 and shot == 0:
			shot = 1
			_save("combat-4-silo-launch")
		if silo._state == "closing" and shot == 1:
			var cp2: Vector3 = silo.global_position + Vector3(90, 15, 90)
			cam.global_transform = Transform3D(Basis.looking_at(silo.global_position + Vector3(0, 70, 0) - cp2, Vector3.UP), cp2)
			if silo._timer > 1.5:
				shot = 2
				_save("combat-5-missile-away")
	elif t < 2100:
		# Bunker: gun firing at the plane, then capture.
		if t == 1700:
			main.plane.crashed_flag = false
		var bp: Vector3 = bunker.global_position
		if t < 1800:
			main.plane.global_position = bp + Vector3(500, 220, 300)
			main.plane.on_ground = false
			var cp: Vector3 = bp + Vector3(-45, 25, 40)
			cam.global_transform = Transform3D(Basis.looking_at(bp + Vector3(0, 5, 0) - cp, Vector3.UP), cp)
			if t == 1799: _save("combat-6-bunker")
		else:
			if t == 1800:
				bunker.gun.take_damage(100.0, bunker.gun.global_position, null, "blast")
			main.plane.global_position = bp + Vector3(120, 45, 0)
			main.plane.agl = 45.0
			var cp: Vector3 = bp + Vector3(380, 160, 260)
			cam.global_transform = Transform3D(Basis.looking_at(bp - cp, Vector3.UP), cp)
			if t == 2000: _save("combat-7-capturing")
	else:
		get_tree().quit()
