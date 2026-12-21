class_name CombatTarget
extends Node3D
## Base for anything the player can shoot or bomb (ships, silos, bunker guns).
## Implements the Damage interface (see damage.gd): hit boxes in local space,
## hit points, armour against bullets, a floating marker, and destroyed/
## respawn handling. Subclasses build the model and override _on_destroyed().

signal destroyed(target: CombatTarget)
signal hit(target: CombatTarget, amount: float)

@export var display_name := "Target"
@export var kind := "target"           ## "ship", "silo", "gun" ...
@export var max_hp := 30.0
@export var bullet_armor := 1.0        ## bullet damage multiplier (blast is always 1)
@export var marker_height := 20.0
@export var respawn_time := 0.0        ## seconds; 0 = stays destroyed

var hp := 0.0
var alive := true
var hitboxes: Array[AABB] = []        ## local space
var bound_radius := 10.0              ## local sphere round all hit boxes
var bound_centre := Vector3.ZERO
var marker: Label3D
var _respawn_left := 0.0
var _smoke: Node3D


func _init() -> void:
	add_to_group(Damage.GROUP)


func _ready() -> void:
	hp = max_hp
	_update_bounds()
	marker = Label3D.new()
	marker.name = "Marker"
	marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	marker.fixed_size = true
	marker.no_depth_test = true
	marker.pixel_size = 0.0012
	marker.font_size = 22
	marker.outline_size = 6
	marker.modulate = Color(1.0, 0.25, 0.2)
	marker.text = "◆"
	marker.render_priority = 10
	marker.position = Vector3(0, marker_height, 0)
	add_child(marker)


func _update_bounds() -> void:
	if hitboxes.is_empty():
		return
	var all: AABB = hitboxes[0]
	for b in hitboxes:
		all = all.merge(b)
	bound_centre = all.get_center()
	bound_radius = all.size.length() * 0.5


func add_hitbox(centre: Vector3, size: Vector3) -> void:
	hitboxes.append(AABB(centre - size * 0.5, size))
	_update_bounds()


func _physics_process(delta: float) -> void:
	if not alive and respawn_time > 0.0:
		_respawn_left -= delta
		if _respawn_left <= 0.0:
			respawn()


# ---------------------------------------------------------------- Damage interface

func distance_to(p: Vector3) -> float:
	var l := global_transform.affine_inverse() * p
	var best := INF
	for b in hitboxes:
		var c := l.clamp(b.position, b.end)
		best = minf(best, c.distance_to(l))
	return best


func segment_hit(a: Vector3, b: Vector3) -> float:
	if not alive:
		return -1.0
	# Cheap sphere test first.
	var c := global_transform * bound_centre
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0 if len2 == 0.0 else clampf((c - a).dot(ab) / len2, 0.0, 1.0)
	if (a + ab * t).distance_squared_to(c) > bound_radius * bound_radius:
		return -1.0
	var inv := global_transform.affine_inverse()
	var la := inv * a
	var lb := inv * b
	var seg := lb - la
	var slen2 := seg.length_squared()
	var best := -1.0
	for box in hitboxes:
		var p = box.intersects_segment(la, lb)
		if p == null:
			if box.has_point(la):
				return 0.0
			continue
		var f: float = 0.0 if slen2 == 0.0 else (p - la).dot(seg) / slen2
		if best < 0.0 or f < best:
			best = f
	return best


func take_damage(amount: float, hit_pos: Vector3, source: Node = null, damage_kind := "bullet") -> void:
	if not alive:
		return
	if damage_kind == "bullet":
		amount *= _bullet_multiplier()
		Fx.sparks(get_tree(), hit_pos)
	hp -= amount
	hit.emit(self, amount)
	_on_hit(amount, hit_pos)
	if hp <= max_hp * 0.5 and not _smoke and hp > 0.0:
		_smoke = Fx.burning(self, _smoke_offset(), _fx_size() * 0.6)
	if hp <= 0.0:
		hp = 0.0
		alive = false
		marker.visible = false
		_respawn_left = respawn_time
		Fx.explosion(get_tree(), global_transform * bound_centre, _fx_size())
		_on_destroyed()
		destroyed.emit(self)


func respawn() -> void:
	hp = max_hp
	alive = true
	marker.visible = true
	if _smoke:
		_smoke.queue_free()
		_smoke = null
	_on_respawn()


func health_fraction() -> float:
	return hp / max_hp


# ---------------------------------------------------------------- for subclasses

func _bullet_multiplier() -> float:
	return bullet_armor


func _fx_size() -> float:
	return clampf(bound_radius / 12.0, 0.6, 3.0)


func _smoke_offset() -> Vector3:
	return bound_centre + Vector3(0, bound_radius * 0.3, 0)


func _on_hit(_amount: float, _pos: Vector3) -> void:
	pass


func _on_destroyed() -> void:
	pass


func _on_respawn() -> void:
	pass


# ---------------------------------------------------------------- build helpers

static func mat(c: Color, rough := 0.85, metal := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	m.metallic = metal
	return m


static func glow(c: Color, energy := 2.0) -> StandardMaterial3D:
	var m := mat(c)
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = energy
	return m


func box(n: String, size: Vector3, pos: Vector3, material: Material, parent: Node3D = null) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = bm
	mi.material_override = material
	mi.position = pos
	(parent if parent else self).add_child(mi)
	return mi


func cyl(n: String, r_top: float, r_bot: float, h: float, pos: Vector3, material: Material, parent: Node3D = null, segs := 12) -> MeshInstance3D:
	var cm := CylinderMesh.new()
	cm.top_radius = r_top
	cm.bottom_radius = r_bot
	cm.height = h
	cm.radial_segments = segs
	cm.rings = 1
	var mi := MeshInstance3D.new()
	mi.name = n
	mi.mesh = cm
	mi.material_override = material
	mi.position = pos
	(parent if parent else self).add_child(mi)
	return mi
