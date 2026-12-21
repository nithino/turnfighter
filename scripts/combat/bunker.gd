extends Node3D
## Enemy bunker you can capture. A concrete pillbox with an AA gun on the
## roof and a red flag, inside a capture ring (250 m).
##   1. Knock out the gun on the roof (it is a CombatTarget, 15 hits).
##   2. Fly low (under 80 m above the ground) inside the ring: 12 s to capture.
##      Landing and stopping inside the ring is 3x faster (4 s).
## Leaving the ring slowly loses progress. Once captured the flag turns blue,
## the ring turns green, and it stays yours.

signal captured(bunker)
signal message(text: String)

const CombatTargetScript := preload("res://scripts/combat/target.gd")
const AAGun := preload("res://scripts/combat/aa_gun.gd")
const StaticMerge := preload("res://scripts/static_merge.gd")

const RADIUS := 250.0
const LOW_AGL := 80.0
const FLY_TIME := 12.0
const LAND_TIME := 4.0

@export var display_name := "Bunker"
var world      ## world.gd
var plane      ## aircraft.gd
var bullets
var gun: CombatTarget
var progress := 0.0
var is_captured := false
var _aa
var _flag: MeshInstance3D
var _flag_mat: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var marker: Label3D
var _inside := false
var _warned := false


func _ready() -> void:
	_build()
	gun = CombatTargetScript.new()
	gun.name = "Gun"
	gun.display_name = "Bunker gun"
	gun.kind = "gun"
	gun.max_hp = 15.0
	gun.marker_height = 9.0
	gun.position = Vector3(0, 4.0, 0)
	gun.add_hitbox(Vector3(0, 1.0, 0), Vector3(3.2, 2.2, 4.0))
	add_child(gun)
	_aa = AAGun.new()
	gun.add_child(_aa)
	_aa.build(CombatTarget.mat(Color(0.25, 0.28, 0.22), 0.6, 0.4), 1.0)
	_aa.range_m = 1200.0
	gun.destroyed.connect(_on_gun_destroyed)
	marker = Label3D.new()
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.fixed_size = true
	marker.no_depth_test = true
	marker.pixel_size = 0.0012
	marker.font_size = 22
	marker.outline_size = 6
	marker.render_priority = 10
	marker.position = Vector3(0, 16.0, 0)
	add_child(marker)
	_refresh_marker()


func set_combat(b, p) -> void:
	bullets = b
	plane = p
	_aa.bullets = b
	_aa.focus = p


func _on_gun_destroyed(_t) -> void:
	_aa.active = false
	_aa.visible = false
	Fx.burning(gun, Vector3(0, 0.5, 0), 0.5)
	_refresh_marker()
	message.emit("Gun destroyed! Now fly low in the ring (or land) to capture")


func _refresh_marker() -> void:
	if is_captured:
		marker.text = "★"
		marker.modulate = Color(0.3, 0.6, 1.0)
	elif gun and gun.alive:
		marker.text = ""
	else:
		marker.text = "◆ CAPTURE"
		marker.modulate = Color(1.0, 0.85, 0.2)


func _physics_process(delta: float) -> void:
	if is_captured or not plane or plane.crashed_flag:
		return
	var d := Vector2(plane.global_position.x - global_position.x, plane.global_position.z - global_position.z).length()
	var inside := d < RADIUS
	if inside and not _inside:
		_warned = false
	_inside = inside
	if not inside:
		progress = maxf(0.0, progress - delta * 0.04)
		return
	if gun.alive:
		if not _warned:
			_warned = true
			message.emit("Knock out the bunker's gun first, then capture it")
		return
	var ground_speed: float = (plane.velocity - world.surface_velocity(plane.global_position)).length() if world else plane.velocity.length()
	if plane.on_ground and ground_speed < 3.0:
		progress += delta / LAND_TIME
	elif plane.agl < LOW_AGL:
		progress += delta / FLY_TIME
	else:
		if not _warned:
			_warned = true
			message.emit("Too high to capture: fly below %d m" % int(LOW_AGL))
		return
	if progress >= 1.0:
		_capture()


## True while the player is in the ring and capture is ticking.
func capturing() -> bool:
	return _inside and not is_captured and gun and not gun.alive and progress > 0.0


func _capture() -> void:
	progress = 1.0
	is_captured = true
	_flag_mat.albedo_color = Color(0.15, 0.4, 0.95)
	_ring_mat.albedo_color = Color(0.2, 1.0, 0.4, 0.55)
	_refresh_marker()
	captured.emit(self)


