class_name Damage
extends RefCounted
## Shared damage interface for every weapon (guns, bombs, rockets, missiles).
##
## Anything that can be hit joins the group "damageable" and has:
##   take_damage(amount: float, hit_pos: Vector3, source: Node, kind := "bullet")
##   distance_to(p: Vector3) -> float     (metres from p to its hull, 0 inside)
##   segment_hit(a: Vector3, b: Vector3) -> float   (0..1 along a->b, or -1)
## combat/target.gd implements all three; new target types should extend it.
##
## Weapons call:
##   Damage.explode_at(get_tree(), pos, radius, damage, source)   bombs, rockets
##   Damage.raycast(get_tree(), a, b)                               bullets

const GROUP := "damageable"


## Blast damage: full damage at the hull, falling to zero at `radius`.
## Shows an explosion (or a water splash at sea level) unless show_fx is false.
## Returns how many targets were damaged.
static func explode_at(tree: SceneTree, pos: Vector3, radius: float, damage: float, source: Node = null, show_fx := true) -> int:
	if show_fx:
		if pos.y < 1.5:
			Fx.splash(tree, pos, clampf(radius / 12.0, 0.6, 3.0))
		else:
			Fx.explosion(tree, pos, clampf(radius / 15.0, 0.5, 3.0))
	var n := 0
	for t in tree.get_nodes_in_group(GROUP):
		if not t.has_method("take_damage"):
			continue
		var d: float
		if t.has_method("distance_to"):
			d = t.distance_to(pos)
		else:
			d = (t.global_position - pos).length()
		if d < radius:
			t.take_damage(damage * (1.0 - d / radius), pos, source, "blast")
			n += 1
	return n


## First damageable hit by the segment a -> b, from `candidates` (or the
## whole group). Returns {"target": Node, "t": float, "pos": Vector3} or {}.
static func raycast(tree: SceneTree, a: Vector3, b: Vector3, candidates: Array = []) -> Dictionary:
	var list: Array = candidates if not candidates.is_empty() else tree.get_nodes_in_group(GROUP)
	var best := 2.0
	var hit: Node = null
	for t in list:
		if not is_instance_valid(t) or not t.has_method("segment_hit"):
			continue
		var f: float = t.segment_hit(a, b)
		if f >= 0.0 and f < best:
			best = f
			hit = t
	if hit == null:
		return {}
	return {"target": hit, "t": best, "pos": a.lerp(b, best)}
