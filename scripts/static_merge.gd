extends RefCounted
## Merges many small static MeshInstance3D nodes under one root into a few
## meshes (one per material). Fewer nodes = fewer draw calls and less CPU work
## per frame, which matters most for high frame rates (120+ FPS).
##
## Use it only on parts that never move relative to the root.

## Merges every MeshInstance3D under `root` (except nodes inside `keep`) into one
## MeshInstance3D per material, added as children of `root`. Returns the number
## of nodes removed.
static func merge(root: Node3D, keep: Array = [], cast_shadows := true, dedupe_materials := true) -> int:
	var groups := {}   # material -> {"arrays": [...]}
	var removed: Array[Node] = []
	var inv := root.global_transform.affine_inverse() if root.is_inside_tree() else Transform3D()
	_collect(root, root, keep, groups, removed, inv, dedupe_materials)
	for key in groups:
		var g: Dictionary = groups[key]
		var mat: Material = g.mat
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = g.v
		arrays[Mesh.ARRAY_NORMAL] = g.n
		if g.has_color:
			arrays[Mesh.ARRAY_COLOR] = g.c
		arrays[Mesh.ARRAY_INDEX] = g.i
		var am := ArrayMesh.new()
		am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if mat:
			am.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = "Merged"
		mi.mesh = am
		if not cast_shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	for n in removed:
		n.get_parent().remove_child(n)
		n.queue_free()
	return removed.size()


static func _local_xform(root: Node3D, n: Node3D) -> Transform3D:
	var t := Transform3D()
	var cur: Node = n
	while cur and cur != root:
		if cur is Node3D:
			t = (cur as Node3D).transform * t
		cur = cur.get_parent()
	return t


static func _collect(root: Node3D, n: Node, keep: Array, groups: Dictionary, removed: Array[Node], inv: Transform3D, dedupe: bool) -> void:
	for c in n.get_children():
		if c in keep:
			continue
		_collect(root, c, keep, groups, removed, inv, dedupe)
		if c is MeshInstance3D and (c as MeshInstance3D).mesh and (c as MeshInstance3D).visible:
			var mi := c as MeshInstance3D
			var xf := _local_xform(root, mi)
			var mesh := mi.mesh
			for s in mesh.get_surface_count():
				if mesh is ArrayMesh and (mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
					continue
				var mat: Material = mi.material_override
				if mat == null:
					mat = mi.get_surface_override_material(s)
				if mat == null:
					mat = mesh.surface_get_material(s)
				var a := mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
				var norms = a[Mesh.ARRAY_NORMAL]
				var cols = a[Mesh.ARRAY_COLOR]
				var idx = a[Mesh.ARRAY_INDEX]
				var key = _mat_key(mat) if dedupe else mat
				if not groups.has(key):
					groups[key] = {"mat": mat, "v": PackedVector3Array(), "n": PackedVector3Array(), "c": PackedColorArray(), "i": PackedInt32Array(), "has_color": false}
				var g: Dictionary = groups[key]
				var base: int = g.v.size()
				var nb := xf.basis.inverse().transposed()
				for k in verts.size():
					g.v.append(xf * verts[k])
					g.n.append((nb * norms[k]).normalized() if norms != null and norms.size() == verts.size() else Vector3.UP)
					g.c.append(cols[k] if cols != null and cols.size() == verts.size() else Color.WHITE)
				if cols != null and cols.size() == verts.size():
					g.has_color = true
				# A mirrored transform flips the winding: swap two indices to keep faces outward.
				var flip := xf.basis.determinant() < 0.0
				if idx != null and idx.size() > 0:
					for k in range(0, idx.size(), 3):
						g.i.append(base + idx[k])
						g.i.append(base + (idx[k + 2] if flip else idx[k + 1]))
						g.i.append(base + (idx[k + 1] if flip else idx[k + 2]))
				else:
					for k in range(0, verts.size(), 3):
						g.i.append(base + k)
						g.i.append(base + (k + 2 if flip else k + 1))
						g.i.append(base + (k + 1 if flip else k + 2))
			removed.append(mi)


## Materials built in code are often separate objects with identical settings;
## treat those as one material so they merge into one draw call.
static func _mat_key(m: Material):
	if m is StandardMaterial3D and m.albedo_texture == null:
		var sm := m as StandardMaterial3D
		return "%s|%.3f|%.3f|%s|%s|%.2f|%d|%d|%s|%d|%.2f" % [sm.albedo_color, sm.roughness, sm.metallic,
			sm.emission_enabled, sm.emission, sm.emission_energy_multiplier, sm.transparency, sm.shading_mode,
			sm.vertex_color_use_as_albedo, sm.cull_mode, sm.clearcoat if sm.clearcoat_enabled else -1.0]
	return m