## Back to enemy hands (used by "reset targets").
func reset() -> void:
	is_captured = false
	progress = 0.0
	_flag_mat.albedo_color = Color(0.8, 0.1, 0.08)
	_ring_mat.albedo_color = Color(1.0, 0.3, 0.2, 0.45)
	_aa.active = true
	_aa.visible = true
	for c in gun.get_children():
		if c.name.begins_with("Burning"):
			c.queue_free()
	gun.respawn()
	_refresh_marker()


# ---------------------------------------------------------------- model

func _build() -> void:
	var concrete := CombatTarget.mat(Color(0.55, 0.55, 0.5))
	var dark := CombatTarget.mat(Color(0.05, 0.05, 0.05))
	var sand := CombatTarget.mat(Color(0.62, 0.56, 0.4))
	var pole := CombatTarget.mat(Color(0.3, 0.3, 0.3), 0.5, 0.5)
	_flag_mat = CombatTarget.mat(Color(0.8, 0.1, 0.08))
	_flag_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add_cyl(9.5, 9.5, 8.0, Vector3(0, -3.9, 0), concrete, 6)          # footing into the slope
	_add_cyl(7.5, 9.0, 4.0, Vector3(0, 2.0, 0), concrete, 6)
	_add_cyl(7.0, 7.5, 0.8, Vector3(0, 4.4, 0), concrete, 6)
	# Firing slits: dark boxes on each face.
	for k in 6:
		var a := (k + 0.5) * TAU / 6.0
		var mi := _add_box(Vector3(4.0, 0.5, 0.3), Vector3(sin(a) * 8.15, 2.8, cos(a) * 8.15), dark)
		mi.rotation.y = a
		mi.rotation.x = -0.18
	# Entrance with a short trench.
	_add_box(Vector3(2.6, 2.4, 6.0), Vector3(0, 1.2, 10.0), concrete)
	_add_box(Vector3(1.6, 2.0, 0.2), Vector3(0, 1.0, 13.0), dark)
	# Sandbag ring.
	for k in 18:
		var a := k * TAU / 18.0
		if absf(wrapf(a, -PI, PI)) < 0.35:
			continue
		var sp := Vector3(sin(a) * 13.0, 0.45, cos(a) * 13.0)
		if world:
			sp.y = world.height_at(global_position.x + sp.x, global_position.z + sp.z) - global_position.y + 0.35
		var sb := _add_box(Vector3(3.0, 0.9, 1.2), sp, sand)
		sb.rotation.y = a
	# Flag.
	_add_box(Vector3(0.18, 9.0, 0.18), Vector3(5.0, 8.5, -3.0), pole)
	_flag = _add_box(Vector3(0.06, 1.8, 3.0), Vector3(5.0, 12.0, -1.4), _flag_mat)
	StaticMerge.merge(self, [_flag], true, false)
	_build_ring()


func _build_ring() -> void:
	_ring_mat = StandardMaterial3D.new()
	_ring_mat.albedo_color = Color(1.0, 0.3, 0.2, 0.45)
	_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 72
	var w := 5.0
	var pts := []
	for i in n + 1:
		var a := i * TAU / n
		var dir := Vector3(sin(a), 0, cos(a))
		var inner := dir * (RADIUS - w)
		var outer := dir * RADIUS
		var p0 := global_position + inner
		var p1 := global_position + outer
		var h0: float = (world.surface_height(p0) if world else global_position.y) - global_position.y + 1.5
		var h1: float = (world.surface_height(p1) if world else global_position.y) - global_position.y + 1.5
		pts.append([Vector3(inner.x, h0, inner.z), Vector3(outer.x, h1, outer.z)])
	for i in n:
		var a: Array = pts[i]
		var b: Array = pts[i + 1]
		for v in [a[0], b[0], b[1], a[0], b[1], a[1]]:
			st.set_normal(Vector3.UP)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.name = "CaptureRing"
	mi.mesh = st.commit()
	mi.material_override = _ring_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_box(size: Vector3, pos: Vector3, m: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi


func _add_cyl(rt: float, rb: float, h: float, pos: Vector3, m: Material, segs: int) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = rt
	cm.bottom_radius = rb
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = cm
	mi.material_override = m
	mi.position = pos
	add_child(mi)
	return mi
