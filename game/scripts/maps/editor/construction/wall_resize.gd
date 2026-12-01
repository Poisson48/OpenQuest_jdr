extends RefCounted

## Redimensionnement de murs par poignée et déplacement des murs attachés.
##
## Module extrait de `map_editor_construction.gd` (V3) : reçoit
## l'éditeur (`_ed`) via `setup` et opère comme l'ancien code.

const ConstructionDefs := preload("res://scripts/maps/editor/construction/construction_defs.gd")

var _ed

func setup(editor, _opts = null) -> void:
	_ed = editor

func _wall_attached_ids(elem: Dictionary) -> Array:
	var ids: Array = []
	var self_id = str(elem.get("id", ""))
	for endpoint_variant in _ed._construction._wall_endpoints(elem):
		var endpoint: Vector2 = endpoint_variant
		for other_variant in _ed.doc.elements_sorted():
			var other: Dictionary = other_variant
			if not _ed._construction._is_wall_mesh(other):
				continue
			var other_id = str(other.get("id", ""))
			if other_id == self_id or ids.has(other_id):
				continue
			for other_end_variant in _ed._construction._wall_endpoints(other):
				if (other_end_variant as Vector2).distance_to(endpoint) <= ConstructionDefs.WALL_JOIN_EPS:
					ids.append(other_id)
					break
	return ids


func _apply_wall_handle_resize(id: String, elem: Dictionary, grid: Vector2) -> void:
	var center = Vector2(float(elem.get("x", 0.0)), float(elem.get("y", 0.0)))
	var rad = _ed._construction._wall_rotation_rad(elem)
	var axis = Vector2(cos(rad), sin(rad))
	var length = _ed._construction._wall_length(elem)
	var natural = _ed._construction._mesh_bounds_cells(str(elem.get("asset", ConstructionDefs.WALL_ASSET)), 1.0)
	var height = float(elem.get("sizeY", 0.0))
	if height <= 0.0:
		height = natural.y
	var depth = float(elem.get("sizeZ", 0.0))
	if depth <= 0.0:
		depth = maxf(0.3, natural.z)
	var corner = clampi(int(_ed._handle_state.get("corner", 0)), 0, 3)
	var half_w = length * 0.5
	var half_h = maxf(0.1, float(elem.get("h", depth)) * 0.5)
	var corner_offsets = [
		Vector2(-half_w, -half_h), Vector2(half_w, -half_h),
		Vector2(half_w, half_h), Vector2(-half_w, half_h),
	]
	var local_corner: Vector2 = (corner_offsets[corner] as Vector2).rotated(rad)
	var side = 1.0 if local_corner.dot(axis) >= 0.0 else -1.0
	var pull_dir = axis * side
	var fixed_end = center - pull_dir * length * 0.5
	var old_end = center + pull_dir * length * 0.5
	var attached = _wall_attached_ids(elem)
	var skip_ids: Array = [id]
	skip_ids.append_array(attached)
	var new_length = clampf((grid - fixed_end).dot(pull_dir),
		ConstructionDefs.WALL_MIN_SEGMENT, ConstructionDefs.WALL_MAX_SEGMENT)
	var snap = _ed._construction._snap_wall_point(fixed_end + pull_dir * new_length, skip_ids)
	var snapped_type = str(snap.get("kind", "free"))
	if snapped_type != "free":
		new_length = clampf((snap.get("point", fixed_end) - fixed_end).dot(pull_dir),
			ConstructionDefs.WALL_MIN_SEGMENT, ConstructionDefs.WALL_MAX_SEGMENT)
	var new_end = fixed_end + pull_dir * new_length
	var new_center = fixed_end + pull_dir * new_length * 0.5
	_ed.doc.set_live_fields(id, {
		"x": new_center.x, "y": new_center.y,
		"w": new_length, "sizeX": new_length,
		"sizeY": height, "sizeZ": depth,
	})
	# Prolongement connecté : les murs alignés partagent l'extrémité déplacée.
	for attached_variant in attached:
		_move_attached_wall(str(attached_variant), old_end, new_end, id)
	var note = " · accroche" if snapped_type != "free" else ""
	if not attached.is_empty():
		note += " · %d mur(s) raccordé(s)" % attached.size()
	_ed._set_status("Mur : %.2f case(s), hauteur %.2f%s." % [new_length, height, note])


func _move_attached_wall(wall_id: String, old_point: Vector2, new_point: Vector2, self_id: String) -> void:
	var elem: Dictionary = _ed.doc.get_element(wall_id)
	if elem.is_empty() or not _ed._construction._is_wall_mesh(elem):
		return
	var self_elem: Dictionary = _ed.doc.get_element(self_id)
	var self_axis = Vector2(cos(_ed._construction._wall_rotation_rad(self_elem)), sin(_ed._construction._wall_rotation_rad(self_elem)))
	var endpoints = _ed._construction._wall_endpoints(elem)
	var near_index = -1
	for index in range(2):
		if (endpoints[index] as Vector2).distance_to(old_point) <= ConstructionDefs.WALL_JOIN_EPS:
			near_index = index
			break
	if near_index < 0:
		return
	var axis = Vector2(cos(_ed._construction._wall_rotation_rad(elem)), sin(_ed._construction._wall_rotation_rad(elem)))
	# Seuls les murs quasi alignés suivent : un mur perpendiculaire garde son
	# orientation (le raccord en angle sera retravaillé par les coins).
	if absf(axis.dot(self_axis)) < 0.9:
		return
	var other_end: Vector2 = endpoints[1 - near_index]
	var near_end: Vector2 = endpoints[near_index]
	var toward_near = 1.0 if (near_end - other_end).dot(axis) >= 0.0 else -1.0
	var direction = axis * toward_near
	var new_length = clampf((new_point - other_end).dot(direction),
		ConstructionDefs.WALL_MIN_SEGMENT, ConstructionDefs.WALL_MAX_SEGMENT)
	var new_center = other_end + direction * new_length * 0.5
	_ed.doc.set_live_fields(wall_id, {
		"x": new_center.x, "y": new_center.y,
		"w": new_length, "sizeX": new_length,
	})

