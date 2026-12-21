extends Node3D
## All bullets in flight, player and enemy, in one pool drawn as glowing
## tracers with one MultiMesh (one draw call). Bullets fall under gravity and
## are stepped each physics tick. Player bullets hit CombatTargets (through
## the Damage interface), the ground and the sea. Enemy bullets are only
## visual for now (the player's plane has no damage model yet).

const MAX := 512
const TRACER_LEN := 9.0
const G := 9.81

var world   ## world.gd, for surface_height()
var focus: Node3D   ## the player's plane: targets near it are hit-tested

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()
var _dmg := PackedFloat32Array()
var _team := PackedByteArray()     ## 0 = player, 1 = enemy
var _source: Array = []
var _mm: MultiMesh
var _near: Array = []
var _near_timer := 0.0
var _impact_count := 0

## Stats (read by the HUD and tests)
var hits := 0
var fired := 0


func _ready() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.3, 0.3, 1.0)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(3.0, 3.0, 3.0)   # HDR: stays bright after tonemapping
	m.vertex_color_use_as_albedo = true
	mesh.material = m
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = mesh
	_mm.instance_count = MAX
	_mm.visible_instance_count = 0
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "Tracers"
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-1e5, -1e4, -1e5), Vector3(2e5, 2e4, 2e5))
	mmi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(mmi)


func spawn(pos: Vector3, vel: Vector3, damage := 1.0, team := 0, source: Node = null, life := 2.5) -> void:
	if _pos.size() >= MAX:
		_remove(0)
	_pos.append(pos)
	_vel.append(vel)
	_life.append(life)
	_dmg.append(damage)
	_team.append(team)
	_source.append(source)
	if team == 0:
		fired += 1


func count() -> int:
	return _pos.size()


func clear() -> void:
	_pos.clear(); _vel.clear(); _life.clear(); _dmg.clear(); _team.clear(); _source.clear()
	_mm.visible_instance_count = 0


func _remove(i: int) -> void:
	_pos.remove_at(i); _vel.remove_at(i); _life.remove_at(i)
	_dmg.remove_at(i); _team.remove_at(i); _source.remove_at(i)


func _physics_process(dt: float) -> void:
	_near_timer -= dt
	if _near_timer <= 0.0:
		_near_timer = 0.1
		_refresh_near()
	var i := _pos.size() - 1
	while i >= 0:
		var a := _pos[i]
		var v := _vel[i]
		v.y -= G * dt
		var b := a + v * dt
		_life[i] -= dt
		var gone := _life[i] <= 0.0
		if not gone and _team[i] == 0 and not _near.is_empty():
			var h := Damage.raycast(get_tree(), a, b, _near)
			if not h.is_empty():
				hits += 1
				h.target.take_damage(_dmg[i], h.pos, _source[i], "bullet")
				gone = true
		if not gone and world:
			var ground: float = world.surface_height(b)
			if b.y <= ground:
				_impact(b, ground)
				gone = true
		if gone:
			_remove(i)
		else:
			_pos[i] = b
			_vel[i] = v
		i -= 1
	_draw()


func _impact(p: Vector3, ground: float) -> void:
	_impact_count += 1
	if _impact_count % 3 != 0:
		return
	if ground <= 0.01:
		Fx.splash(get_tree(), p, 0.15)
	else:
		Fx.dust(get_tree(), Vector3(p.x, ground, p.z))


func _refresh_near() -> void:
	_near.clear()
	if not focus:
		return
	var fp := focus.global_position
	for t in get_tree().get_nodes_in_group(Damage.GROUP):
		if t.has_method("segment_hit") and t.global_position.distance_squared_to(fp) < 3500.0 * 3500.0:
			_near.append(t)


func _draw() -> void:
	var n := _pos.size()
	_mm.visible_instance_count = n
	for i in n:
		var v := _vel[i]
		var dir := v.normalized()
		var up := Vector3.UP if absf(dir.y) < 0.98 else Vector3.RIGHT
		var basis := Basis.looking_at(dir, up).scaled_local(Vector3(1, 1, TRACER_LEN))
		_mm.set_instance_transform(i, Transform3D(basis, _pos[i] - dir * TRACER_LEN * 0.5))
		_mm.set_instance_color(i, Color(1.0, 0.85, 0.35) if _team[i] == 0 else Color(1.0, 0.35, 0.25))
